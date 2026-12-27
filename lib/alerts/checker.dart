import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../filters/filter.dart';
import '../filters/filter_store.dart';
import '../filters/text_match.dart';
import '../settings/settings_store.dart';
import '../sources/news.dart';
import '../sources/plain_text.dart';
import '../sources/source.dart';
import '../sources/source_reader.dart';
import '../sources/source_store.dart';
import 'alert.dart';

/// News older than this when a filter starts is not worth showing.
const _hiddenAfter = Duration(days: 7);

/// How long an alert stays after its news is gone from the source.
const _keptFor = Duration(days: 365);

/// How late a source can come out with news of a given date. Some only write the
/// day, which starts before the news does.
const _dateSlack = Duration(days: 1);

/// How a check went: how many sources were read, how many of them failed, and
/// how many alerts are new or changed. If there was no network, nothing else
/// counts.
typedef CheckResult = ({
  bool offline,
  int checked,
  int failed,
  int found,
  int changed,
});

/// How the check of a single source went.
enum _Outcome { done, failed, offline }

/// Reads the sources, looks for the news the filters want and keeps it as
/// alerts, telling what is new or changed from what is already known.
class Checker {
  /// Creates a checker on an open database. [isOnline] tells whether the phone
  /// has a network.
  Checker(
    this._db, {
    required this.reader,
    required this.isOnline,
    this.now = DateTime.now,
  }) : _filters = FilterStore(_db),
       _sources = SourceStore(_db),
       _settings = SettingsStore(_db);

  final Database _db;
  final FilterStore _filters;
  final SourceStore _sources;
  final SettingsStore _settings;

  /// What reads the sources.
  final SourceReader reader;

  /// Whether the phone has a network.
  final Future<bool> Function() isOnline;

  /// The clock of the phone.
  final DateTime Function() now;

  /// How many checks are running or waiting for their turn.
  int _running = 0;

  /// Ends with the last of the checks asked so far.
  Future<void> _last = Future.value();

  /// Whether a check is running.
  bool get isBusy => _running > 0;

  /// Ends when no check is running.
  Future<void> get idle => _last;

  /// Whether [stop] was called.
  bool _stopped = false;

  /// Leaves the check that is running, if any, without saving anything more.
  /// Ends when the database is free: a transaction left open would stop everyone
  /// else for good.
  Future<void> stop() async {
    _stopped = true;
    await _db.transaction((_) async {});
  }

