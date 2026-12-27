import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../settings/settings_store.dart';
import 'default_filters.dart';
import 'filter.dart';

/// Thrown when saving a filter whose name belongs to another one.
class DuplicateNameException implements Exception {}

/// Reads and writes the filters in the database.
class FilterStore {
  /// Creates a store on an open database.
  FilterStore(this._db);

  final Database _db;

  /// Returns every filter, sorted by name.
  Future<List<Filter>> all() => _readAll(_db);

  /// Does the work of [all] on [db], which can be a transaction.
  Future<List<Filter>> _readAll(DatabaseExecutor db) async {
    final rows = await db.query('filters', orderBy: 'name_key');
    final links = await db.rawQuery(
      'SELECT filter_id, key FROM filter_sources '
      'JOIN sources ON sources.id = source_id',
    );
    final sources = <int, Set<String>>{};
    for (final link in links) {
      (sources[link['filter_id'] as int] ??= {}).add(link['key'] as String);
    }
    return [
      for (final row in rows) _fromRow(row, sources[row['id']] ?? const {}),
    ];
  }

  /// Adds [filter], or updates it if it has an id.
  ///
  /// Throws a [DuplicateNameException] if another filter has its name.
  Future<void> save(Filter filter) async {
    try {
      await _db.transaction((txn) async {
        final stored = await _readAll(txn);
        final batch = txn.batch();
        _write(
          batch,
          filter,
          stored.where((other) => other.id == filter.id).firstOrNull,
        );
        await batch.commit(noResult: true);
      });
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) throw DuplicateNameException();
      rethrow;
    }
  }

  /// Switches the filter with this [id] on or off.
  Future<void> setActive(int id, bool active) async {
    final batch = _db.batch();
    if (active) _startOver(batch, 'id = ? AND active = 0', id);
    batch.update(
      'filters',
      {'active': active ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
    await batch.commit(noResult: true);
  }

  /// Deletes the filter with this [id].
  Future<void> delete(int id) =>
      _db.delete('filters', where: 'id = ?', whereArgs: [id]);

  /// Adds the default filters, unless it was already done on this phone: those
  /// that the user deleted don't come back.
  Future<void> addDefaultsOnce() async {
    // Before the transaction: at each start it could fail, or wait, if the
    // service is writing.
    if (await SettingsStore(_db).hasDefaultFilters()) return;
    await _db.transaction((txn) async {
      await _addDefaults(txn);
      // In the same transaction, so that the note is there only if they are.
      await SettingsStore(txn).setDefaultFiltersAdded();
    });
  }

  /// Adds the default filters that are missing, all of them or none, and returns
  /// how many. Those with the name of a stored one are not missing, however
  /// different it is.
  Future<int> addDefaults() => _db.transaction(_addDefaults);

  /// Does the work of [addDefaults] in [txn].
  Future<int> _addDefaults(Transaction txn) async {
    final names = {for (final filter in await _readAll(txn)) filter.nameKey};
    final missing = [
      for (final filter in defaultFilters)
        if (!names.contains(filter.nameKey)) filter,
    ];
    final batch = txn.batch();
    for (final filter in missing) {
      _write(batch, filter, null);
    }
    await batch.commit(noResult: true);
    return missing.length;
  }

  /// Writes the [filters] read from a file, all of them or none.
  ///
  /// A filter with the name of a stored one takes its place and keeps its id.
  /// The other stored filters stay, or go if [replaceAll] is true. Returns the
  /// keys of the sources that are not on this phone, which are left out.
  Future<Set<String>> import(
    List<Filter> filters, {
    required bool replaceAll,
  }) => _db.transaction((txn) async {
    final toReplace = {
      for (final filter in await _readAll(txn)) filter.nameKey: filter,
    };
    final batch = txn.batch();
    for (final filter in filters) {
      // Not "ON CONFLICT DO UPDATE": the SQLite of Android 8 lacks it.
      _write(batch, filter, toReplace.remove(filter.nameKey));
    }
    if (replaceAll) {
      for (final filter in toReplace.values) {
        batch.delete('filters', where: 'id = ?', whereArgs: [filter.id]);
      }
    }
    await batch.commit(noResult: true);
    final known = await txn.query('sources', columns: ['key', 'url']);
    return {for (final filter in filters) ...?filter.sources}
        .difference({for (final row in known) ...row.values});
  });
}

/// Adds to [batch] what makes the filter with this [id] start now, if it fits
/// [where]: the news already there will not count as new.
void _startOver(Batch batch, String where, int id) {
  batch.rawDelete(
    'DELETE FROM watches WHERE filter_id IN '
    '(SELECT id FROM filters WHERE $where)',
    [id],
  );
  batch.update(
    'filters',
    {'since': DateTime.now().millisecondsSinceEpoch},
    where: where,
    whereArgs: [id],
  );
}

/// Adds to [batch] the writing of [filter] and of its sources, in place of the
/// [stored] one if there is one. Unknown sources are skipped.
void _write(Batch batch, Filter filter, Filter? stored) {
  final id = stored?.id;
  if (stored == null || id == null) {
    batch.insert('filters', {
      ..._toRow(filter),
      'since': DateTime.now().millisecondsSinceEpoch,
    });
  } else {
    // Not for a new name alone: what came out since the last check would pass
    // for already seen.
    if (!filter.findsSameAs(stored) || filter.active && !stored.active) {
      _startOver(batch, 'id = ?', id);
    }
    batch.update(
      'alert_filters',
      {'name': filter.name},
      where: 'filter_id = ?',
      whereArgs: [id],
    );
    batch.update('filters', _toRow(filter), where: 'id = ?', whereArgs: [id]);
    batch.delete('filter_sources', where: 'filter_id = ?', whereArgs: [id]);
  }
  for (final key in filter.sources ?? const <String>{}) {
    // By name, as the id of a new filter is not known yet. The source by address
    // too: a feed of the user can have become a default one after the file was
    // exported. So a file can name the same source twice.
    batch.rawInsert(
      'INSERT OR IGNORE INTO filter_sources SELECT filters.id, sources.id '
      'FROM filters, sources WHERE name_key = ? AND ? IN (key, url)',
      [filter.nameKey, key],
    );
  }
}

/// Returns the columns of [filter], without the id.
Map<String, Object?> _toRow(Filter filter) => {
  'name': filter.name,
  'name_key': filter.nameKey,
  'active': filter.active ? 1 : 0,
  'keywords': jsonEncode(filter.keywords),
  'excluded': jsonEncode(filter.excluded),
  'min_severity': filter.minSeverity?.name,
  'all_sources': filter.sources == null ? 1 : 0,
};

/// Returns the filter stored in [row], with the [sources] linked to it.
Filter _fromRow(Map<String, Object?> row, Set<String> sources) {
  final severity = row['min_severity'] as String?;
  return Filter(
    id: row['id'] as int,
    name: row['name'] as String,
    active: row['active'] == 1,
    keywords: (jsonDecode(row['keywords'] as String) as List).cast(),
    excluded: (jsonDecode(row['excluded'] as String) as List).cast(),
    minSeverity: severity == null ? null : Severity.values.byName(severity),
    sources: row['all_sources'] == 1 ? null : sources,
    since: DateTime.fromMillisecondsSinceEpoch(
      row['since'] as int,
      isUtc: true,
    ),
  );
}
