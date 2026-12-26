import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../forms.dart';
import '../l10n/app_localizations.dart';
import '../l10n/texts.dart';
import '../sources/source.dart';
import '../sources/source_store.dart';
import 'filter.dart';
import 'filter_store.dart';

/// The form to create a filter, or to change or delete an existing one.
class FilterEditScreen extends StatefulWidget {
  /// Creates the form for [filter], or for a new one if it is null.
  const FilterEditScreen({
    super.key,
    required this.store,
    required this.sources,
    this.filter,
  });

  /// Where the filter is saved.
  final FilterStore store;

  /// Where the sources to choose from are.
  final SourceStore sources;

  /// The filter to change.
  final Filter? filter;

  @override
  State<FilterEditScreen> createState() => _FilterEditScreenState();
}

class _FilterEditScreenState extends State<FilterEditScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.filter?.name);
  // One word per line: unlike a comma, a line break can't be part of a word.
  late final _keywords = TextEditingController(
    text: widget.filter?.keywords.join('\n'),
  );
  late final _excluded = TextEditingController(
    text: widget.filter?.excluded.join('\n'),
  );
  late bool _active = widget.filter?.active ?? true;
  late Severity? _minSeverity = widget.filter?.minSeverity;

  /// The sources to choose from: none until they are read.
  List<Source> _sources = const [];
  late bool _allSources = widget.filter?.sources == null;

  /// The keys of the chosen sources. They count only without [_allSources].
  late final Set<String> _chosen = {...?widget.filter?.sources};

  /// The name refused by the last save because another filter has it.
  String? _takenName;

  @override
  void dispose() {
    _name.dispose();
    _keywords.dispose();
    _excluded.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadSources();
  }

  /// Reads the sources to choose from.
  Future<void> _loadSources() async {
    final sources = await widget.sources.all();
    if (mounted) setState(() => _sources = sources);
  }

  /// Saves the filter and closes the form. If something is wrong, or the name is
  /// taken, it stays open and the field says why.
  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    try {
      await widget.store.save(
        Filter(
          id: widget.filter?.id,
          name: _name.text,
          active: _active,
          keywords: LineSplitter.split(_keywords.text),
          excluded: LineSplitter.split(_excluded.text),
          minSeverity: _minSeverity,
          sources: _allSources ? null : _chosen,
        ),
      );
    } on DuplicateNameException {
      _takenName = _name.text;
      _form.currentState?.validate();
      return;
    }
    if (mounted) closeForm(context);
  }

  /// Deletes the filter, after a confirmation, and closes the form.
  Future<void> _delete() async {
    final confirmed = await confirm(
      context,
      question: AppLocalizations.of(context)
          .deleteQuestion(widget.filter!.name),
      action: AppLocalizations.of(context).delete,
    );
    if (!confirmed) return;
    await widget.store.delete(widget.filter!.id!);
    if (mounted) closeForm(context);
  }

  /// The choice between every source and some of them.
  Widget _sourceChoice() {
    final sendsToGoogle = _sources.any(
      (s) =>
          s.kind == SourceKind.googleNews &&
          s.active &&
          (_allSources || _chosen.contains(s.key)),
    );
    return FormField<void>(
      validator: (_) => _allSources || _chosen.isNotEmpty
          ? null
          : AppLocalizations.of(context).chooseSource,
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(AppLocalizations.of(context).allSources),
            value: _allSources,
            onChanged: (value) => setState(() => _allSources = value),
          ),
          if (field.errorText case final error?)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (!_allSources)
            for (final source in _sources)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(source.name),
                subtitle: source.active
                    ? null
                    : Text(AppLocalizations.of(context).sourceOff),
                value: _chosen.contains(source.key),
                onChanged: (chosen) => setState(
                  () => chosen!
                      ? _chosen.add(source.key)
                      : _chosen.remove(source.key),
                ),
              ),
          if (sendsToGoogle) Text(AppLocalizations.of(context).googleNotice),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.filter == null ? texts.newFilter : texts.editFilter),
        actions: [
          if (widget.filter != null)
            IconButton(
              onPressed: _delete,
              tooltip: texts.delete,
              icon: const Icon(Icons.delete_outline),
            ),
          TextButton(onPressed: _save, child: Text(texts.save)),
        ],
      ),
      body: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            spacing: 16,
            children: [
              TextFormField(
                controller: _name,
                decoration: InputDecoration(labelText: texts.name),
                validator: (value) => value == _takenName
                    ? texts.nameTaken
                    : errorOf(
                        context,
                        () => Filter(name: value!, keywords: ['x']),
                      ),
              ),
              TextFormField(
                controller: _keywords,
                decoration: InputDecoration(
                  labelText: texts.keywords,
                  helperText: texts.keywordsHelp,
                ),
                minLines: 2,
                maxLines: 6,
                validator: (value) => errorOf(
                  context,
                  () => Filter(name: 'x', keywords: LineSplitter.split(value!)),
                ),
              ),
              TextFormField(
                controller: _excluded,
                decoration: InputDecoration(
                  labelText: texts.excluded,
                  helperText: texts.excludedHelp,
                ),
                minLines: 2,
                maxLines: 6,
                validator: (value) => errorOf(
                  context,
                  () => Filter(
                    name: 'x',
                    keywords: ['x'],
                    excluded: LineSplitter.split(value!),
                  ),
                ),
              ),
              DropdownButtonFormField<Severity?>(
                initialValue: _minSeverity,
                decoration: InputDecoration(
                  labelText: texts.minSeverity,
                  helperText: texts.minSeverityHelp,
                ),
                items: [
                  DropdownMenuItem(child: Text(texts.anySeverity)),
                  for (final severity in Severity.values)
                    DropdownMenuItem(
                      value: severity,
                      child: Text(texts.severity(severity)),
                    ),
                ],
                onChanged: (value) => _minSeverity = value,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(texts.filterActive),
                value: _active,
                onChanged: (value) => setState(() => _active = value),
              ),
              _sourceChoice(),
            ],
          ),
        ),
      ),
    );
  }
}
