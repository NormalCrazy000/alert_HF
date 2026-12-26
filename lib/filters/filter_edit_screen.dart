import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'filter.dart';
import 'filter_store.dart';

/// The form to create a filter, or to change or delete an existing one.
class FilterEditScreen extends StatefulWidget {
  /// Creates the form for [filter], or for a new one if it is null.
  const FilterEditScreen({super.key, required this.store, this.filter});

  /// Where the filter is saved.
  final FilterStore store;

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

  /// The name refused by the last save because another filter has it.
  String? _takenName;

  @override
  void dispose() {
    _name.dispose();
    _keywords.dispose();
    _excluded.dispose();
    super.dispose();
  }

  /// Returns why [create] fails, or null. The rules are only in [Filter]: each
  /// field tries one with its own value and valid ones for the rest.
  String? _errorOf(Filter Function() create) {
    try {
      create();
      return null;
    } on FormatException catch (e) {
      return e.message;
    }
  }

  /// Closes the form, unless it is already closing: after a second tap or the
  /// back button, another pop would close the list behind it.
  void _close() {
    if (mounted && ModalRoute.of(context)!.isCurrent) Navigator.pop(context);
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
        ),
      );
    } on DuplicateNameException {
      _takenName = _name.text;
      _form.currentState?.validate();
      return;
    }
    _close();
  }

  /// Deletes the filter, after a confirmation, and closes the form.
  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Eliminare "${widget.filter!.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.store.delete(widget.filter!.id!);
    _close();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.filter == null ? 'Nuovo filtro' : 'Modifica filtro'),
      actions: [
        if (widget.filter != null)
          IconButton(
            onPressed: _delete,
            tooltip: 'Elimina',
            icon: const Icon(Icons.delete_outline),
          ),
        TextButton(onPressed: _save, child: const Text('Salva')),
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
              decoration: const InputDecoration(labelText: 'Nome'),
              validator: (value) => value == _takenName
                  ? 'Esiste già un filtro con questo nome.'
                  : _errorOf(() => Filter(name: value!, keywords: ['x'])),
            ),
            TextFormField(
              controller: _keywords,
              decoration: const InputDecoration(
                labelText: 'Parole da cercare',
                helperText: 'Una per riga: ne basta una per l\'avviso.',
              ),
              minLines: 2,
              maxLines: 6,
              validator: (value) => _errorOf(
                () => Filter(name: 'x', keywords: LineSplitter.split(value!)),
              ),
            ),
            TextFormField(
              controller: _excluded,
              decoration: const InputDecoration(
                labelText: 'Parole da escludere',
                helperText:
                    'Una per riga: se ce n\'è una, la notizia è ignorata.',
              ),
              minLines: 2,
              maxLines: 6,
              validator: (value) => _errorOf(
                () => Filter(
                  name: 'x',
                  keywords: ['x'],
                  excluded: LineSplitter.split(value!),
                ),
              ),
            ),
            DropdownButtonFormField<Severity?>(
              initialValue: _minSeverity,
              decoration: const InputDecoration(
                labelText: 'Gravità minima',
                helperText: 'Le notizie senza gravità passano comunque.',
              ),
              items: [
                const DropdownMenuItem(child: Text('Qualsiasi')),
                for (final severity in Severity.values)
                  DropdownMenuItem(
                    value: severity,
                    child: Text(severity.label),
                  ),
              ],
              onChanged: (value) => _minSeverity = value,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Attivo'),
              value: _active,
              onChanged: (value) => setState(() => _active = value),
            ),
          ],
        ),
      ),
    ),
  );
}
