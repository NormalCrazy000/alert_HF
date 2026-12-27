import 'package:sqflite/sqflite.dart';

import 'news.dart';
import 'source.dart';
import 'source_reader.dart';

/// For how long a source must fail before the user is told.
const _longFailure = Duration(hours: 24);

/// Thrown when saving a feed whose address is already among the sources.
class DuplicateSourceException implements Exception {}

/// Reads and writes the sources in the database.
class SourceStore {
  /// Creates a store on an open database.
  SourceStore(this._db);

  final Database _db;

  /// Returns every source: the default ones, then the others as they were added.
  Future<List<Source>> all() async {
    final rows = await _db.query(
      'sources',
      // An update can bring default sources after those of the user.
      orderBy: 'default_active IS NULL, id',
    );
    return rows.map(_fromRow).toList();
  }

  /// Adds a feed, or updates it if it has an id. Its links are not allowed until
  /// it is saved again with the same address: nobody has verified a new one.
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
        await _db.insert('sources', {
          ...row,
          'since': DateTime.now().millisecondsSinceEpoch,
        });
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
        await _startOver(txn, 'id = ? AND url <> ?', [
          source.id,
          '${source.url}',
        ]);
        if (source.active) {
          await _startOver(txn, 'id = ? AND active = 0', [source.id]);
        }
        // The alerts follow the feed to its new address, unless there are
        // already some with the same news from there.
        await txn.execute(
          'UPDATE OR IGNORE alerts SET source_key = ? '
          'WHERE source_key = (SELECT key FROM sources WHERE id = ?)',
          [source.key, source.id],
        );
        await txn.rawUpdate(
          'UPDATE sources SET allow_links = (? AND url = ?) WHERE id = ?',
          [source.allowsLinks ? 1 : 0, '${source.url}', source.id],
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

  /// Switches the source with this [id] on or off and sets its [interval] and,
  /// if given, whether it [allowsLinks]. For the default sources nothing else
  /// can change.
  Future<void> setSchedule(
    int id, {
    required bool active,
    int? interval,
    bool? allowsLinks,
  }) => _db.transaction((txn) async {
    if (active) await _startOver(txn, 'id = ? AND active = 0', [id]);
    await txn.update(
      'sources',
      {
        'active': active ? 1 : 0,
        'interval': interval,
        if (allowsLinks != null) 'allow_links': allowsLinks ? 1 : 0,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  });

  /// Notes that the source with this [id] was read at [time].
  Future<void> recordSuccess(int id, DateTime time) => _update(id, {
    'last_success': time.millisecondsSinceEpoch,
    'error': null,
    'failing': 0,
    'last_failure': null,
    'reported': 0,
  });

  /// Notes why the source with this [id] could not be read.
  Future<void> recordError(int id, SourceException error) =>
      _update(id, {'error': _errorText(error)});

  /// Notes that a check of [source], started at [time], failed. [every] is the
  /// time between a check of the source and the next. If the source started over
  /// in the meantime, as with another address, the failure is not its own.
  Future<void> recordFailedCheck(
    Source source,
    SourceException error,
    DateTime time, {
    required Duration every,
  }) => _db.rawUpdate(
    // The time between two failures counts up to twice the interval: when it is
    // longer the phone was off or without network, and says nothing of the
    // source.
    'UPDATE sources SET error = ?, last_check = ?, failing = failing + '
    'max(0, min(? - coalesce(last_failure, ?), ?)), last_failure = ? '
    'WHERE id = ? AND since = ?',
    [
      _errorText(error),
      time.millisecondsSinceEpoch,
      time.millisecondsSinceEpoch,
      time.millisecondsSinceEpoch,
      every.inMilliseconds * 2,
      time.millisecondsSinceEpoch,
      source.id,
      source.since!.millisecondsSinceEpoch,
    ],
  );

  /// Returns the active sources that have been failing for a day, of which the
  /// user was not told yet.
  Future<List<Source>> toReport() async {
    final rows = await _db.query(
      'sources',
      where: 'active = 1 AND reported = 0 AND failing >= ?',
      whereArgs: [_longFailure.inMilliseconds],
    );
    return rows.map(_fromRow).toList();
  }

  /// Notes that the user was told that the source with this [id] is failing.
  Future<void> markReported(int id) => _update(id, {'reported': 1});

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
  Future<void> restoreDefaults() => _db.transaction((txn) async {
    await _startOver(txn, 'active = 0 AND default_active = 1', []);
    await txn.execute(
      'UPDATE sources SET active = default_active, '
      'interval = default_interval, allow_links = default_allow_links '
      'WHERE default_active IS NOT NULL',
    );
  });
}

/// Makes the sources that fit [where] start now: they will be read whole, and
/// the news already there will not count as new.
Future<void> _startOver(
  Transaction txn,
  String where,
  List<Object?> arguments,
) async {
  await txn.rawDelete(
    'DELETE FROM watches WHERE source_id IN '
    '(SELECT id FROM sources WHERE $where)',
    arguments,
  );
  await txn.update(
    'sources',
    {
      'since': DateTime.now().millisecondsSinceEpoch,
      'last_check': null,
      'checkpoint': null,
      'etag': null,
      'last_modified': null,
      'failing': 0,
      'last_failure': null,
      'reported': 0,
    },
    where: where,
    whereArgs: arguments,
  );
}

/// Writes [error] as in the database: see [_fromRow] for the way back.
String _errorText(SourceException error) =>
    '${error.problem.name} ${error.detail}';

/// Returns the source stored in [row].
Source _fromRow(Map<String, Object?> row) {
  DateTime? time(String column) => switch (row[column]) {
    final int time => DateTime.fromMillisecondsSinceEpoch(time, isUtc: true),
    _ => null,
  };
  final checkpoint = time('checkpoint');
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
    allowsLinks: row['allow_links'] == 1,
    lastSuccess: time('last_success'),
    error: error == null
        ? null
        : SourceException(
            SourceProblem.values.byName(error.split(' ').first),
            error.substring(error.indexOf(' ') + 1),
          ),
    since: time('since'),
    lastCheck: time('last_check'),
    checkpoint: checkpoint == null
        ? null
        : Checkpoint(
            time: checkpoint,
            etag: row['etag'] as String?,
            lastModified: row['last_modified'] as String?,
          ),
  );
}
