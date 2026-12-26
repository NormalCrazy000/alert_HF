import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'data/database.dart';
import 'filters/filter_store.dart';
import 'home_screen.dart';
import 'l10n/app_localizations.dart';
import 'sources/downloader.dart';
import 'sources/network.dart';
import 'sources/source_reader.dart';
import 'sources/source_store.dart';

/// Opens the database and starts the app.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await openAppDatabase(databaseFactory, 'alert_hf.db');
  runApp(
    AlertHfApp(
      filters: FilterStore(db),
      sources: SourceStore(db),
      reader: SourceReader(Downloader(publicClient())),
    ),
  );
}

/// The app, in Italian if the phone is in Italian and in English otherwise.
class AlertHfApp extends StatelessWidget {
  /// Creates the app on its data.
  const AlertHfApp({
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
  Widget build(BuildContext context) => MaterialApp(
    title: 'Alert HF',
    supportedLocales: AppLocalizations.supportedLocales,
    // Flutter would also look at the other languages the user knows, and show
    // Italian on a phone in German.
    localeListResolutionCallback: (languages, _) =>
        Locale(languages?.firstOrNull?.languageCode == 'it' ? 'it' : 'en'),
    // Not AppLocalizations.localizationsDelegates: it has the Material texts of
    // Flutter, while the widgets here look for those of material_ui.
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    theme: ThemeData(colorSchemeSeed: Colors.indigo),
    darkTheme: ThemeData(
      colorSchemeSeed: Colors.indigo,
      brightness: Brightness.dark,
    ),
    home: HomeScreen(filters: filters, sources: sources, reader: reader),
  );
}
