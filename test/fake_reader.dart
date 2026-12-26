import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/source.dart';
import 'package:alert_hf/sources/source_reader.dart';

/// Stands in for the reading of the sources from the network.
class FakeReader implements SourceReader {
  /// What every source has.
  List<News> news = const [];

  /// What reading throws, if anything.
  SourceException? error;

  /// What was asked in the last reading.
  ({Source source, List<Filter> filters, Checkpoint? from})? asked;

  @override
  Duration get nvdPause => Duration.zero;

  @override
  Duration get parseTimeout => Duration.zero;

  @override
  Future<Reading> read(
    Source source, {
    required List<Filter> filters,
    Checkpoint? from,
  }) async {
    asked = (source: source, filters: filters, from: from);
    if (error != null) throw error!;
    return (news: news, checkpoint: Checkpoint(time: DateTime.utc(2026)));
  }
}
