import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'alerts/alert_store.dart';
import 'alerts/checker.dart';
import 'background/background.dart';
import 'background/phone.dart';
import 'background/tray.dart';
import 'data/database.dart';
import 'filters/filter_store.dart';
import 'home_screen.dart';
import 'l10n/app_localizations.dart';
import 'settings/settings_store.dart';
import 'sources/downloader.dart';
import 'sources/network.dart';
import 'sources/source_reader.dart';
import 'sources/source_store.dart';

/// Opens the database, adds the default filters the first time, starts the app
/// and, if it is wanted, the service.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await openAppDatabase(
    databaseFactory,
    databaseName,
    isAlone: !await isServiceRunning(),
  );
  final filters = FilterStore(db);
  await filters.addDefaultsOnce();
  final settings = SettingsStore(db);
  final reader = SourceReader(Downloader(publicClient()));
  final background = Background(
    Checker(db, reader: reader, isOnline: isPhoneOnline),
    settings,
    AlertStore(db),
  );
  final texts = await phoneTexts();
  // It keeps the taps until the screen is there to listen.
  final taps = StreamController<int?>();
  final tray = PhoneTray(texts.alerts);
  await tray.init(onTap: taps.add);
  runApp(
    AlertHfApp(
      alerts: AlertStore(db),
      filters: filters,
      sources: SourceStore(db),
      settings: settings,
      reader: reader,
      background: background,
      tray: tray,
      taps: taps.stream,
    ),
  );
  await background.init(texts);
}

/// The app, in Italian if the phone is in Italian and in English otherwise.
class AlertHfApp extends StatelessWidget {
  /// Creates the app on its data.
  const AlertHfApp({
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
  Widget build(BuildContext context) => MaterialApp(
    title: 'Alert HF',
    supportedLocales: AppLocalizations.supportedLocales,
    // Flutter would also look at the other languages the user knows, and show
    // Italian on a phone in German.
    localeListResolutionCallback: (languages, _) =>
        appLocale(languages?.firstOrNull?.languageCode),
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
    home: HomeScreen(
      alerts: alerts,
      filters: filters,
      sources: sources,
      settings: settings,
      reader: reader,
      background: background,
      tray: tray,
      taps: taps,
    ),
  );
}
