import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/source.dart';
import 'package:alert_hf/sources/source_reader.dart';

/// Stands in for the reading of the sources from the network.
class FakeReader implements SourceReader {
  /// What every source has.
  List<News> news = const [];

  /// What the sources with these keys have, in place of [news].
  final newsOf = <String, List<News>>{};

  /// What reading throws, if anything.
  Exception? error;

  /// What reading the sources with these keys throws.
  final errorOf = <String, Exception>{};

  /// When the reading happens.
  DateTime time = DateTime.utc(2026);

  /// Whether the sources only tell what changed.
  bool onlyChanges = false;

  /// If set, readings wait for it to end.
  Future<void>? hold;

  /// What was asked in the last reading.
  ({Source source, List<Filter> filters, Checkpoint? from})? asked;

  @override
  Duration get nvdPause => Duration.zero;

  @override
  Duration get googlePause => Duration.zero;

  @override
  Duration get parseTimeout => Duration.zero;

  @override
  Future<Reading> read(
    Source source, {
    required List<Filter> filters,
    Checkpoint? from,
  }) async {
    asked = (source: source, filters: filters, from: from);
    if (hold case final hold?) await hold;
    if (errorOf[source.key] ?? error case final error?) throw error;
    return (
      news: newsOf[source.key] ?? news,
      checkpoint: Checkpoint(time: time, etag: 'v1'),
      onlyChanges: onlyChanges,
    );
  }
}