  /// Checks the active sources that some active filter uses or, with [dueOnly],
  /// those of them whose interval is over. If a check is already running, waits
  /// for it to end.
  Future<CheckResult> check({bool dueOnly = false}) {
    _running++;
    final result = _last
        .then((_) => _check(dueOnly))
        .whenComplete(() => _running--);
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// Does the work of [check].
  Future<CheckResult> _check(bool dueOnly) async {
    final start = now();
    final general = await _settings.interval();
    final filters = [
      for (final filter in await _filters.all())
        if (filter.active) filter,
    ];
    final sources = [
      for (final source in await _sources.all())
        if (source.active &&
            filters.any((filter) => filter.usesSource(source.key)) &&
            (!dueOnly || source.isDue(start, general)))
          source,
    ];
    var (found, changed) = (0, 0);
    CheckResult result(List<_Outcome> outcomes) => (
      offline: outcomes.contains(_Outcome.offline),
      checked: outcomes.length,
      failed: outcomes.where((o) => o == _Outcome.failed).length,
      found: found,
      changed: changed,
    );
    if (sources.isEmpty) return result([]);
    if (!await isOnline()) {
      await _settings.setOffline(true);
      return result([_Outcome.offline]);
    }

    /// Checks one [source]. It never throws: the others must go on.
    Future<_Outcome> checkSource(Source source) async {
      final users = [
        for (final filter in filters)
          if (filter.usesSource(source.key)) filter,
      ];
      try {
        final reading = await reader.read(
          source,
          filters: users,
          from: await _startOf(source, users),
        );
        final saved = await _save(source, users, reading, start);
        found += saved.found;
        changed += saved.changed;
        return _Outcome.done;
      } catch (e) {
        // Whatever it is, the user must know that this source is not checked.
        final error = e is SourceException
            ? e
            : const SourceException(SourceProblem.unreadable);
        final isNetwork =
            error.problem == SourceProblem.unreachable ||
            error.problem == SourceProblem.tooSlow;
        if (isNetwork && !await isOnline()) return _Outcome.offline;
        await _sources.recordFailedCheck(
          source,
          error,
          start,
          every: source.every(general),
        );
        return _Outcome.failed;
      }
    }

    // Together, as NVD alone can take minutes.
    final outcomes = await Future.wait(sources.map(checkSource));
    if (_stopped) return result(outcomes);
    await _deleteOrphans(start);
    final offline = outcomes.contains(_Outcome.offline);
    await _settings.setOffline(offline);
    if (!offline) await _settings.setLastCheck(start);
    return result(outcomes);
  }

  /// Returns where to read [source] from for these [filters]. If it is the first
  /// time for one of them, it needs the old news too.
  Future<Checkpoint?> _startOf(Source source, List<Filter> filters) async {
    final checkpoint = source.checkpoint;
    if (checkpoint == null) return null;
    final watching = await _watching(_db, source);
    if (filters.every((filter) => watching.contains(filter.id))) {
      return checkpoint;
    }
    // Without etag the source sends all it has. Those read by date go back to a
    // week, or more if the other filters missed more than that.
    final week = now().toUtc().subtract(_hiddenAfter);
    return Checkpoint(
      time: checkpoint.time.isBefore(week) ? checkpoint.time : week,
    );
  }

  /// Returns the ids of the filters already checked on [source].
  Future<Set<int>> _watching(DatabaseExecutor db, Source source) async {
    final rows = await db.query(
      'watches',
      columns: ['filter_id'],
      where: 'source_id = ?',
      whereArgs: [source.id],
    );
    return {for (final row in rows) row['filter_id'] as int};
  }

  /// Saves what the [filters] look for in this [reading] of [source], all of it
  /// or nothing. Returns how many alerts are new and how many changed.
  Future<({int found, int changed})> _save(
    Source source,
    List<Filter> filters,
    Reading reading,
    DateTime start,
  ) async {
    // Before the transaction, which stops the other writings: it takes a while.
    final matches = await _match(filters, reading.news);
    // Not even an empty transaction: [stop] has already waited for the last.
    if (_stopped) return (found: 0, changed: 0);
    return _db.transaction((txn) async {
      if (_stopped) return (found: 0, changed: 0);
      // The user may have changed them during the reading: they will start over
      // at the next check.
      if (!await _isUnchanged(txn, 'sources', source.id!, source.since!)) {
        return (found: 0, changed: 0);
      }
      final current = {
        for (final filter in filters)
          if (await _isUnchanged(txn, 'filters', filter.id!, filter.since!))
            filter,
      };
      final saving = _Saving(
        txn,
        source: source,
        filters: current,
        watching: await _watching(txn, source),
        time: reading.checkpoint.time,
      );
      if (reading.onlyChanges) await saving.keepOthers();
      for (var at = 0; at < matches.length; at += _Saving.maxNews) {
        await saving.save(matches.skip(at).take(_Saving.maxNews).toList());
      }
      await saving.finish(reading.checkpoint, start);
      return (found: saving.found, changed: saving.changed);
    });
  }

  /// Whether the row of [table] with this [id] is active and started at [since],
  /// as when it was read.
  Future<bool> _isUnchanged(
    Transaction txn,
    String table,
    int id,
    DateTime since,
  ) async {
    final rows = await txn.query(
      table,
      columns: ['id'],
      where: 'id = ? AND active = 1 AND since = ?',
      whereArgs: [id, since.millisecondsSinceEpoch],
    );
    return rows.isNotEmpty;
  }

  /// Pairs [news] with those of the [filters] that look for it. Of news with the
  /// same id only the first stays: the others would look like changes.
  Future<List<(News, List<Filter>)>> _match(
    List<Filter> filters,
    List<News> news,
  ) async {
    final matches = <(News, List<Filter>)>[];
    final ids = <String>{};
    for (final item in news) {
      if (!ids.add(item.id)) continue;
      matches.add((
        item,
        [
          for (final filter in filters)
            if (_wants(filter, item.title, item.text, item.severity)) filter,
        ],
      ));
      // NVD can have thousands: now and then, let the screen move.
      if (matches.length % 100 == 0) await Future<void>.delayed(Duration.zero);
    }
    return matches;
  }

  /// Deletes the old alerts of the sources no longer in use. For the others it
  /// is up to each check, which knows what is still there.
  Future<void> _deleteOrphans(DateTime time) => _db.delete(
    'alerts',
    where:
        'last_seen < ? AND source_key NOT IN '
        '(SELECT key FROM sources WHERE active = 1)',
    whereArgs: [time.subtract(_keptFor).millisecondsSinceEpoch],
  );
}

/// Whether [filter] looks for news with this [title], [text] and [severity].
bool _wants(Filter filter, String title, String text, Severity? severity) =>
    filter.matches('$title\n$text', severity: severity);

/// The saving of a reading, inside its transaction.
class _Saving {
  _Saving(
    this.txn, {
    required this.source,
    required this.filters,
    required this.watching,
    required this.time,
  });

