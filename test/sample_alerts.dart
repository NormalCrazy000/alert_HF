import 'package:alert_hf/alerts/checker.dart';
import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:sqflite/sqflite.dart';

import 'fake_reader.dart';

/// Adds to [db] an alert for each of [news], as new ones from the source with
/// the key [source], found by a filter with the name [filter].
///
/// The filter looks for every title, and is made if it is missing.
Future<void> addAlerts(
  Database db,
  List<News> news, {
  String filter = 'Tutto',
  String source = 'cert-agid',
}) async {
  final store = FilterStore(db);
  final old = (await store.all()).where((f) => f.name == filter).firstOrNull;
  await store.save(
    Filter(
      id: old?.id,
      name: filter,
      keywords: [for (final item in news) item.title],
      sources: {source},
    ),
  );
  final saved = (await store.all()).singleWhere((f) => f.name == filter);
  final [row] = await db.query(
    'sources',
    where: 'key = ?',
    whereArgs: [source],
  );
  // As if it was not the first check.
  await db.insert('watches', {
    'filter_id': saved.id,
    'source_id': row['id'],
  }, conflictAlgorithm: ConflictAlgorithm.ignore);
  await Checker(
    db,
    reader: FakeReader()
      ..newsOf[source] = news
      ..time = DateTime.now().toUtc(),
    isOnline: () async => true,
  ).check();
}
