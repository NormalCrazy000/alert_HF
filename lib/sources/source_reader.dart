import 'dart:async';
import 'dart:collection';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import '../filters/filter.dart';
import 'downloader.dart';
import 'news.dart';
import 'parsers.dart';
import 'sites.dart';
import 'source.dart';

/// What is searched on Google News together with the words of a filter.
const googleNewsTerms =
    '(attacco OR hacker OR "data breach" OR ransomware OR vulnerabilità)';

/// How far back Google News is searched. It gives at most 100 results, not the
/// latest: without a limit, articles of years ago take the place of new ones.
const _googlePeriod = 'when:7d';

/// The period added for a keyword that fills a search by itself, so that at
/// least its latest articles are there.
const _googleLastDay = 'when:1d';

/// Google ignores the words of a search after the 32nd, and each "OR" is one:
/// with these many of the filter there is room for [googleNewsTerms] and
/// [_googlePeriod].
const _wordsPerSearch = 21;

/// From how many results on a search is full, and may hide other articles:
/// Google sometimes gives a few less than its 100.
const _fullSearch = 90;

/// After how many searches in a reading the full ones are no longer split.
/// Google refuses those who make too many: about 60 in a few minutes.
const _maxSearches = 40;

/// A page of NVD. The largest allowed, 2000, comes close to 10 MB.
const _nvdPageSize = 1000;

/// The longest period that NVD accepts in a request.
const _nvdLongestPeriod = Duration(days: 120);

/// How far back NVD is read the first time: older news would stay hidden
/// anyway.
const _nvdFirstPeriod = Duration(days: 7);

/// How much of the time already read NVD is asked for again. If the clock of the
/// phone is ahead, the last reading missed the changes of its last minutes.
const _nvdOverlap = Duration(hours: 1);

/// How far a source was read, to continue from there.
class Checkpoint {
  /// Creates a checkpoint.
  const Checkpoint({required this.time, this.etag, this.lastModified});

  /// When the reading started, in UTC.
  final DateTime time;

  /// The version of the last answer, if the source gives one.
  final String? etag;

  /// The date of the last answer, if the source gives one.
  final String? lastModified;
}

/// The result of reading a source. With onlyChanges the news that is not there
/// didn't change, rather than being gone.
typedef Reading = ({List<News> news, Checkpoint checkpoint, bool onlyChanges});

/// Reads the news of the sources, whatever their kind.
class SourceReader {
  /// Creates a reader. NVD allows 5 requests every 30 seconds: with [nvdPause]
  /// between them they are never more. Google doesn't say how many it allows:
  /// [googlePause] keeps them slow.
  SourceReader(
    this._downloader, {
    this.nvdPause = const Duration(seconds: 7),
    this.googlePause = const Duration(seconds: 2),
    this.parseTimeout = const Duration(seconds: 30),
  });

  final Downloader _downloader;

  /// The time between a request to NVD and the next.
  final Duration nvdPause;

  /// The time between the end of a search on Google News and the next one.
  final Duration googlePause;

  /// How long the parsing of an answer can take.
  final Duration parseTimeout;

  /// Ends when NVD can get the next request.
  Future<void> _nvdTurn = Future.value();

  /// Ends when Google News can get the next search.
  Future<void> _googleTurn = Future.value();

  /// Reads the news of [source] after [from] or, without it, all there is.
  ///
  /// It is up to the source to leave out the old news: feeds that didn't change
  /// have none, those that did have them all. The [filters] are only for Google
  /// News, which gets the words of those in use.
  ///
  /// A default source is not followed out of its sites. A feed of the user is:
  /// it can move, and the app knows nothing of its sites.
  ///
  /// Throws a [SourceException] if the source can't be read whole. For Google
  /// News the first search of each group of words is enough.
  Future<Reading> read(
    Source source, {
    required List<Filter> filters,
    Checkpoint? from,
  }) async {
    // NVD takes milliseconds, not microseconds.
    final now = DateTime.fromMillisecondsSinceEpoch(
      DateTime.now().millisecondsSinceEpoch,
      isUtc: true,
    );
    switch (source.kind) {
      case SourceKind.nvd:
        final start =
            from?.time.subtract(_nvdOverlap) ?? now.subtract(_nvdFirstPeriod);
        final news = await _readNvd(source, start, now);
        return (
          news: news,
          checkpoint: Checkpoint(time: now),
          onlyChanges: true,
        );
      case SourceKind.googleNews:
        final news = await _searchGoogle(source, filters);
        return (
          news: news,
          checkpoint: Checkpoint(time: now),
          onlyChanges: false,
        );
      case SourceKind.feed ||
          SourceKind.kev ||
          SourceKind.hibp ||
          SourceKind.githubAdvisories:
        final download = await _downloader.download(
          source.url,
          etag: from?.etag,
          lastModified: from?.lastModified,
          sites: defaultSites[source.key],
        );
        return (
          news: (await _parse(source.kind, download, parseTimeout)).news,
          checkpoint: Checkpoint(
            time: now,
            etag: download.etag,
            lastModified: download.lastModified,
          ),
          onlyChanges: download.body == null,
        );
    }
  }