  /// How much news fits in a query: the SQLite of Android takes 999 values.
  static const maxNews = 500;

  final Transaction txn;
  final Source source;

  /// The filters checked, without those changed in the meantime.
  final Set<Filter> filters;

  /// The ids of the filters for which this is not the first check.
  final Set<int> watching;

  /// When the source was read.
  final DateTime time;

  /// How many alerts are new.
  int found = 0;

  /// How many alerts changed.
  int changed = 0;

  /// The alerts whose news is still in the source.
  final _present = <int>[];

  /// Notes that the news of the last reading is still there: the source didn't
  /// repeat it because it is the same. If the source has just started over, there
  /// is no last reading to go by, and all of its news stays.
  Future<void> keepOthers() {
    final last = source.checkpoint?.time.millisecondsSinceEpoch;
    return txn.update(
      'alerts',
      {'last_seen': time.millisecondsSinceEpoch},
      where: 'source_key = ?${last == null ? '' : ' AND last_seen = ?'}',
      whereArgs: [source.key, ?last],
    );
  }

  /// Saves the news in [matches], at most [maxNews] at a time.
  Future<void> save(List<(News, List<Filter>)> matches) async {
    final rows = await txn.query(
      'alerts',
      where:
          'source_key = ? AND news_id IN '
          '(${List.filled(matches.length, '?').join(', ')})',
      whereArgs: [source.key, for (final (news, _) in matches) news.id],
    );
    final stored = {for (final row in rows) row['news_id']: row};
    for (final (news, wanted) in matches) {
      final by = wanted.where(filters.contains).toList();
      final row = stored[news.id];
      if (row == null) {
        if (by.isNotEmpty) await _add(news, by);
      } else {
        _present.add(row['id'] as int);
        await _update(row, news, by);
      }
    }
  }

  /// Adds the alert for [news], found by the filters in [by].
  Future<void> _add(News news, List<Filter> by) async {
    final isNew = by.any((filter) => !_wasThere(news, filter));
    final isHidden =
        !isNew && (news.date?.isBefore(time.subtract(_hiddenAfter)) ?? false);
    // What a filter already in use finds is told on its own, even if another
    // filter is at its first check.
    final notice = by.any((f) => watching.contains(f.id) && !_wasThere(news, f))
        ? Notice.found
        : !isHidden && by.any((f) => !watching.contains(f.id))
        ? Notice.first
        : null;
    final id = await txn.insert('alerts', {
      'source_key': source.key,
      'news_id': news.id,
      ..._columns(news),
      'state': (isNew ? AlertState.unseen : AlertState.seen).name,
      'hidden': isHidden ? 1 : 0,
      'notice': notice?.name,
      'updated': time.millisecondsSinceEpoch,
      'last_seen': time.millisecondsSinceEpoch,
    });
    await _link(id, by);
    if (isNew) found++;
  }

  /// Whether [news] was already there when [filter] and the source started, and
  /// so is nothing new.
  bool _wasThere(News news, Filter filter) {
    final isFirst = !watching.contains(filter.id);
    final date = news.date;
    if (date == null) return isFirst;
    // NVD only tells what changed: an old CVE never seen before has something
    // new. It touches many of them, so only the worst are worth telling.
    if (!isFirst &&
        source.kind == SourceKind.nvd &&
        (news.severity == Severity.critical || news.exploited)) {
      return false;
    }
    final since = filter.since!.isAfter(source.since!)
        ? filter.since!
        : source.since!;
    // From the second check on, news not seen before that is only a little older
    // came out late.
    return date.isBefore(isFirst ? since : since.subtract(_dateSlack));
  }

