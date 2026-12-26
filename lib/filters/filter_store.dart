import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'filter.dart';

/// Thrown when saving a filter whose name belongs to another one.
class DuplicateNameException implements Exception {}

/// Reads and writes the filters in the database.
class FilterStore {
  /// Creates a store on an open database.
  FilterStore(this._db);

  final Database _db;

  /// Returns every filter, sorted by name.
  Future<List<Filter>> all() async {
    final rows = await _db.query('filters', orderBy: 'name_key');
    return rows.map(_fromRow).toList();
  }

  /// Adds [filter], or updates it if it has an id.
  ///
  /// Throws a [DuplicateNameException] if another filter has its name.
  Future<void> save(Filter filter) async {
    try {
      if (filter.id == null) {
        await _db.insert('filters', _toRow(filter));
      } else {
        await _db.update(
          'filters',
          _toRow(filter),
          where: 'id = ?',
          whereArgs: [filter.id],
        );
      }
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) throw DuplicateNameException();
      rethrow;
    }
  }

  /// Switches the filter with this [id] on or off.
  Future<void> setActive(int id, bool active) => _db.update(
    'filters',
    {'active': active ? 1 : 0},
    where: 'id = ?',
    whereArgs: [id],
  );

  /// Deletes the filter with this [id].
  Future<void> delete(int id) =>
      _db.delete('filters', where: 'id = ?', whereArgs: [id]);

  /// Writes the [filters] read from a file, all of them or none.
  ///
  /// A filter with the name of a stored one takes its place and keeps its id.
  /// The other stored filters stay, or go if [replaceAll] is true.
  Future<void> import(List<Filter> filters, {required bool replaceAll}) =>
      _db.transaction((txn) async {
        final rows = await txn.query('filters', columns: ['id', 'name_key']);
        final idsToReplace = {
          for (final row in rows) row['name_key']: row['id'],
        };
        final batch = txn.batch();
        for (final filter in filters) {
          // Not "ON CONFLICT DO UPDATE": the SQLite of Android 8 lacks it.
          final id = idsToReplace.remove(filter.nameKey);
          if (id == null) {
            batch.insert('filters', _toRow(filter));
          } else {
            batch.update(
              'filters',
              _toRow(filter),
              where: 'id = ?',
              whereArgs: [id],
            );
          }
        }
        if (replaceAll) {
          for (final id in idsToReplace.values) {
            batch.delete('filters', where: 'id = ?', whereArgs: [id]);
          }
        }
        await batch.commit(noResult: true);
      });
}

/// Returns the columns of [filter], without the id.
Map<String, Object?> _toRow(Filter filter) => {
  'name': filter.name,
  'name_key': filter.nameKey,
  'active': filter.active ? 1 : 0,
  'keywords': jsonEncode(filter.keywords),
  'excluded': jsonEncode(filter.excluded),
  'min_severity': filter.minSeverity?.name,
};

/// Returns the filter stored in [row].
Filter _fromRow(Map<String, Object?> row) {
  final severity = row['min_severity'] as String?;
  return Filter(
    id: row['id'] as int,
    name: row['name'] as String,
    active: row['active'] == 1,
    keywords: (jsonDecode(row['keywords'] as String) as List).cast(),
    excluded: (jsonDecode(row['excluded'] as String) as List).cast(),
    minSeverity: severity == null ? null : Severity.values.byName(severity),
  );
}
