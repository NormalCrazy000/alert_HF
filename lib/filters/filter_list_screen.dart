import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../invalid_data.dart';
import '../l10n/app_localizations.dart';
import '../l10n/texts.dart';
import '../sources/source_store.dart';
import 'filter.dart';
import 'filter_edit_screen.dart';
import 'filter_file.dart';
import 'filter_store.dart';

/// The list of filters, with export, import and the default ones in the
/// menu.
class FilterListScreen extends StatefulWidget {
  /// Creates the list of the filters in [store].
  const FilterListScreen({
    super.key,
    required this.store,
    required this.sources,
  });

  /// Where the filters are.
  final FilterStore store;

  /// Where the sources are, to choose those of a filter.
  final SourceStore sources;

  @override
  State<FilterListScreen> createState() => _FilterListScreenState();
}

class _FilterListScreenState extends State<FilterListScreen> {
  /// The filters shown, or null until they are read.
  List<Filter>? _filters;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  /// Reads the filters again and shows them.
  Future<void> _reload() async {
    final filters = await widget.store.all();
    if (mounted) setState(() => _filters = filters);
  }

  /// Opens [filter], or a new one, and shows the result once closed.
  Future<void> _edit([Filter? filter]) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => FilterEditScreen(
          store: widget.store,
          sources: widget.sources,
          filter: filter,
        ),
      ),
    );
    await _reload();
  }

  /// Switches [filter] on or off and shows the result.
  Future<void> _setActive(Filter filter, bool active) async {
    await widget.store.setActive(filter.id!, active);
    await _reload();
  }

  /// Saves every filter to a file chosen by the user.
  Future<void> _export() async {
    final texts = AppLocalizations.of(context);
    // As in 2026-12-26_15-30: ":" is not allowed in file names.
    final time = DateTime.now()
        .toIso8601String()
        .substring(0, 16)
        .replaceAll('T', '_')
        .replaceAll(':', '-');
    try {
      final uri = await FilePicker.saveFile(
        // The time makes each export a new file. android_file_picker before
        // 2.4.1 can leave the end of a longer old file when writing over it.
        fileName: texts.exportFileName(time),
        bytes: encodeFilters(await widget.store.all()),
        mimeType: 'application/json',
      );
      if (uri != null) _tell(texts.filtersExported);
    } on Exception {
      _tell(texts.fileNotSaved);
    }
  }

  /// Reads a file chosen by the user and, if it is valid, adds its filters in
  /// the way the user prefers.
  Future<void> _import() async {
    final texts = AppLocalizations.of(context);
    final List<Filter>? filters;
    try {
      filters = await _pickFilters();
    } on InvalidDataException catch (e) {
      return _explainRefusal(texts, texts.invalidData(e));
    } on Exception {
      return _explainRefusal(texts, texts.fileNotRead);
    }
    if (filters == null) return;

    final replaceAll = await _askHowToImport(texts, filters.length);
    if (replaceAll == null) return;
    final unknown = await widget.store.import(filters, replaceAll: replaceAll);
    await _reload();
    if (unknown.isEmpty) {
      _tell(texts.filtersImported(filters.length));
    } else {
      await _showUnknownSources(texts, unknown);
    }
  }

  /// Adds the default filters that are missing and tells how many. Without a
  /// question, as the others stay as they are.
  Future<void> _restore() async {
    final texts = AppLocalizations.of(context);
    final added = await widget.store.addDefaults();
    await _reload();
    _tell(texts.filtersRestored(added));
  }

  /// Returns the filters in a file chosen by the user, or null if the user
  /// gives up. Throws an [InvalidDataException] if the file is not valid.
  Future<List<Filter>?> _pickFilters() async {
    try {
      // Any type: some file managers don't recognize JSON and would grey it
      // out. The content is checked anyway.
      final file = await FilePicker.pickFile();
      if (file == null) return null;
      return decodeFilters(await readLimited(file.readAsByteStream()));
    } finally {
      // Android hands over a copy of the file, which would stay in the cache.
      await FilePicker.clearTemporaryFiles();
    }
  }

  /// Asks whether to replace every filter (true) or merge (false). Returns null
  /// if the user gives up.
  Future<bool?> _askHowToImport(AppLocalizations texts, int count) async {
    if (!mounted) return null;
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(texts.importTitle),
        content: Text(texts.importChoice(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(texts.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(texts.replaceAll),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(texts.merge),
          ),
        ],
      ),
    );
  }

  /// Tells which sources of the imported filters are not on this phone.
  Future<void> _showUnknownSources(
    AppLocalizations texts,
    Set<String> unknown,
  ) => _explain(
    texts,
    texts.importedTitle,
    texts.unknownSources(unknown.join('\n')),
  );

  /// Tells why a file was not imported.
  Future<void> _explainRefusal(AppLocalizations texts, String reason) =>
      _explain(texts, texts.refusedTitle, texts.fileRefused(reason));

  /// Shows a [message] until the user closes it.
  Future<void> _explain(
    AppLocalizations texts,
    String title,
    String message,
  ) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(texts.close),
          ),
        ],
      ),
    );
  }

  /// Shows a short [message] at the bottom of the screen.
  void _tell(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(texts.filters),
        actions: [
          PopupMenuButton<VoidCallback>(
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(value: _export, child: Text(texts.exportFilters)),
              PopupMenuItem(value: _import, child: Text(texts.importFilters)),
              PopupMenuItem(value: _restore, child: Text(texts.restoreFilters)),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _edit,
        tooltip: texts.newFilter,
        child: const Icon(Icons.add),
      ),
      body: switch (_filters) {
        null => const Center(child: CircularProgressIndicator()),
        [] => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(texts.noFilters, textAlign: TextAlign.center),
          ),
        ),
        final filters => ListView(
          // Room for the button, which would cover the last switch.
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            for (final filter in filters)
              ListTile(
                title: Text(filter.name),
                subtitle: Text(
                  filter.sources?.isEmpty ?? false
                      ? texts.filterWithoutSources
                      : filter.keywords.join(', '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Switch(
                  value: filter.active,
                  onChanged: (active) => _setActive(filter, active),
                ),
                onTap: () => _edit(filter),
              ),
          ],
        ),
      },
    );
  }
}