  /// Reads the CVEs of NVD changed between [start] and [end], page by page.
  Future<List<News>> _readNvd(
    Source source,
    DateTime start,
    DateTime end,
  ) async {
    final news = <News>[];
    while (start.isBefore(end)) {
      final limit = start.add(_nvdLongestPeriod);
      final stop = limit.isBefore(end) ? limit : end;
      int? total;
      var index = 0;
      while (total == null || index < total) {
        final turn = _nvdTurn;
        _nvdTurn = turn.then((_) => Future.delayed(nvdPause));
        await turn;
        final download = await _downloader.download(
          source.url.replace(
            queryParameters: {
              'lastModStartDate': start.toIso8601String(),
              'lastModEndDate': stop.toIso8601String(),
              'resultsPerPage': '$_nvdPageSize',
              'startIndex': '$index',
            },
          ),
          sites: defaultSites[source.key],
        );
        final page = await _parse(SourceKind.nvd, download, parseTimeout);
        news.addAll(page.news);
        // A CVE changed in the meantime leaves this period, and those after it
        // move back: some may now be on the page read before.
        final gone = total == null ? 0 : total - page.total;
        index = gone > 0 ? max(0, index - gone) : index + _nvdPageSize;
        total = page.total;
      }
      start = stop;
    }
    return _withoutRepeated(news);
  }

  /// Searches on Google News the words of each of the [filters] in use.
  ///
  /// A much mentioned name can fill a search and hide the others: the full ones
  /// are split in two, as long as there are not too many.
  Future<List<News>> _searchGoogle(Source source, List<Filter> filters) async {
    final news = <News>[];
    final toSplit = Queue<List<String>>();

    /// Searches [keywords], and notes them if there may be more to find.
    Future<void> search(List<String> keywords) async {
      final found = await _searchOnce(source, keywords, _googlePeriod);
      news.addAll(found);
      if (found.length >= _fullSearch) toSplit.add(keywords);
    }

    final first = [
      for (final filter in filters)
        if (filter.active && filter.usesSource(source.key))
          ..._searches(filter.keywords),
    ];
    for (final keywords in first) {
      await search(keywords);
    }
    var left = _maxSearches - first.length;
    try {
      while (toSplit.isNotEmpty && left > 0) {
        final keywords = toSplit.removeFirst();
        if (keywords.length == 1) {
          news.addAll(await _searchOnce(source, keywords, _googleLastDay));
          left--;
          continue;
        }
        final half = keywords.length ~/ 2;
        for (final part in [
          keywords.sublist(0, half),
          keywords.sublist(half),
        ]) {
          if (left == 0) break;
          await search(part);
          left--;
        }
      }
    } catch (_) {
      // Whatever it is, what was found so far is worth more than an error, and
      // Google may be refusing us: better not to insist.
    }
    return _withoutRepeated(news);
  }

  /// Searches [keywords] in the articles of [period], when its turn comes: never
  /// two searches together, even of different readings of this reader. The app
  /// and the service have one each, so theirs can overlap.
  Future<List<News>> _searchOnce(
    Source source,
    List<String> keywords,
    String period,
  ) {
    final search = _googleTurn.then((_) async {
      final download = await _downloader.download(
        source.url.replace(
          queryParameters: {
            // The period comes first, so that Google never ignores it.
            'q': '$period (${keywords.join(' OR ')}) $googleNewsTerms',
            'hl': 'it',
            'gl': 'IT',
            'ceid': 'IT:it',
          },
        ),
        sites: defaultSites[source.key],
      );
      return (await _parse(source.kind, download, parseTimeout)).news;
    });
    _googleTurn = search
        .then((_) {}, onError: (_) {})
        .then((_) => Future.delayed(googlePause));
    return search;
  }
}

/// Returns [news] with each id only once.
List<News> _withoutRepeated(List<News> news) =>
    {for (final item in news) item.id: item}.values.toList();

/// Quotes [keywords] and splits them so that each search has at most
/// [_wordsPerSearch] words, counting the "OR" between them. A longer keyword has
/// a search of its own.
List<List<String>> _searches(List<String> keywords) {
  final searches = <List<String>>[];
  var room = 0;
  for (final keyword in keywords) {
    final words = keyword.split(' ').length;
    // One more for the "OR" before it.
    if (searches.isEmpty || words + 1 > room) {
      searches.add([]);
      room = _wordsPerSearch - words;
    } else {
      room -= words + 1;
    }
    searches.last.add('"${keyword.replaceAll('"', '')}"');
  }
  return searches;
}

/// Parses [download] on another isolate: a feed of some megabytes would freeze
/// the screen, and one made on purpose could keep the parser busy for hours.
/// After [timeout] the isolate is stopped.
Future<Parsed> _parse(
  SourceKind kind,
  Download download,
  Duration timeout,
) async {
  final body = download.body;
  if (body == null) return (news: <News>[], total: 0);
  final port = ReceivePort();
  final isolate = await Isolate.spawn(
    _parseAndSend,
    (port.sendPort, kind, body, download.charset),
    // If it dies without an answer, as when the memory is over, this is null.
    onExit: port.sendPort,
  );
  try {
    return switch (await port.first.timeout(timeout)) {
      final Parsed parsed => parsed,
      final SourceException e => throw e,
      _ => throw const SourceException(SourceProblem.unreadable),
    };
  } on TimeoutException {
    throw const SourceException(SourceProblem.parsingTooSlow);
  } finally {
    isolate.kill(priority: Isolate.immediate);
    port.close();
  }
}

/// Runs on the isolate of [_parse]: sends back the news, or the exception.
void _parseAndSend((SendPort, SourceKind, Uint8List, String?) message) {
  final (port, kind, body, charset) = message;
  Object answer;
  try {
    answer = parseResponse(kind, body, charset: charset);
  } on SourceException catch (e) {
    answer = e;
  }
  // Unlike send, exit doesn't copy the news.
  Isolate.exit(port, answer);
}
