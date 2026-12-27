import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../filters/filter_store.dart';
import '../forms.dart';
import '../l10n/app_localizations.dart';
import 'source.dart';
import 'source_reader.dart';
import 'source_store.dart';
import 'source_test_screen.dart';

/// The form to add a feed, or to change a source. Of the default sources only
/// the state, the interval and the permission to open links can change.
class SourceEditScreen extends StatefulWidget {
  /// Creates the form for [source], or for a new feed if it is null.
  const SourceEditScreen({
    super.key,
    required this.store,
    required this.filters,
    required this.reader,
    required this.generalInterval,
    this.source,
  });

  /// Where the source is saved.
  final SourceStore store;

  /// Where the filters are, to try the source.
  final FilterStore filters;

  /// What reads the source to try it.
  final SourceReader reader;

  /// How often the sources without an interval are checked, in seconds.
  final int generalInterval;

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

  late bool _allowsLinks = widget.source?.allowsLinks ?? false;

  /// The address refused by the last save because another source has it.
  String? _takenUrl;

  bool get _isDefault => widget.source?.isDefault ?? false;

  /// Whether the address in the form is not the saved one, so that nobody has
  /// verified it and its links can't be allowed yet.
  bool get _isNewAddress =>
      !_isDefault && Uri.tryParse(_url.text.trim()) != widget.source?.url;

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
          allowsLinks: _allowsLinks,
        );

  /// Saves the source and closes the form, after a confirmation if its address
  /// is new. If something is wrong, or the address is taken, it stays open and
  /// the field says why.
  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_isNewAddress) {
      final texts = AppLocalizations.of(context);
      final confirmed = await confirm(
        context,
        question: texts.unverifiedQuestion,
        details: texts.unverifiedDetails,
        action: texts.goOn,
      );
      if (!confirmed) return;
    }
    try {
      if (_isDefault) {
        await widget.store.setSchedule(
          widget.source!.id!,
          active: _active,
          interval: int.tryParse(_interval.text),
          allowsLinks: _allowsLinks,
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
      question: AppLocalizations.of(context)
          .deleteQuestion(widget.source!.name),
      action: AppLocalizations.of(context).delete,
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
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.source == null ? texts.newSource : texts.editSource),
        actions: [
          if (widget.source != null && !_isDefault)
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
              if (_isDefault)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(widget.source!.name),
                  subtitle: Text('${widget.source!.url}'),
                )
              else ...[
                TextFormField(
                  controller: _name,
                  decoration: InputDecoration(labelText: texts.name),
                  validator: (value) => errorOf(
                    context,
                    () => Source.custom(name: value!, url: 'https://x.it'),
                  ),
                ),
                TextFormField(
                  controller: _url,
                  decoration: InputDecoration(
                    labelText: texts.address,
                    helperText: texts.addressHelp,
                  ),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  // The permission to open links depends on it.
                  onChanged: (_) => setState(() {}),
                  validator: (value) => value == _takenUrl
                      ? texts.addressTaken
                      : errorOf(
                          context,
                          () => Source.custom(name: 'x', url: value!),
                        ),
                ),
              ],
              if (widget.source?.kind == SourceKind.googleNews)
                Text(texts.googleNotice),
              TextFormField(
                controller: _interval,
                decoration: InputDecoration(
                  labelText: texts.interval,
                  helperText: texts.intervalHelp(
                    minInterval,
                    widget.generalInterval,
                  ),
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(7),
                ],
                validator: (value) => errorOf(
                  context,
                  () => Source.custom(
                    name: 'x',
                    url: 'https://x.it',
                    interval: int.tryParse(value!),
                  ),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(texts.sourceActive),
                value: _active,
                onChanged: (value) => setState(() => _active = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(texts.allowLinks),
                subtitle: Text(
                  _isNewAddress ? texts.allowLinksLater : texts.allowLinksHelp,
                ),
                value: _allowsLinks && !_isNewAddress,
                onChanged: _isNewAddress
                    ? null
                    : (value) => setState(() => _allowsLinks = value),
              ),
              OutlinedButton(onPressed: _try, child: Text(texts.trySource)),
            ],
          ),
        ),
      ),
    );
  }
}
