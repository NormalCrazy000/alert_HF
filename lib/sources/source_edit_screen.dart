import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../filters/filter_store.dart';
import '../forms.dart';
import 'source.dart';
import 'source_list_screen.dart';
import 'source_reader.dart';
import 'source_store.dart';
import 'source_test_screen.dart';

/// The form to add a feed, or to change a source. Of the default sources only
/// the state and the interval can change.
class SourceEditScreen extends StatefulWidget {
  /// Creates the form for [source], or for a new feed if it is null.
  const SourceEditScreen({
    super.key,
    required this.store,
    required this.filters,
    required this.reader,
    this.source,
  });

  /// Where the source is saved.
  final SourceStore store;

  /// Where the filters are, to try the source.
  final FilterStore filters;

  /// What reads the source to try it.
  final SourceReader reader;

  /// The source to change.
  final Source? source;

  @override
  State<SourceEditScreen> createState() => _SourceEditScreenState();
}

class _SourceEditScreenState extends State<SourceEditScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.source?.name);
  late final _url = TextEditingController(text: widget.source?.url.toString());
  late final _interval = TextEditingController(
    text: widget.source?.interval?.toString(),
  );
  late bool _active = widget.source?.active ?? true;

  /// The address refused by the last save because another source has it.
  String? _takenUrl;

  bool get _isDefault => widget.source?.isDefault ?? false;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _interval.dispose();
    super.dispose();
  }

  /// The source as written in the form, which must be valid.
  Source _written() => _isDefault
      ? widget.source!
      : Source.custom(
          id: widget.source?.id,
          name: _name.text,
          url: _url.text,
          active: _active,
          interval: int.tryParse(_interval.text),
        );

  /// Saves the source and closes the form. If something is wrong, or the
  /// address is taken, it stays open and the field says why.
  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    try {
      if (_isDefault) {
        await widget.store.setSchedule(
          widget.source!.id!,
          active: _active,
          interval: int.tryParse(_interval.text),
        );
      } else {
        await widget.store.save(_written());
      }
    } on DuplicateSourceException {
      _takenUrl = _url.text;
      _form.currentState?.validate();
      return;
    }
    if (mounted) closeForm(context);
  }

  /// Deletes the feed, after a confirmation, and closes the form.
  Future<void> _delete() async {
    final confirmed = await confirm(
      context,
      question: 'Eliminare "${widget.source!.name}"?',
      action: 'Elimina',
    );
    if (!confirmed) return;
    await widget.store.delete(widget.source!);
    if (mounted) closeForm(context);
  }

  /// Reads the source as written in the form, even if not saved yet.
  void _try() {
    if (!_form.currentState!.validate()) return;
    final source = _written();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SourceTestScreen(
          store: widget.store,
          filters: widget.filters,
          reader: widget.reader,
          source: source,
          // The result says nothing about a saved source with another address.
          isSaved: source.url == widget.source?.url,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.source == null ? 'Nuova fonte' : 'Modifica fonte'),
      actions: [
        if (widget.source != null && !_isDefault)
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
            if (_isDefault)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(widget.source!.name),
                subtitle: Text('${widget.source!.url}'),
              )
            else ...[
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Nome'),
                validator: (value) => errorOf(
                  () => Source.custom(name: value!, url: 'https://x.it'),
                ),
              ),
              TextFormField(
                controller: _url,
                decoration: const InputDecoration(
                  labelText: 'Indirizzo',
                  helperText: 'Un feed RSS, Atom o RDF, con https://',
                ),
                keyboardType: TextInputType.url,
                autocorrect: false,
                validator: (value) => value == _takenUrl
                    ? 'Questo indirizzo c\'è già.'
                    : errorOf(() => Source.custom(name: 'x', url: value!)),
              ),
            ],
            if (widget.source?.kind == SourceKind.googleNews)
              const Text(googleNotice),
            TextFormField(
              controller: _interval,
              decoration: const InputDecoration(
                labelText: 'Intervallo in secondi',
                helperText:
                    'Almeno $minInterval. Vuoto: quello generale, '
                    '$defaultInterval.',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(7),
              ],
              validator: (value) => errorOf(
                () => Source.custom(
                  name: 'x',
                  url: 'https://x.it',
                  interval: int.tryParse(value!),
                ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Attiva'),
              value: _active,
              onChanged: (value) => setState(() => _active = value),
            ),
            OutlinedButton(onPressed: _try, child: const Text('Prova fonte')),
          ],
        ),
      ),
    ),
  );
}
