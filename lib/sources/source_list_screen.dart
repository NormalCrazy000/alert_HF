import 'package:material_ui/material_ui.dart';

import '../filters/filter_store.dart';
import '../forms.dart';
import '../l10n/app_localizations.dart';
import '../l10n/texts.dart';
import '../settings/settings_store.dart';
import 'source.dart';
import 'source_edit_screen.dart';
import 'source_reader.dart';
import 'source_store.dart';

/// The list of sources, with the state of each one.
class SourceListScreen extends StatefulWidget {
  /// Creates the list of the sources in [store].
  const SourceListScreen({
    super.key,
    required this.store,
    required this.filters,
    required this.settings,
    required this.reader,
  });

  /// Where the sources are.
  final SourceStore store;

  /// Where the filters are, to try the sources that need them.
  final FilterStore filters;

  /// Where the general interval is.
  final SettingsStore settings;

  /// What reads a source when the user tries it.
  final SourceReader reader;

  @override
  State<SourceListScreen> createState() => _SourceListScreenState();
}

class _SourceListScreenState extends State<SourceListScreen> {
  /// The sources shown: none until they are read.
  List<Source> _sources = const [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  /// Reads the sources again and shows them.
  Future<void> _reload() async {
    final sources = await widget.store.all();
    if (mounted) setState(() => _sources = sources);
  }

  /// Opens [source], or a new one, and shows the result once closed.
  Future<void> _edit([Source? source]) async {
    final interval = await widget.settings.interval();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SourceEditScreen(
          store: widget.store,
          filters: widget.filters,
          reader: widget.reader,
          generalInterval: interval,
          source: source,
        ),
      ),
    );
    await _reload();
  }

  /// Switches [source] on or off and shows the result.
  Future<void> _setActive(Source source, bool active) async {
    await widget.store.setSchedule(
      source.id!,
      active: active,
      interval: source.interval,
    );
    await _reload();
  }

  /// Puts the default sources back as they were, after a confirmation.
  Future<void> _restore() async {
    final confirmed = await confirm(
      context,
      question: AppLocalizations.of(context).restoreQuestion,
      action: AppLocalizations.of(context).restore,
    );
    if (!confirmed) return;
    await widget.store.restoreDefaults();
    await _reload();
  }

  /// The state of [source], under its name.
  Widget _subtitle(Source source) {
    final texts = AppLocalizations.of(context);
    final last = source.lastSuccess;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          last == null
              ? texts.neverChecked
              : texts.lastSuccess(formatTime(context, last)),
        ),
        if (source.error case final error?)
          Text(
            texts.sourceError(error),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        // The words are sent only for this source, and the user must know before
        // it happens.
        if (source.kind == SourceKind.googleNews) Text(texts.googleNotice),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(texts.sources),
        actions: [
          PopupMenuButton<VoidCallback>(
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: _restore,
                child: Text(texts.restoreDefaults),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _edit,
        tooltip: texts.newSource,
        child: const Icon(Icons.add),
      ),
      body: ListView(
        // Room for the button, which would cover the last switch.
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          for (final source in _sources)
            ListTile(
              title: Text(source.name),
              subtitle: _subtitle(source),
              trailing: Switch(
                value: source.active,
                onChanged: (active) => _setActive(source, active),
              ),
              onTap: () => _edit(source),
            ),
        ],
      ),
    );
  }
}

/// Writes [time] as day and hour of the phone, in the language of [context].
///
/// The month is in letters: English is also for phones of countries that write
/// the day first, where 01/02 would be read as another day.
String formatTime(BuildContext context, DateTime time) {
  final local = time.toLocal();
  final words = MaterialLocalizations.of(context);
  final hour = words.formatTimeOfDay(
    TimeOfDay.fromDateTime(local),
    alwaysUse24HourFormat: true,
  );
  return '${words.formatShortDate(local)} $hour';
}
