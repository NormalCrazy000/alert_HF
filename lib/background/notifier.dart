import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../alerts/alert.dart';
import '../alerts/alert_store.dart';
import '../l10n/app_localizations.dart';
import '../l10n/texts.dart';
import '../sources/source_store.dart';
import 'tray.dart';

/// How many alerts are notified one by one after a check.
const _maxSingle = 20;

/// How many notifications of the app can be on the screen. Android drops those
/// after the 50th without a word: a few less, as there are others too.
const _maxActive = 45;

/// Tells the user what the checks found and was not told yet.
class Notifier {
  /// Creates a notifier for the alerts in this database.
  Notifier(Database db, this._tray)
    : _alerts = AlertStore(db),
      _sources = SourceStore(db);

  final AlertStore _alerts;
  final SourceStore _sources;
  final Tray _tray;

  /// Ends with the last sending asked so far.
  Future<void> _last = Future.value();

  /// Sends the notifications, with these [texts]. If it is already sending,
  /// waits for it to end: together, they would tell the same alerts twice.
  ///
  /// Each alert is noted as told only once its notification is sent: after an
  /// interruption, the next time sends the rest. Without the permission nothing
  /// is sent nor noted.
  Future<void> send(AppLocalizations texts) {
    final sending = _last.then((_) => _send(texts));
    _last = sending.then((_) {}, onError: (_) {});
    return sending;
  }

  /// Does the work of [send].
  Future<void> _send(AppLocalizations texts) async {
    if (!await _tray.isAllowed()) return;
    final pending = await _alerts.pending();
    final first = [...pending.where((a) => a.notice == Notice.first)];
    final others = [...pending.where((a) => a.notice != Notice.first)];

    // Counted here: Android takes a moment to put them on the screen.
    var room = _maxActive - await _tray.activeCount();
    if (others.isNotEmpty && others.length > min(_maxSingle, room)) {
      final title = texts.summaryTitle(others.length);
      await _summarize(others, title, tag: 'summary', hasRoom: room > 0);
      room--;
    } else {
      // From the oldest: Android shows the last one on top.
      for (final alert in others.reversed) {
        await _tray.show(_messageFor(alert, texts));
        await _alerts.markNotified([alert]);
        room--;
      }
    }
    if (first.isNotEmpty) {
      final title = texts.firstCheckTitle(first.length);
      await _summarize(first, title, tag: 'first', hasRoom: room > 0);
      room--;
    }

    for (final source in await _sources.toReport()) {
      // The next time: it will still be failing, or there is nothing to tell.
      if (room <= 0) return;
      await _tray.show(
        Message(
          tag: 'source',
          id: source.id!,
          title: texts.sourceFailing(source.name),
          body: texts.sourceError(source.error!),
        ),
      );
      await _sources.markReported(source.id!);
      room--;
    }
  }

  /// Sends one notification for all the [alerts], with this [title] and the
  /// names of their filters. The [tag] is that of its kind of summary: unless
  /// Android [hasRoom], it replaces the last one sent without room.
  Future<void> _summarize(
    List<Alert> alerts,
    String title, {
    required String tag,
    required bool hasRoom,
  }) async {
    final filters = {for (final alert in alerts) ...alert.filters}.toList()
      ..sort();
    await _tray.show(
      Message(
        tag: tag,
        // The same if it is sent again, another for the next summary.
        // No alert has the id 0.
        id: hasRoom ? alerts.map((alert) => alert.id).reduce(max) : 0,
        title: title,
        body: filters.join(', '),
      ),
    );
    await _alerts.markNotified(alerts);
  }
}

/// The notification for [alert] alone.
Message _messageFor(Alert alert, AppLocalizations texts) {
  final filters = alert.filters.join(', ');
  return Message(
    tag: 'alert',
    id: alert.id,
    title: alert.notice == Notice.found
        ? texts.newAlert(filters)
        : texts.updatedAlert(filters),
    // The title of some news is only a code.
    body: '${alert.news.title}\n${alert.news.text}'.trim(),
    alert: alert.id,
  );
}
