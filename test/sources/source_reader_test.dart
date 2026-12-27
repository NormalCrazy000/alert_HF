import 'dart:convert';

import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/sources/downloader.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/sites.dart';
import 'package:alert_hf/sources/source.dart';
import 'package:alert_hf/sources/source_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final requests = <Uri>[];
  setUp(requests.clear);

  /// A reader that gets [answer] in place of the network.
  SourceReader readerOf(
    http.Response Function(http.Request) answer, {
    Duration nvdPause = Duration.zero,
    Duration parseTimeout = const Duration(seconds: 30),
  }) => SourceReader(
    Downloader(
      MockClient((request) async {
        requests.add(request.url);
        return answer(request);
      }),
    ),
    nvdPause: nvdPause,
    parseTimeout: parseTimeout,
  );

  /// A source of [kind], which is not a default one: it has no sites.
  Source sourceOf(SourceKind kind) => Source(
    key: 'test-${kind.name}',
    name: kind.name,
    kind: kind,
    url: Uri.parse('https://example.org/${kind.name}'),
  );

  /// An RSS answer with an item for each of [ids].
  http.Response rss(List<String> ids) => http.Response(
    '<rss><channel>${[for (final id in ids) '<item><guid>$id</guid><title>$id</title></item>'].join()}</channel></rss>',
    200,
    headers: {'etag': '"nuovo"', 'content-type': 'text/xml; charset=utf-8'},
  );

  test('reads a feed and remembers where it got', () async {
    final before = DateTime.now().toUtc().subtract(
      const Duration(milliseconds: 1),
    );
    final reading = await readerOf((_) => rss(['a', 'b']))
        .read(sourceOf(SourceKind.feed), filters: []);
    expect(reading.news.map((n) => n.id), ['a', 'b']);
    expect(reading.checkpoint.etag, '"nuovo"');
    expect(reading.onlyChanges, isFalse);
    expect(reading.checkpoint.time.isBefore(before), isFalse);
  });

  test('a feed that did not change has no news', () async {
    final reading =
        await readerOf((request) {
          expect(request.headers['if-none-match'], '"vecchio"');
          return http.Response('', 304);
        }).read(
          sourceOf(SourceKind.feed),
          filters: [],
          from: Checkpoint(time: DateTime.utc(2026), etag: '"vecchio"'),
        );
    expect(reading.news, isEmpty);
    expect(reading.checkpoint.etag, '"vecchio"');
    expect(reading.onlyChanges, isTrue);
  });

  test('reads the GitHub advisories in one request, and only if new', () async {
    final source = sourceOf(SourceKind.githubAdvisories);
    final reader = readerOf(
      (request) => request.headers['if-none-match'] == 'W/"a"'
          ? http.Response('', 304)
          : http.Response('[]', 200, headers: {'etag': 'W/"a"'}),
    );
    final first = await reader.read(source, filters: []);
    expect(first.onlyChanges, isFalse);
    expect(requests, [source.url]);
    final second = await reader.read(
      source,
      filters: [],
      from: first.checkpoint,
    );
    expect(second.onlyChanges, isTrue);
    expect(second.checkpoint.etag, 'W/"a"');
    expect(requests, [source.url, source.url]);
  });

  test('only the default sources are held to their sites', () async {
    Future<Reading> read(String key, SourceKind kind) =>
        readerOf(
          (request) => request.url.host == 'example.net'
              ? rss(['a'])
              : http.Response(
                  '',
                  302,
                  headers: {'location': 'https://example.net/'},
                ),
        ).read(
          Source(
            key: key,
            name: key,
            kind: kind,
            url: Uri.parse('https://${defaultSites[key]?.first ?? 'a.it'}/'),
          ),
          filters: [
            Filter(name: 'A', keywords: ['nexi']),
          ],
        );
    for (final (key, kind) in [
      ('cert-agid', SourceKind.feed),
      ('google-news', SourceKind.googleNews),
      ('nvd', SourceKind.nvd),
      ('github-npm', SourceKind.githubAdvisories),
    ]) {
      await expectLater(
        read(key, kind),
        throwsA(
          isA<SourceException>().having(
            (e) => e.problem,
            'problem',
            SourceProblem.otherSite,
          ),
        ),
        reason: key,
      );
    }
    final reading = await read('https://a.it/', SourceKind.feed);
    expect(reading.news, hasLength(1));
  });

  group('Google News', () {
    final source = sourceOf(SourceKind.googleNews);

    test('searches once for each active filter that uses it', () async {
      final reading = await readerOf((_) => rss(['a'])).read(
        source,
        filters: [
          Filter(
            name: 'A',
            keywords: ['nexi', 'data "breach"'],
            excluded: ['x'],
          ),
          Filter(name: 'B', keywords: ['spento'], active: false),
          Filter(name: 'C', keywords: ['altrove'], sources: {'cisa-kev'}),
          Filter(name: 'D', keywords: ['ubuntu'], sources: {source.key}),
        ],
      );
      expect(requests.map((url) => url.queryParameters['q']), [
        '("nexi" OR "data breach") $googleNewsTerms when:7d',
        '("ubuntu") $googleNewsTerms when:7d',
      ]);
      expect(requests.first.queryParameters['hl'], 'it');
      // The same article found by two searches is one piece of news.
      expect(reading.news, hasLength(1));
    });

    test('splits many words, as Google ignores those after the 32nd', () async {
      await readerOf((_) => rss([])).read(
        source,
        filters: [
          Filter(name: 'A', keywords: [for (var i = 0; i < 30; i++) 'w$i']),
          Filter(name: 'B', keywords: [for (var i = 0; i < 12; i++) 'a b c$i']),
        ],
      );
      final queries = [for (final url in requests) url.queryParameters['q']!];
      expect(queries, hasLength(4));
      for (final query in queries) {
        final words = query.replaceAll(' OR ', ' ').split(' ');
        expect(words.length, lessThanOrEqualTo(32), reason: query);
      }
      final all = queries.join();
      expect(all, allOf(contains('"w0"'), contains('"w29"'), contains('c11"')));
    });

    test('sends nothing without filters', () async {
      final reading = await readerOf((_) => rss(['a']))
          .read(source, filters: []);
      expect(requests, isEmpty);
      expect(reading.news, isEmpty);
    });
  });

  group('NVD', () {
    final source = sourceOf(SourceKind.nvd);

    /// Answers with one CVE per page, out of [total].
    http.Response page(http.Request request, int total) {
      final start = request.url.queryParameters['startIndex']!;
      return http.Response(
        jsonEncode({
          'totalResults': total,
          'vulnerabilities': [
            {
              'cve': {
                'id': 'CVE-2026-$start',
                'published': '2026-12-25T00:00:00.000',
                'descriptions': [
                  {'lang': 'en', 'value': 'x'},
                ],
              },
            },
          ],
        }),
        200,
      );
    }

    test('reads every page since the last check', () async {
      final now = DateTime.now().toUtc();
      final from = DateTime.utc(now.year, now.month, now.day - 2);
      final reading = await readerOf((request) => page(request, 2500)).read(
        source,
        filters: [],
        from: Checkpoint(time: from),
      );
      expect(requests.map((url) => url.queryParameters['startIndex']), [
        '0',
        '1000',
        '2000',
      ]);
      expect(reading.news, hasLength(3));
      expect(reading.onlyChanges, isTrue);
      final query = requests.first.queryParameters;
      expect(query['resultsPerPage'], '1000');
      // An hour before: the clock of the phone may be ahead.
      expect(
        DateTime.parse(query['lastModStartDate']!),
        from.subtract(const Duration(hours: 1)),
      );
      expect(DateTime.parse(query['lastModEndDate']!), reading.checkpoint.time);
    });

    test('goes back when CVEs leave the results between two pages', () async {
      var asked = 0;
      await readerOf(
        // 50 fewer from the third request on: those after moved back by 50.
        (request) => page(request, ++asked < 3 ? 2500 : 2450),
      ).read(source, filters: []);
      expect(requests.map((url) => url.queryParameters['startIndex']), [
        '0',
        '1000',
        '2000',
        '1950',
      ]);
    });

    test('starts from the last 7 days', () async {
      final reading = await readerOf((request) => page(request, 1))
          .read(source, filters: []);
      final start = DateTime.parse(
        requests.single.queryParameters['lastModStartDate']!,
      );
      expect(
        reading.checkpoint.time.difference(start),
        const Duration(days: 7),
      );
    });

    test('splits periods longer than 120 days', () async {
      await readerOf((request) => page(request, 1)).read(
        source,
        filters: [],
        from: Checkpoint(
          time: DateTime.now().toUtc().subtract(const Duration(days: 250)),
        ),
      );
      expect(requests, hasLength(3));
      for (final url in requests) {
        final start = DateTime.parse(url.queryParameters['lastModStartDate']!);
        final end = DateTime.parse(url.queryParameters['lastModEndDate']!);
        expect(end.difference(start).inDays, lessThanOrEqualTo(120));
      }
      expect(
        requests[1].queryParameters['lastModStartDate'],
        requests[0].queryParameters['lastModEndDate'],
      );
    });

    test('waits between requests, even of different readings', () async {
      const pause = Duration(milliseconds: 60);
      final times = <DateTime>[];
      final reader = readerOf((request) {
        times.add(DateTime.now());
        return page(request, 1);
      }, nvdPause: pause);
      await Future.wait([
        reader.read(source, filters: []),
        reader.read(source, filters: []),
        reader.read(source, filters: []),
      ]);
      times.sort();
      // One millisecond less: timers may round down.
      final least = pause - const Duration(milliseconds: 1);
      expect(times[1].difference(times[0]), greaterThanOrEqualTo(least));
      expect(times[2].difference(times[1]), greaterThanOrEqualTo(least));
    });
  });

  test('gives up on an answer made to keep the parser busy', () async {
    final time = Stopwatch()..start();
    await expectLater(
      readerOf(
        // It would take minutes: the time grows with the square of the size.
        (_) => http.Response('<!DOCTYPE a [${'<!ENTITY ' * 50000}', 200),
        parseTimeout: const Duration(milliseconds: 200),
      ).read(sourceOf(SourceKind.feed), filters: []),
      throwsA(
        isA<SourceException>().having(
          (e) => e.problem,
          'problem',
          SourceProblem.parsingTooSlow,
        ),
      ),
    );
    expect(time.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('a wrong answer says so', () async {
    await expectLater(
      readerOf((_) => http.Response('<html/>', 200))
          .read(sourceOf(SourceKind.feed), filters: []),
      throwsA(isA<SourceException>()),
    );
  });
}
