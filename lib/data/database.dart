import 'package:sqflite/sqflite.dart';

/// The SQL statements that build the database, one list per version.
///
/// Phones out there already ran them: never change a list, add a new one.
const migrations = [
  [
    // AUTOINCREMENT never gives the id of a deleted filter to a new one.
    // name_key is the name without case and accents, keywords and excluded are
    // JSON lists.
    '''
    CREATE TABLE filters (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      name_key TEXT NOT NULL UNIQUE,
      active INTEGER NOT NULL,
      keywords TEXT NOT NULL,
      excluded TEXT NOT NULL,
      min_severity TEXT
    )
    ''',
  ],
];

/// Opens the database at [path], creating or updating it as needed.
///
/// Tests pass their own [steps] in place of [migrations].
Future<Database> openAppDatabase(
  DatabaseFactory factory,
  String path, {
  List<List<String>> steps = migrations,
}) => factory.openDatabase(
  path,
  options: OpenDatabaseOptions(
    version: steps.length,
    onCreate: (db, version) => _migrate(db, steps),
    onUpgrade: (db, from, to) => _migrate(db, steps.skip(from)),
  ),
);

/// Runs [steps] in order. sqflite wraps them in a transaction, so a failure
/// leaves the database as it was.
Future<void> _migrate(Database db, Iterable<List<String>> steps) async {
  for (final sql in steps.expand((step) => step)) {
    await db.execute(sql);
  }
}
