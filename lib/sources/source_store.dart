import 'package:sqflite/sqflite.dart';

import 'news.dart';
import 'source.dart';

/// Thrown when saving a feed whose address is already among the sources.
class DuplicateSourceException implements Exception {}

/// Reads and writes the sources in the database.
class SourceStore {
  /// Creates a store on an open database.
  SourceStore(this._db);

  final Database _db;

  /// Returns every source: the default ones, then the others as they were added.
  Future<List<Source>> all() async {
    final rows = await _db.query('sources', orderBy: 'id');
    return rows.map(_fromRow).toList();
  }

  /// Adds a feed, or updates it if it has an id.
  ///
  /// Throws a [DuplicateSourceException] if the address is already there.
  Future<void> save(Source source) async {
    final row = {
      'key': source.key,
      'name': source.name,
      'kind': source.kind.name,
      'url': '${source.url}',
      'active': source.active ? 1 : 0,
      'interval': source.interval,
    };
    try {
      if (source.id == null) {
        await _db.insert('sources', row);
        return;
      }
      await _db.transaction((txn) async {
        // What is known about the old address says nothing of the new one.
        await txn.update(
          'sources',
          {'last_success': null, 'error': null},
          where: 'id = ? AND url <> ?',
          whereArgs: [source.id, '${source.url}'],
        );
        await txn.update(
          'sources',
          row,
          where: 'id = ?',
          whereArgs: [source.id],
        );
      });
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) throw DuplicateSourceException();
      rethrow;
    }
  }

  /// Switches the source with this [id] on or off and sets its [interval]. For
  /// the default sources nothing else can change.
  Future<void> setSchedule(int id, {required bool active, int? interval}) =>
      _update(id, {'active': active ? 1 : 0, 'interval': interval});

  /// Notes that the source with this [id] was read at [time].
  Future<void> recordSuccess(int id, DateTime time) =>
      _update(id, {'last_success': time.millisecondsSinceEpoch, 'error': null});

  /// Notes why the source with this [id] could not be read.
  Future<void> recordError(int id, SourceException error) =>
      _update(id, {'error': '${error.problem.name} ${error.detail}'});

  /// Writes [values] in the row with this [id].
  Future<void> _update(int id, Map<String, Object?> values) =>
      _db.update('sources', values, where: 'id = ?', whereArgs: [id]);

  /// Deletes [source], unless it is a default one.
  Future<void> delete(Source source) => _db.delete(
    'sources',
    where: 'id = ? AND default_active IS NULL',
    whereArgs: [source.id],
  );

  /// Puts the default sources back as they came with the app. The feeds added
  /// by the user stay as they are.
  Future<void> restoreDefaults() => _db.execute(
    'UPDATE sources SET active = default_active, interval = default_interval '
    'WHERE default_active IS NOT NULL',
  );
}

/// Returns the source stored in [row].
Source _fromRow(Map<String, Object?> row) {
  final lastSuccess = row['last_success'] as int?;
  final error = row['error'] as String?;
  return Source(
    id: row['id'] as int,
    key: row['key'] as String,
    name: row['name'] as String,
    kind: SourceKind.values.byName(row['kind'] as String),
    url: Uri.parse(row['url'] as String),
    active: row['active'] == 1,
    interval: row['interval'] as int?,
    isDefault: row['default_active'] != null,
    lastSuccess: lastSuccess == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(lastSuccess, isUtc: true),
    error: error == null
        ? null
        : SourceException(
            SourceProblem.values.byName(error.split(' ').first),
            error.substring(error.indexOf(' ') + 1),
          ),
  );
}
