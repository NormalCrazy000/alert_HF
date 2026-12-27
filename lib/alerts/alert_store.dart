import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../filters/filter.dart';
import '../filters/text_match.dart';
import '../sources/news.dart';
import '../sources/plain_text.dart';
import '../sources/sites.dart';
import 'alert.dart';

/// How much of the text the list shows, in characters.
const _previewLength = 200;

/// Reads the alerts in the database, and writes what the user does with them.
/// Only the `Checker` adds them.
///
/// The titles and texts saved by older versions can still have deceptive
/// characters: they are dropped here, whatever reads them.
class AlertStore {
  /// Creates a store on an open database.
  AlertStore(this._db);

  final Database _db;

  /// Returns the alerts from the latest, without the hidden ones. They have all
  /// the words of [search], whatever their case and accents, and are those in
  /// this [state], of the filter with this name and of the source with this key.
  Future<List<Alert>> list({
    String search = '',
    AlertState? state,
    String? filter,
    String? source,
  }) {
    final words = foldText(search).split(RegExp(r'\s+'))
      ..removeWhere((word) => word.isEmpty);
    return _query(
      [
        'hidden = 0',
        if (state != null) 'state = ?',
        if (filter != null)
          'EXISTS (SELECT 1 FROM alert_filters '
              'WHERE alert_id = alerts.id AND name = ?)',
        if (source != null) 'source_key = ?',
        for (final _ in words) 'instr(folded, ?) > 0',
      ].join(' AND '),
      [?state?.name, ?filter, ?source, ...words],
    );
  }

  /// Returns the alert with this [id], whole, or null if it is gone.
  Future<Alert?> byId(int id) async {
    final changes = await _db.query(
      'alert_changes',
      where: 'alert_id = ?',
      whereArgs: [id],
      orderBy: 'id DESC',
    );
    final alerts = await _query(
      'alerts.id = ?',
      [id],
      text: 'text',
      changes: [
        for (final row in changes)
          AlertVersion(
            until: _time(row['until'])!,
            title: withoutDeceptive(row['title'] as String),
            text: withoutDeceptive(row['text'] as String),
            severity: _severity(row['severity']),
            exploited: row['exploited'] == 1,
          ),
      ],
    );
    return alerts.firstOrNull;
  }

  /// Returns the alerts that the user still has to be told about.
  Future<List<Alert>> pending() => _query('notice IS NOT NULL', []);

  /// Notes that the user was told about these [alerts]. One that has changed
  /// since it was read stays to be told.
  Future<void> markNotified(Iterable<Alert> alerts) async {
    if (alerts.isEmpty) return;
    // Numbers from the database: they can be written in the query, which has a
    // limit on the values given apart.
    final told = [
      for (final alert in alerts)
        '(${alert.id}, ${alert.updated.millisecondsSinceEpoch})',
    ];
    await _db.execute(
      'UPDATE alerts SET notice = NULL '
      'WHERE (id, updated) IN (VALUES ${told.join(', ')})',
    );
  }

  /// Changes the [state] of [alert]. The user has it in front: there is nothing
  /// left to tell. If it has changed since it was read, does nothing: the user
  /// doesn't know yet.
  Future<void> setState(Alert alert, AlertState state) => _db.update(
    'alerts',
    {'state': state.name, 'notice': null},
    where: 'id = ? AND updated = ?',
    whereArgs: [alert.id, alert.updated.millisecondsSinceEpoch],
  );

  /// Mutes the alert with this [id], or lets it notify its changes again.
  Future<void> setMuted(int id, bool muted) => _db.update(
    'alerts',
    {'muted': muted ? 1 : 0, if (muted) 'notice': null},
    where: 'id = ?',
    whereArgs: [id],
  );

  /// Returns the names of the filters of all the alerts, in order.
  Future<List<String>> filterNames() async {
    final rows = await _db.rawQuery(
      'SELECT DISTINCT name FROM alert_filters '
      'JOIN alerts ON alerts.id = alert_id WHERE hidden = 0 '
      'ORDER BY name COLLATE NOCASE',
    );
    return [for (final row in rows) row['name'] as String];
  }

  /// Returns the sources of all the alerts, from their key to their name.
  Future<Map<String, String>> sourceNames() async {
    final rows = await _db.rawQuery(
      'SELECT DISTINCT source_key, coalesce(sources.name, source_key) AS name '
      'FROM alerts LEFT JOIN sources ON sources.key = source_key '
      'WHERE hidden = 0 ORDER BY name COLLATE NOCASE',
    );
    return {
      for (final row in rows)
        row['source_key'] as String: row['name'] as String,
    };
  }

  /// Returns the alerts that fit [where], from the latest. Their text is the
  /// column in [text], usually only its beginning.
  Future<List<Alert>> _query(
    String where,
    List<Object?> arguments, {
    String text = 'substr(text, 1, $_previewLength)',
    List<AlertVersion> changes = const [],
  }) async {
    final rows = await _db.rawQuery(
      'SELECT alerts.id, news_id, title, $text AS text, severity, exploited, '
      'link, date, cves, state, muted, notice, updated, '
      'coalesce(sources.name, source_key) AS source_name, '
      'source_key, sources.url, allow_links '
      'FROM alerts LEFT JOIN sources ON sources.key = source_key '
      'WHERE $where ORDER BY updated DESC, date DESC, alerts.id DESC',
      arguments,
    );
    final links = await _db.rawQuery(
      'SELECT DISTINCT alert_id, name FROM alert_filters '
      'JOIN alerts ON alerts.id = alert_id WHERE $where '
      'ORDER BY name COLLATE NOCASE',
      arguments,
    );
    final filters = <int, List<String>>{};
    for (final link in links) {
      (filters[link['alert_id'] as int] ??= []).add(link['name'] as String);
    }
    return [
      for (final row in rows)
        Alert(
          id: row['id'] as int,
          sourceName: row['source_name'] as String,
          allowsLinks: switch (row['allow_links']) {
            final int allowed => allowed == 1,
            _ => null,
          },
          sites: switch (row['url']) {
            final String url => sitesOf(
              row['source_key'] as String,
              Uri.parse(url),
            ),
            _ => const [],
          },
          filters: filters[row['id']] ?? const [],
          news: News(
            id: row['news_id'] as String,
            title: withoutDeceptive(row['title'] as String),
            text: withoutDeceptive(row['text'] as String),
            link: switch (row['link']) {
              final String link => Uri.tryParse(link),
              _ => null,
            },
            date: _time(row['date']),
            severity: _severity(row['severity']),
            exploited: row['exploited'] == 1,
            cves: (jsonDecode(row['cves'] as String) as List).cast(),
          ),
          state: AlertState.values.byName(row['state'] as String),
          muted: row['muted'] == 1,
          updated: _time(row['updated'])!,
          notice: switch (row['notice']) {
            final String name => Notice.values.byName(name),
            _ => null,
          },
          changes: changes,
        ),
    ];
  }
}

/// Returns the time in a [column], or null if it is empty.
DateTime? _time(Object? column) => column == null
    ? null
    : DateTime.fromMillisecondsSinceEpoch(column as int, isUtc: true);

/// Returns the severity in a [column], or null if it is empty.
Severity? _severity(Object? column) =>
    column == null ? null : Severity.values.byName(column as String);
