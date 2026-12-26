import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'data/database.dart';
import 'filters/filter_list_screen.dart';
import 'filters/filter_store.dart';

/// Opens the database and starts the app.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await openAppDatabase(databaseFactory, 'alert_hf.db');
  runApp(AlertHfApp(store: FilterStore(db)));
}

/// The app, in Italian whatever the language of the phone.
class AlertHfApp extends StatelessWidget {
  /// Creates the app on the filters in [store].
  const AlertHfApp({super.key, required this.store});

  /// Where the filters are.
  final FilterStore store;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Alert HF',
    locale: const Locale('it'),
    supportedLocales: const [Locale('it')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(colorSchemeSeed: Colors.indigo),
    darkTheme: ThemeData(
      colorSchemeSeed: Colors.indigo,
      brightness: Brightness.dark,
    ),
    home: FilterListScreen(store: store),
  );
}
