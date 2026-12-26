import 'package:alert_hf/alerts/alert_store.dart';
import 'package:alert_hf/background/notifier.dart';
import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/l10n/app_localizations.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../fake_tray.dart';
import '../sample_alerts.dart';

void main() {
  late Database db;
  late AlertStore alerts;
  late FakeTray tray;
  late Notifier notifier;
  final texts = lookupAppLocalizations(const Locale('en'));

  setUp(() async {
    sqfliteFfiInit();
    db = await openAppDatabase(databaseFactoryFfi, inMemoryDatabasePath);
    alerts = AlertStore(db);
    tray = FakeTray();
    notifier = Notifier(db, tray);
  });
  tearDown(() => db.close());

  /// Adds [count] new alerts, with titles from "a0" on.
  Future<void> add(int count) => addAlerts(db, [
    for (var i = 0; i < count; i++) News(id: '$i', title: 'a$i', text: 'x'),
  ]);

  test('sends one notification for each alert', () async {
    await add(2);
    final [first, second] = await alerts.pending();
    await notifier.send(texts);
    expect(tray.sent, hasLength(2));
    // From the oldest, so that the latest ends up on top.
    expect(tray.sent.last.alert, first.id);
    expect(tray.sent.first.alert, second.id);
    expect(tray.sent.last.title, 'New: Tutto');
    expect(tray.sent.last.body, contains(first.news.title));

    await notifier.send(texts);
    expect(tray.sent, hasLength(2));
  });

  test('says when an alert has changed', () async {
    await add(1);
    await db.update('alerts', {'notice': 'changed'});
    await notifier.send(texts);
    expect(tray.sent.single.title, 'Updated: Tutto');
  });

  test('sends a summary over 20', () async {
    await add(20);
    await notifier.send(texts);
    expect(tray.sent, hasLength(20));

    tray.sent.clear();
    await db.update('alerts', {'notice': 'found'});
    await addAlerts(db, [const News(id: 'z', title: 'z')], filter: 'Altro');
    await notifier.send(texts);
    expect(tray.sent.single.title, texts.summaryTitle(21));
    expect(tray.sent.single.body, 'Altro, Tutto');
    expect(tray.sent.single.alert, isNull);
    expect(await alerts.pending(), isEmpty);
  });

  test('sends a summary if Android has no room for them all', () async {
    await add(5);
    tray.active = 42;
    await notifier.send(texts);
    expect(tray.sent.single.title, texts.summaryTitle(5));
  });

  test('does nothing if there is nothing to tell and no room', () async {
    tray.active = 46;
    await notifier.send(texts);
    expect(tray.sent, isEmpty);
  });

  test('without room keeps to one summary of each kind', () async {
    tray.active = 45;
    // More summaries would go over the limit of Android, and be lost.
    for (var i = 0; i < 2; i++) {
      await addAlerts(db, [
        for (final name in ['a', 'b', 'c']) News(id: '$name$i', title: name),
      ]);
      await db.update('alerts', {'notice': 'first'}, where: "news_id = 'a$i'");
      await notifier.send(texts);
      expect(await alerts.pending(), isEmpty);
    }
    expect(tray.sent.map((m) => m.title), [
      texts.summaryTitle(2),
      texts.firstCheckTitle(1),
      texts.summaryTitle(2),
      texts.firstCheckTitle(1),
    ]);
    expect({for (final m in tray.sent) (m.tag, m.id)}, hasLength(2));
  });

  test('counts the room taken by what it has just sent', () async {
    await add(5);
    await db.update('alerts', {'notice': 'first'}, where: "news_id = '0'");
    tray.active = 41;
    await notifier.send(texts);
    expect(tray.sent, hasLength(5));
    expect(tray.sent.last.id, 0);
  });

  test('a failing source waits for some room', () async {
    await db.update('sources', {
      'failing': const Duration(hours: 24).inMilliseconds,
      'error': 'tooSlow ',
    }, where: 'id < 3');
    tray.active = 44;
    await notifier.send(texts);
    expect(tray.sent, hasLength(1));
    tray.active = 0;
    await notifier.send(texts);
    expect(tray.sent, hasLength(2));
  });

  test('a change saved during the sending is told later', () async {
    await add(1);
    tray.meanwhile = () =>
        addAlerts(db, [const News(id: '0', title: 'a0', text: 'y')]);
    await notifier.send(texts);
    expect(await alerts.pending(), hasLength(1));
    tray.meanwhile = null;
    await notifier.send(texts);
    expect(tray.sent.last.body, 'a0\ny');
    expect(await alerts.pending(), isEmpty);
  });

  test('two sendings at once do not tell the same twice', () async {
    await add(3);
    await Future.wait([notifier.send(texts), notifier.send(texts)]);
    expect(tray.sent, hasLength(3));
  });

  test('sends one summary for the first check of a filter', () async {
    await add(3);
    await db.update('alerts', {'notice': 'first'}, where: "news_id <> '0'");
    await notifier.send(texts);
    expect(tray.sent.map((m) => m.title), [
      'New: Tutto',
      texts.firstCheckTitle(2),
    ]);
  });

  test('sends again what an interruption left out', () async {
    await add(3);
    tray.diesAfter = 1;
    await expectLater(notifier.send(texts), throwsStateError);
    expect(await alerts.pending(), hasLength(2));

    tray.diesAfter = null;
    await notifier.send(texts);
    expect(tray.sent.map((m) => m.alert).toSet(), hasLength(3));
    expect(tray.sent, hasLength(3));
  });

  test('waits for the permission', () async {
    await add(1);
    tray.allowed = false;
    await notifier.send(texts);
    expect(await alerts.pending(), hasLength(1));
    tray.allowed = true;
    await notifier.send(texts);
    expect(tray.sent, hasLength(1));
  });

  test('tells once of a source that has been failing for a day', () async {
    final sources = SourceStore(db);
    final id = (await sources.all()).first.id!;
    await sources.recordError(
      id,
      const SourceException(SourceProblem.httpError, '503'),
    );
    await db.update('sources', {
      'failing': const Duration(hours: 24).inMilliseconds,
    }, where: 'id = $id');
    await notifier.send(texts);
    await notifier.send(texts);
    expect(tray.sent.single.title, texts.sourceFailing('CSIRT Italia'));
    expect(tray.sent.single.body, texts.sourceHttpError('503'));
  });

  test('two notifications never take the place of one another', () async {
    await add(3);
    await db.update('alerts', {'notice': 'first'}, where: "news_id = '0'");
    await db.update('sources', {
      'failing': const Duration(hours: 24).inMilliseconds,
      'error': 'tooSlow ',
    }, where: 'id < 4');
    await notifier.send(texts);
    expect({for (final m in tray.sent) (m.tag, m.id)}, hasLength(6));
  });
}
