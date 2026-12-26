import 'package:material_ui/material_ui.dart';

import '../filters/filter_store.dart';
import '../l10n/app_localizations.dart';
import '../l10n/texts.dart';
import 'news.dart';
import 'source.dart';
import 'source_list_screen.dart';
import 'source_reader.dart';
import 'source_store.dart';

/// Reads a source at once and shows what it has.
class SourceTestScreen extends StatefulWidget {
  /// Creates the trial of [source].
  const SourceTestScreen({
    super.key,
    required this.store,
    required this.filters,
    required this.reader,
    required this.source,
    required this.isSaved,
  });

  /// Where the result is noted.
  final SourceStore store;

  /// Where the filters are: Google News needs their words.
  final FilterStore filters;

  /// What reads the source.
  final SourceReader reader;

  /// The source to try.
  final Source source;

  /// Whether [source] is in [store] with this address, so that the result is
  /// worth noting.
  final bool isSaved;

  @override
  State<SourceTestScreen> createState() => _SourceTestScreenState();
}

class _SourceTestScreenState extends State<SourceTestScreen> {
  late final Future<List<News>> _news = _read();

  /// Reads the source and notes how it went.
  Future<List<News>> _read() async {
    final source = widget.source;
    try {
      final reading = await widget.reader.read(
        source,
        filters: await widget.filters.all(),
        // NVD has thousands of news a week, and lets us read them slowly: a
        // day is enough for a trial. The others always give all they have.
        from: source.kind == SourceKind.nvd
            ? Checkpoint(
                time: DateTime.now().toUtc().subtract(const Duration(days: 1)),
              )
            : null,
      );
      if (widget.isSaved) {
        await widget.store.recordSuccess(source.id!, reading.checkpoint.time);
      }
      return reading.news;
    } on SourceException catch (e) {
      if (widget.isSaved) await widget.store.recordError(source.id!, e);
      rethrow;
    }
  }

  /// The date, severity and CVEs of [news], those it has.
  String _details(AppLocalizations texts, News news) => [
    if (news.date case final date?) formatTime(context, date),
    if (news.severity case final severity?)
      texts.newsSeverity(texts.severity(severity)),
    ...news.cves,
  ].join(' · ');

  /// The list of [news], with how many they are at the top.
  Widget _list(AppLocalizations texts, List<News> news) => ListView.builder(
    itemCount: news.length + 1,
    itemBuilder: (_, index) {
      if (index == 0) {
        return ListTile(title: Text(texts.newsReceived(news.length)));
      }
      final item = news[index - 1];
      return ListTile(
        title: Text(item.title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _details(texts, item),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Text(item.text, maxLines: 3, overflow: TextOverflow.ellipsis),
          ],
        ),
      );
    },
  );

  /// A [message] in the middle of the screen.
  Widget _message(String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(message, textAlign: TextAlign.center),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.source.name)),
      body: FutureBuilder(
        future: _news,
        builder: (_, snapshot) => switch (snapshot) {
          AsyncSnapshot(error: final SourceException e) => _message(
            texts.sourceError(e),
          ),
          AsyncSnapshot(hasError: true) => _message(texts.unexpectedError),
          AsyncSnapshot(data: []) => _message(
            widget.source.kind == SourceKind.googleNews
                ? texts.noGoogleNews
                : texts.noNews,
          ),
          AsyncSnapshot(:final data?) => _list(texts, data),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}