  /// Updates the alert in [row] with its [news], now wanted by the filters in
  /// [by].
  Future<void> _update(
    Map<String, Object?> row,
    News news,
    List<Filter> by,
  ) async {
    final id = row['id'] as int;
    final (title, text) = (row['title'] as String, row['text'] as String);
    final severity = row['severity'] as String?;
    await _link(id, by);
    // A change can take away the words of the filter: it still concerns who
    // follows the news as it was.
    if (by.isEmpty &&
        !filters.any(
          (filter) => _wants(
            filter,
            title,
            text,
            severity == null ? null : Severity.values.byName(severity),
          ),
        )) {
      return;
    }
    final hasChanged =
        !_isSame(title, news.title) ||
        // Google News changes everything but the title all the time.
        source.kind != SourceKind.googleNews &&
            (!_isSame(text, news.text) ||
                severity != news.severity?.name ||
                (row['exploited'] == 1) != news.exploited);
    final columns = _columns(news);
    if (!hasChanged) {
      if (columns.entries.any((column) => row[column.key] != column.value)) {
        await txn.update('alerts', columns, where: 'id = ?', whereArgs: [id]);
      }
      return;
    }
    await txn.insert('alert_changes', {
      'alert_id': id,
      'until': time.millisecondsSinceEpoch,
      for (final column in ['title', 'text', 'severity', 'exploited'])
        column: row[column],
    });
    await txn.update(
      'alerts',
      {
        ...columns,
        'state': AlertState.unseen.name,
        'hidden': 0,
        'updated': time.millisecondsSinceEpoch,
        'notice': row['muted'] == 1
            ? null
            // The user knows nothing of it yet.
            : row['notice'] == Notice.found.name
            ? Notice.found.name
            : Notice.changed.name,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    changed++;
  }

  /// Links the alert with this [id] to the filters in [by].
  Future<void> _link(int id, List<Filter> by) async {
    for (final filter in by) {
      await txn.execute(
        'INSERT OR IGNORE INTO alert_filters '
        'SELECT ?, id, name FROM filters WHERE id = ?',
        [id, filter.id],
      );
    }
  }

  /// Notes what is still in the source, drops what has been gone for too long,
  /// and records the end of the check started at [start]. The next one goes on
  /// from [checkpoint].
  Future<void> finish(Checkpoint checkpoint, DateTime start) async {
    // Numbers from the database, too many to be given apart.
    await txn.execute(
      'UPDATE alerts SET last_seen = ${time.millisecondsSinceEpoch} '
      'WHERE id IN (${_present.join(', ')})',
    );
    await txn.delete(
      'alerts',
      where: 'source_key = ? AND last_seen < ?',
      whereArgs: [source.key, time.subtract(_keptFor).millisecondsSinceEpoch],
    );
    for (final filter in filters) {
      await txn.insert('watches', {
        'filter_id': filter.id,
        'source_id': source.id,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await txn.update(
      'sources',
      {
        'last_success': time.millisecondsSinceEpoch,
        'last_check': start.millisecondsSinceEpoch,
        'error': null,
        'checkpoint': checkpoint.time.millisecondsSinceEpoch,
        'etag': checkpoint.etag,
        'last_modified': checkpoint.lastModified,
        'failing': 0,
        'last_failure': null,
        'reported': 0,
      },
      where: 'id = ?',
      whereArgs: [source.id],
    );
  }
}

/// The columns that hold [news].
Map<String, Object?> _columns(News news) => {
  'title': news.title,
  'text': news.text,
  'severity': news.severity?.name,
  'exploited': news.exploited ? 1 : 0,
  'link': news.link?.toString(),
  'date': news.date?.millisecondsSinceEpoch,
  'cves': jsonEncode(news.cves),
  'folded': foldText('${news.title}\n${news.text}\n${news.cves.join(' ')}'),
};

/// Whether the text in an alert, [old], says the same as [now].
///
/// The alerts saved before the deceptive characters were dropped can still have
/// them. If the text was cut, there is now room for more of it: so for those
/// alerts what is added at the end doesn't count.
bool _isSame(String old, String now) {
  final clean = withoutDeceptive(old);
  final (before, after) = (_solid(clean), _solid(now));
  return before == after || clean != old && after.startsWith(before);
}

/// Returns [text] without spaces. They are formatting: "<b>Nexi</b>." becomes
/// "Nexi ." and, once the bold is gone, "Nexi.".
String _solid(String text) => text.replaceAll(RegExp(r'\s'), '');
