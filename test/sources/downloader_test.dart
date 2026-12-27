import 'dart:async';
import 'dart:convert';

import 'package:alert_hf/sources/downloader.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final url = Uri.parse('https://example.org/feed');

  /// Matches the refusal of an answer for this [problem], with this [detail].
  Matcher refusedFor(SourceProblem problem, [String detail = '']) => throwsA(
    isA<SourceException>()
        .having((e) => e.problem, 'problem', problem)
        .having((e) => e.detail, 'detail', detail),
  );

  /// Downloads [url] with [answer] in place of the network.
  Future<Download> download(
    FutureOr<http.Response> Function(http.Request) answer, {
    Uri? from,
    List<String>? sites,
  }) =>
      Downloader(MockClient((request) async => answer(request)))
          .download(from ?? url, sites: sites);

  http.Response redirect(String location, [int status = 302]) =>
      http.Response('', status, headers: {'location': location});

  test('returns the body, its encoding and its validators', () async {
    final result = await download((request) {
      expect(request.headers['user-agent'], startsWith('AlertHF'));
      return http.Response(
        'ciao',
        200,
        headers: {
          'content-type': 'text/xml; charset=ISO-8859-1',
          'etag': '"1"',
          'last-modified': 'ieri',
        },
      );
    });
    expect(utf8.decode(result.body!), 'ciao');
    expect(result.charset, 'iso-8859-1');
    expect((result.etag, result.lastModified), ('"1"', 'ieri'));
  });

  test('asks only for what changed', () async {
    final downloader = Downloader(
      MockClient((request) async {
        expect(request.headers['if-none-match'], '"1"');
        expect(request.headers['if-modified-since'], 'ieri');
        return http.Response('', 304);
      }),
    );
    final result = await downloader.download(
      url,
      etag: '"1"',
      lastModified: 'ieri',
    );
    expect(result.body, isNull);
    // The answer may leave them out: the old ones still hold.
    expect((result.etag, result.lastModified), ('"1"', 'ieri'));
  });

  test('follows up to 5 redirects', () async {
    Future<Download> hops(int count) => download((request) {
      final done = int.parse(request.url.queryParameters['n'] ?? '0');
      return done == count
          ? http.Response('arrivato', 200)
          // Relative addresses are allowed.
          : redirect('/feed?n=${done + 1}');
    });
    expect(utf8.decode((await hops(5)).body!), 'arrivato');
    await expectLater(hops(6), refusedFor(SourceProblem.tooManyRedirects));
  });

  test('refuses anything but HTTPS, from the start or by redirect', () async {
    var requests = 0;
    http.Response toHttp(http.Request _) {
      requests++;
      return redirect('http://example.org/');
    }

    await expectLater(download(toHttp), refusedFor(SourceProblem.notHttps));
    expect(requests, 1);
    for (final bad in ['http://example.org', 'file:///etc/hosts', 'ftp://x']) {
      await expectLater(
        download(toHttp, from: Uri.parse(bad)),
        refusedFor(SourceProblem.notHttps),
      );
    }
    expect(requests, 1);
  });

  test('refuses a redirect to an address without a server', () async {
    for (final location in ['https:///x', 'https://', '//']) {
      await expectLater(
        download((_) => redirect(location)),
        refusedFor(SourceProblem.badRedirect),
        reason: location,
      );
    }
  });

  test('a source with its sites is not redirected elsewhere', () async {
    final requests = <String>[];
    Future<Download> through(String location) => download((request) {
      requests.add(request.url.host);
      return request.url.path == '/feed'
          ? redirect(location)
          : http.Response('arrivato', 200);
    }, sites: ['example.org', 'example.net']);

    for (final location in ['/a', 'https://www.example.net/a']) {
      expect(utf8.decode((await through(location)).body!), 'arrivato');
    }
    requests.clear();
    await expectLater(
      through('https://falsoexample.org/a'),
      refusedFor(SourceProblem.otherSite, 'falsoexample.org'),
    );
    // The other site was not even asked.
    expect(requests, ['example.org']);
  });

  test('refuses errors, naming the code', () async {
    await expectLater(
      download((_) => http.Response('no', 503)),
      refusedFor(SourceProblem.httpError, '503'),
    );
    // A redirect that leads nowhere.
    await expectLater(
      download((_) => http.Response('', 302)),
      refusedFor(SourceProblem.httpError, '302'),
    );
  });

  test('refuses files in place of text', () async {
    for (final type in [
      'image/png',
      'application/pdf',
      'application/zip',
      'application/octet-stream',
      'video/mp4',
    ]) {
      await expectLater(
        download(
          (_) => http.Response('x', 200, headers: {'content-type': type}),
        ),
        refusedFor(SourceProblem.wrongType, type),
      );
    }
  });

  test('accepts 10 MB and stops as soon as an answer passes them', () async {
    await download(
      (_) => http.Response.bytes(List.filled(maxBodyBytes, 32), 200),
    );

    var chunks = 0;
    // An endless answer: reading it whole would never finish.
    Stream<List<int>> endless() async* {
      while (true) {
        chunks++;
        yield List.filled(maxBodyBytes ~/ 2, 32);
      }
    }

    final downloader = Downloader(
      MockClient.streaming(
        (_, _) async => http.StreamedResponse(endless(), 200),
      ),
    );
    await expectLater(
      downloader.download(url),
      refusedFor(SourceProblem.tooLarge),
    );
    expect(chunks, 3);
  });

  test('gives up on answers that are too slow to start or to end', () async {
    const timeout = Duration(milliseconds: 50);
    final silent = Downloader(
      MockClient((_) => Completer<http.Response>().future),
      timeout: timeout,
    );
    await expectLater(silent.download(url), refusedFor(SourceProblem.tooSlow));

    var closed = false;
    final stuck = StreamController<List<int>>()..add([32]);
    final slow = Downloader(
      MockClient.streaming((request, _) async {
        // The real client closes the connection at this signal.
        (request as http.Abortable).abortTrigger!.then((_) => closed = true);
        return http.StreamedResponse(stuck.stream, 200);
      }),
      timeout: timeout,
    );
    await expectLater(slow.download(url), refusedFor(SourceProblem.tooSlow));
    expect(closed, isTrue);
  });

  test('explains network failures', () async {
    await expectLater(
      download((_) => throw http.ClientException('boom')),
      refusedFor(SourceProblem.unreachable),
    );
  });
}
