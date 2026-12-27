import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../background/background.dart';
import '../l10n/app_localizations.dart';
import '../l10n/texts.dart';
import '../settings/settings_store.dart';
import '../sources/source_list_screen.dart';
import 'alert.dart';
import 'alert_screen.dart';
import 'alert_store.dart';

/// The list of alerts, with the button to check the sources now.
class AlertListScreen extends StatefulWidget {
  /// Creates the list of the alerts in [store].
  const AlertListScreen({
    super.key,
    required this.store,
    required this.settings,
    required this.background,
    required this.closed,
  });

  /// Where the alerts are.
  final AlertStore store;

  /// Where the settings are, for the links of the alerts.
  final SettingsStore settings;

  /// What checks the sources.
  final Background background;

  /// Notifies when an alert opened from a notification is closed.
  final Listenable closed;

  @override
  State<AlertListScreen> createState() => _AlertListScreenState();
}

class _AlertListScreenState extends State<AlertListScreen> {
  /// The alerts shown, or null until they are read.
  List<Alert>? _alerts;

  /// The filters and the sources to choose from.
  List<String> _filters = const [];
  Map<String, String> _sources = const {};

  /// What the user is looking for.
  String _search = '';
  AlertState? _state;
  String? _filter;
  String? _source;

  /// Whether a check asked from here is running.
  bool _isChecking = false;

  /// How many times the list was asked for: an answer that comes after a later
  /// question is dropped.
  int _asked = 0;

  late final StreamSubscription<void> _results;

  @override
  void initState() {
    super.initState();
    _results = widget.background.results.listen((_) => _reload());
    widget.closed.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    _results.cancel();
    widget.closed.removeListener(_reload);
    super.dispose();
  }

  /// Reads the alerts again and shows them.
  Future<void> _reload() async {
    final asked = ++_asked;
    final alerts = await widget.store.list(
      search: _search,
      state: _state,
      filter: _filter,
      source: _source,
    );
    final filters = await widget.store.filterNames();
    final sources = await widget.store.sourceNames();
    if (!mounted || asked != _asked) return;
    setState(() {
      _alerts = alerts;
      _filters = filters;
      _sources = sources;
    });
  }

  /// Applies a [choice] of the user and shows the result.
  void _select(VoidCallback choice) {
    setState(choice);
    _reload();
  }

  /// Checks the sources and says how it went.
  Future<void> _check() async {
    final texts = AppLocalizations.of(context);
    setState(() => _isChecking = true);
    try {
      final result = await widget.background.checkNow();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(texts.checkResult(result))));
    } finally {
      if (mounted) setState(() => _isChecking = false);
    }
  }

  /// Opens [alert] and shows what the user did with it once closed.
  Future<void> _open(Alert alert) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AlertScreen(
          store: widget.store,
          settings: widget.settings,
          id: alert.id,
          checks: widget.background.results,
          closed: widget.closed,
        ),
      ),
    );
    await _reload();
  }

  /// The menu to choose one of [values], from the value to its name, or [all].
  Widget _menu<T>(
    String all,
    Map<T, String> values,
    T? chosen,
    void Function(T?) choose,
  ) => DropdownButton<T?>(
    value: chosen,
    items: [
      DropdownMenuItem(child: Text(all)),
      for (final MapEntry(key: value, value: name) in values.entries)
        DropdownMenuItem(
          value: value,
          child: ConstrainedBox(
            // Names can be long, as the address of a deleted feed.
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(name, overflow: TextOverflow.ellipsis),
          ),
        ),
      // It stays chosen even if its last alert is gone.
      if (chosen != null && !values.containsKey(chosen))
        DropdownMenuItem(value: chosen, child: Text('$chosen')),
    ],
    onChanged: (value) => _select(() => choose(value)),
  );

  /// The search and the menus, over the list.
  Widget _choices(AppLocalizations texts) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          decoration: InputDecoration(
            labelText: texts.search,
            prefixIcon: const Icon(Icons.search),
          ),
          onChanged: (text) => _select(() => _search = text),
        ),
        Wrap(
          spacing: 16,
          children: [
            _menu(
              texts.allStates,
              {
                for (final state in AlertState.values)
                  state: texts.state(state),
              },
              _state,
              (state) => _state = state,
            ),
            _menu(
              texts.allFilters,
              {for (final name in _filters) name: name},
              _filter,
              (name) => _filter = name,
            ),
            _menu(texts.allSources, _sources, _source, (key) => _source = key),
          ],
        ),
      ],
    ),
  );

  /// The row of [alert].
  Widget _tile(AppLocalizations texts, Alert alert) {
    final isNew = alert.state == AlertState.unseen;
    return ListTile(
      title: Text(
        alert.news.title,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: isNew ? const TextStyle(fontWeight: FontWeight.bold) : null,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              texts.state(alert.state),
              alert.filters.join(', '),
              alert.sourceName,
              if (alert.news.date case final date?) formatTime(context, date),
            ].join(' · '),
          ),
          if (alert.news.text.isNotEmpty)
            Text(alert.news.text, maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      ),
      trailing: alert.muted
          ? Icon(Icons.notifications_off, semanticLabel: texts.muted)
          : null,
      onTap: () => _open(alert),
    );
  }

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final isWhole =
        _search.trim().isEmpty &&
        _state == null &&
        _filter == null &&
        _source == null;
    return Scaffold(
      appBar: AppBar(title: Text(texts.alerts)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isChecking ? null : _check,
        icon: _isChecking
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.refresh),
        label: Text(_isChecking ? texts.checking : texts.checkNow),
      ),
      body: Column(
        children: [
          _choices(texts),
          Expanded(
            child: switch (_alerts) {
              null => const Center(child: CircularProgressIndicator()),
              [] => Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    isWhole ? texts.noAlerts : texts.noMatchingAlerts,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              final alerts => ListView.builder(
                // Room for the button, which would cover the last alert.
                padding: const EdgeInsets.only(bottom: 88),
                itemCount: alerts.length,
                itemBuilder: (_, index) => _tile(texts, alerts[index]),
              ),
            },
          ),
        ],
      ),
    );
  }
}
