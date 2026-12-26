import 'package:material_ui/material_ui.dart';

import 'filters/filter_list_screen.dart';
import 'filters/filter_store.dart';
import 'l10n/app_localizations.dart';
import 'sources/source_list_screen.dart';
import 'sources/source_reader.dart';
import 'sources/source_store.dart';

/// The sections of the app, with the bar to move between them.
class HomeScreen extends StatefulWidget {
  /// Creates the sections on their data.
  const HomeScreen({
    super.key,
    required this.filters,
    required this.sources,
    required this.reader,
  });

  /// Where the filters are.
  final FilterStore filters;

  /// Where the sources are.
  final SourceStore sources;

  /// What reads the sources.
  final SourceReader reader;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _section = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: _section == 0
        ? FilterListScreen(store: widget.filters, sources: widget.sources)
        : SourceListScreen(
            store: widget.sources,
            filters: widget.filters,
            reader: widget.reader,
          ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _section,
      onDestinationSelected: (section) => setState(() => _section = section),
      destinations: [
        NavigationDestination(
          icon: const Icon(Icons.filter_alt),
          label: AppLocalizations.of(context).filters,
        ),
        NavigationDestination(
          icon: const Icon(Icons.rss_feed),
          label: AppLocalizations.of(context).sources,
        ),
      ],
    ),
  );
}
