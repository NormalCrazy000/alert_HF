import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'alerts/alert_list_screen.dart';
import 'alerts/alert_screen.dart';
import 'alerts/alert_store.dart';
import 'background/background.dart';
import 'background/tray.dart';
import 'filters/filter_list_screen.dart';
import 'filters/filter_store.dart';
import 'l10n/app_localizations.dart';
import 'settings/settings_screen.dart';
import 'settings/settings_store.dart';
import 'sources/source_list_screen.dart';
import 'sources/source_reader.dart';
import 'sources/source_store.dart';

/// The sections of the app, with the bar to move between them.
class HomeScreen extends StatefulWidget {
  /// Creates the sections on their data.
  const HomeScreen({
    super.key,
    required this.alerts,
    required this.filters,
    required this.sources,
    required this.settings,
    required this.reader,
    required this.background,
    required this.tray,
    required this.taps,
  });

  /// Where the alerts are.
  final AlertStore alerts;

  /// Where the filters are.
  final FilterStore filters;

  /// Where the sources are.
  final SourceStore sources;

  /// Where the settings are.
  final SettingsStore settings;

  /// What reads the sources.
  final SourceReader reader;

  /// What checks the sources.
  final Background background;

  /// The notifications.
  final Tray tray;

  /// The alerts of the notifications that the user taps, or null for the list.
  final Stream<int?> taps;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _section = 0;

  late final StreamSubscription<int?> _taps;

  /// How many alerts opened from a notification were closed: what is below
  /// must show what the user did with them.
  final _closed = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _taps = widget.taps.listen(_open);
  }

  @override
  void dispose() {
    _taps.cancel();
    _closed.dispose();
    super.dispose();
  }

  /// Opens the alert with this [id] or, without it, the list.
  Future<void> _open(int? id) async {
    if (id == null) {
      Navigator.popUntil(context, (route) => route.isFirst);
      setState(() => _section = 0);
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AlertScreen(
          store: widget.alerts,
          settings: widget.settings,
          id: id,
          checks: widget.background.results,
          closed: _closed,
        ),
      ),
    );
    if (mounted) _closed.value++;
  }

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    return Scaffold(
      body: switch (_section) {
        0 => AlertListScreen(
          store: widget.alerts,
          settings: widget.settings,
          background: widget.background,
          closed: _closed,
        ),
        1 => FilterListScreen(store: widget.filters, sources: widget.sources),
        2 => SourceListScreen(
          store: widget.sources,
          filters: widget.filters,
          settings: widget.settings,
          reader: widget.reader,
        ),
        _ => SettingsScreen(
          store: widget.settings,
          sources: widget.sources,
          background: widget.background,
          tray: widget.tray,
        ),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _section,
        onDestinationSelected: (section) => setState(() => _section = section),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.notifications),
            label: texts.alerts,
          ),
          NavigationDestination(
            icon: const Icon(Icons.filter_alt),
            label: texts.filters,
          ),
          NavigationDestination(
            icon: const Icon(Icons.rss_feed),
            label: texts.sources,
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings),
            label: texts.settings,
          ),
        ],
      ),
    );
  }
}
