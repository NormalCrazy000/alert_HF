import 'package:sqflite/sqflite.dart';

import '../sources/source.dart';

/// Reads and writes the settings of the app, and how the last check went.
class SettingsStore {
  /// Creates a store on an open database, or on a transaction to write in it.
  SettingsStore(this._db);

  final DatabaseExecutor _db;

  /// How often the sources without an interval of their own are checked, in
  /// seconds.
  Future<int> interval() async =>
      int.parse(await _read('interval') ?? '$defaultInterval');

  /// Changes [interval] to these [seconds].
  Future<void> setInterval(int seconds) => _write('interval', '$seconds');

  /// Whether the user wants the automatic check. Android may have stopped it.
  Future<bool> isAutomatic() async => await _read('automatic') == '1';

  /// Notes whether the user wants the automatic check.
  Future<void> setAutomatic(bool on) => _write('automatic', on ? '1' : '0');

  /// Whether no link is ever opened, whatever its source allows. It is so until
  /// the user says otherwise: on a phone that is not up to date, opening a
  /// hacked page can be enough to be attacked.
  Future<bool> blocksLinks() async => await _read('block_links') != '0';

  /// Changes [blocksLinks].
  Future<void> setBlocksLinks(bool on) => _write('block_links', on ? '1' : '0');

  /// When the last check started, in UTC, or null if there was none.
  Future<DateTime?> lastCheck() async {
    final time = await _read('last_check');
    return time == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(int.parse(time), isUtc: true);
  }

  /// Notes that a check started at [time].
  Future<void> setLastCheck(DateTime time) =>
      _write('last_check', '${time.millisecondsSinceEpoch}');

  /// Whether the last attempt found no network.
  Future<bool> isOffline() async => await _read('offline') == '1';

  /// Notes whether the last attempt found no network.
  Future<void> setOffline(bool offline) =>
      _write('offline', offline ? '1' : '0');

  /// Whether the default filters were already added. It stays so even if the user
  /// deletes them.
  Future<bool> hasDefaultFilters() async =>
      await _read('default_filters') == '1';

  /// Notes that the default filters were added.
  Future<void> setDefaultFiltersAdded() => _write('default_filters', '1');

  /// Returns the value of [key], or null if it was never written.
  Future<String?> _read(String key) async {
    final rows = await _db.query(
      'settings',
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.firstOrNull?['value'] as String?;
  }

  /// Writes the [value] of [key].
  Future<void> _write(String key, String value) async {
    // Without network this comes every few seconds, always the same.
    if (await _read(key) == value) return;
    await _db.insert('settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
