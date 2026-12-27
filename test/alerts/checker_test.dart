import 'dart:async';

import 'package:alert_hf/alerts/alert.dart';
import 'package:alert_hf/alerts/alert_store.dart';
import 'package:alert_hf/alerts/checker.dart';
import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/settings/settings_store.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/source.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../fake_reader.dart';

void main() {
  late Database db;
  late AlertStore alerts;
  late FilterStore filters;
  late SourceStore sources;
  late FakeReader reader;
  late Checker checker;
  late bool online;

  /// When the filters and the sources of the tests start.
  final start = DateTime.utc(2026, 6, 10, 12);

  /// The clock of the phone.
  late DateTime now;

  /// Moves the clock ahead, for the phone and for the source.
  void wait(Duration time) => reader.time = now = now.add(time);

  /// Makes the filters and the sources written until now start at [start].
  Future<void> settle() async {
    final since = {'since': start.millisecondsSinceEpoch};
    await db.update('filters', since);
    await db.update('sources', since);
  }

  setUp(() async {
    sqfliteFfiInit();
    db = await openAppDatabase(databaseFactoryFfi, inMemoryDatabasePath);
    alerts = AlertStore(db);
    filters = FilterStore(db);
    sources = SourceStore(db);
    reader = FakeReader();
    online = true;
    now = start;
    wait(const Duration(minutes: 1));
    checker = Checker(
      db,
      reader: reader,
      isOnline: () async => online,
      now: () => now,
    );
    // A single source: each test adds the others it needs.
    await db.update('sources', {'active': 0}, where: "key <> 'cert-agid'");
    await filters.save(Filter(name: 'Nexi', keywords: ['nexi']));
    await settle();
  });
  tearDown(() => db.close());

  /// A piece of news about Nexi, from an hour after [start] unless [date] says
  /// otherwise.
  News news(
    String id, {
    String title = 'Attacco a Nexi',
    String text = 'Testo',
    DateTime? date,
    bool dated = true,
    Severity? severity,
    bool exploited = false,
    Uri? link,
  }) => News(
    id: id,
    title: title,
    text: text,
    link: link,
    date: dated ? date ?? start.add(const Duration(hours: 1)) : null,
    severity: severity,
    exploited: exploited,
  );

  /// Checks a source without news, so that what comes later is not the first.
  Future<void> firstCheck() async {
    await checker.check();
    wait(const Duration(minutes: 5));
  }

  /// The only alert there is, whole.
  Future<Alert> only() async =>
      (await alerts.byId((await alerts.list()).single.id))!;

  /// What the user still has to be told, by news.
  Future<Map<String, Notice>> pending() async => {
    for (final alert in await alerts.pending()) alert.news.title: alert.notice!,
  };

  /// The stored source with this [key].
  Future<Source> byKey(String key) async =>
      (await sources.all()).singleWhere((s) => s.key == key);

  test('keeps only news that a filter looks for', () async {
    await firstCheck();
    reader.news = [
      news('1', title: 'Attacco a Nexi'),
      news('2', title: 'Tutt\'altro'),
      // The words can be in the text too.
      news('3', title: 'Pagamenti', text: 'Colpita NEXI'),
    ];
    final result = await checker.check();
    expect((result.checked, result.found, result.changed), (1, 2, 0));
    final list = await alerts.list();
    expect(list.map((a) => a.news.title).toSet(), {
      'Attacco a Nexi',
      'Pagamenti',
    });
    expect(list.every((a) => a.state == AlertState.unseen), isTrue);
    expect(list.first.sourceName, 'CERT-AGID');
    expect(await pending(), hasLength(2));
  });

  test('a second equal check has nothing new', () async {
    await firstCheck();
    reader.news = [news('1')];
    await checker.check();
    await alerts.setState(await only(), AlertState.seen);

    final result = await checker.check();
    expect((result.found, result.changed), (0, 0));
    expect((await only()).state, AlertState.seen);
    expect((await only()).changes, isEmpty);
    expect(await pending(), isEmpty);
  });

  test('news that goes away and comes back equal is not new', () async {
    await firstCheck();
    reader.news = [news('1')];
    await checker.check();
    await alerts.setState(await only(), AlertState.resolved);
    reader.news = [];
    await checker.check();
    reader.news = [news('1')];
    final result = await checker.check();
    expect((result.found, result.changed), (0, 0));
    expect((await only()).state, AlertState.resolved);
  });

  test('news found by more filters is one alert with all the names', () async {
    await filters.save(Filter(name: 'Attacchi', keywords: ['attacco']));
    await settle();
    await firstCheck();
    reader.news = [news('1')];
    await checker.check();
    expect((await only()).filters, ['Attacchi', 'Nexi']);
  });

  test('the same id in two sources is two alerts', () async {
    await db.update('sources', {'active': 1}, where: "key = 'ubuntu'");
    await firstCheck();
    reader.news = [news('1')];
    await checker.check();
    expect(await alerts.list(), hasLength(2));
  });

  test('an id repeated in an answer never counts as a change', () async {
    await firstCheck();
    reader.news = [news('1'), news('1', text: 'Altro')];
    for (var i = 0; i < 2; i++) {
      await checker.check();
      expect((await only()).changes, isEmpty);
      expect((await only()).news.text, 'Testo');
    }
  });

  group('a change', () {
    setUp(() async {
      await firstCheck();
      reader.news = [news('1', severity: Severity.low)];
      await checker.check();
      await alerts.markNotified([await only()]);
      await alerts.setState(await only(), AlertState.resolved);
      wait(const Duration(minutes: 5));
    });

    for (final (what, changed) in [
      ('title', news('1', title: 'Nexi', severity: Severity.low)),
      ('text', news('1', text: 'Nuovo', severity: Severity.low)),
      ('severity', news('1', severity: Severity.high)),
      ('exploit', news('1', severity: Severity.low, exploited: true)),
    ]) {
      test('of the $what makes the alert new and is kept', () async {
        reader.news = [changed];
        final result = await checker.check();
        expect((result.found, result.changed), (0, 1));
        final alert = await only();
        expect(alert.state, AlertState.unseen);
        expect(alert.news.title, changed.title);
        expect(alert.news.text, changed.text);
        expect(alert.news.severity, changed.severity);
        expect(alert.news.exploited, changed.exploited);
        final before = alert.changes.single;
        expect(
          (before.title, before.text, before.severity, before.exploited),
          ('Attacco a Nexi', 'Testo', Severity.low, false),
        );
        expect(before.until, now);
        expect((await alerts.pending()).single.notice, Notice.changed);
      });
    }

    test('of date, link or spaces does not count', () async {
      reader.news = [
        news(
          '1',
          title: ' Attacco a  Nexi',
          date: start.add(const Duration(hours: 3)),
          link: Uri.parse('https://example.org/nuovo'),
          severity: Severity.low,
        ),
      ];
      final result = await checker.check();
      expect(result.changed, 0);
      final alert = await only();
      expect(alert.state, AlertState.resolved);
      expect(alert.changes, isEmpty);
      // The new link is kept anyway: the old one may be dead.
      expect('${alert.news.link}', 'https://example.org/nuovo');
    });

    test('of characters now dropped does not count', () async {
      // As it was saved before they were dropped.
      await db.update('alerts', {
        'title': 'Attacco\uFEFF a \u202E\u2063Nexi',
        'text': 'Te\u200Bsto',
      });
      reader.news = [news('1', severity: Severity.low)];
      expect((await checker.check()).changed, 0);
      final alert = await only();
      expect(alert.state, AlertState.resolved);
      expect(alert.changes, isEmpty);
      expect((alert.news.title, alert.news.text), ('Attacco a Nexi', 'Testo'));
    });

    test(
      'of what fits now that those characters are gone does not count',
      () async {
        // Long texts are cut: without a character there is room for another.
        await db.update('alerts', {'text': 'Te\u200Bst'});
        reader.news = [news('1', severity: Severity.low)];
        expect((await checker.check()).changed, 0);
        expect((await only()).news.text, 'Testo');
        // From now on it does.
        reader.news = [news('1', text: 'Testo nuovo', severity: Severity.low)];
        expect((await checker.check()).changed, 1);
      },
    );

    test('is kept without the characters now dropped', () async {
      await db.update('alerts', {
        'title': 'Attacco a \u202ENexi',
        'text': 'Te\u200Bsto',
      });
      reader.news = [news('1', severity: Severity.high)];
      expect((await checker.check()).changed, 1);
      final before = (await only()).changes.single;
      expect(
        (before.title, before.text, before.severity),
        ('Attacco a Nexi', 'Testo', Severity.low),
      );
    });

    test('is kept even if the words are gone from the news', () async {
      reader.news = [news('1', title: 'Smentito', severity: Severity.low)];
      expect((await checker.check()).changed, 1);
      expect((await only()).news.title, 'Smentito');
    });

    test('does not count if no active filter follows the news', () async {
      final filter = (await filters.all()).single;
      await filters.setActive(filter.id!, false);
      await filters.save(Filter(name: 'Altro', keywords: ['altro']));
      reader.news = [news('1', text: 'Nuovo', severity: Severity.low)];
      expect((await checker.check()).changed, 0);
      expect((await only()).state, AlertState.resolved);
    });

    test('of a muted alert is kept but not to be told', () async {
      final id = (await only()).id;
      await alerts.setMuted(id, true);
      reader.news = [news('1', text: 'Due', severity: Severity.low)];
      await checker.check();
      expect((await only()).state, AlertState.unseen);
      expect((await only()).changes, hasLength(1));
      expect(await alerts.pending(), isEmpty);

      await alerts.setMuted(id, false);
      // What happened in the meantime is not told later.
      expect(await alerts.pending(), isEmpty);
      reader.news = [news('1', text: 'Tre', severity: Severity.low)];
      await checker.check();
      expect((await alerts.pending()).single.notice, Notice.changed);
      expect((await only()).changes.map((c) => c.text), ['Due', 'Testo']);
    });
  });

  test('news not told yet that changes is still new', () async {
    await firstCheck();
    reader.news = [news('1')];
    await checker.check();
    reader.news = [news('1', text: 'Nuovo')];
    await checker.check();
    expect((await alerts.pending()).single.notice, Notice.found);
  });

  test('of Google News only the title counts', () async {
    await db.update('sources', {'active': 1}, where: "key = 'google-news'");
    await db.update('sources', {'active': 0}, where: "key = 'cert-agid'");
    await firstCheck();
    reader.news = [news('1')];
    await checker.check();
    reader.news = [news('1', text: 'Altro testo')];
    expect((await checker.check()).changed, 0);
    reader.news = [news('1', title: 'Nexi, altro titolo')];
    expect((await checker.check()).changed, 1);
  });

  group('for a new filter', () {
    test('what was there is already seen, and hidden if old', () async {
      reader.news = [
        news('a', title: 'Nexi ieri', date: DateTime.utc(2026, 6, 9)),
        news('b', title: 'Nexi vecchia', date: DateTime.utc(2026, 6, 1)),
        news('c', title: 'Nexi dopo'),
        news('d', title: 'Nexi senza data', dated: false),
      ];
      final result = await checker.check();
      expect(result.found, 1);
      final states = {
        for (final a in await alerts.list()) a.news.title: a.state,
      };
      expect(states, {
        'Nexi ieri': AlertState.seen,
        'Nexi dopo': AlertState.unseen,
        'Nexi senza data': AlertState.seen,
      });
      // All of them together, whatever their number.
      expect((await pending()).values.toSet(), {Notice.first});
      expect(await pending(), hasLength(3));

      // The hidden one shows up when it changes.
      wait(const Duration(minutes: 5));
      reader.news = [
        news('b', title: 'Nexi cambiata', date: DateTime.utc(2026, 6, 1)),
      ];
      expect((await checker.check()).changed, 1);
      expect((await alerts.list()).first.news.title, 'Nexi cambiata');
    });

    test('news without a date is new from the second check', () async {
      await firstCheck();
      reader.news = [news('1', dated: false)];
      expect((await checker.check()).found, 1);
    });

    test('news that comes out late the same day is new', () async {
      await firstCheck();
      // Some sources have only the day: this is before the filter.
      reader.news = [
        news('1', title: 'Nexi oggi', date: DateTime.utc(2026, 6, 10)),
        news('2', title: 'Nexi prima', date: DateTime.utc(2026, 6, 8)),
      ];
      await checker.check();
      expect(await pending(), {'Nexi oggi': Notice.found});
    });

    test('the source is read whole, even if it did not change', () async {
      await checker.check();
      expect(reader.asked!.from, isNull);
      await checker.check();
      expect(reader.asked!.from!.etag, 'v1');
      await filters.save(Filter(name: 'Altro', keywords: ['altro']));
      await checker.check();
      expect(reader.asked!.from!.etag, isNull);
      // At least a week, for the sources that are read by date.
      expect(now.difference(reader.asked!.from!.time).inDays, 7);
      await checker.check();
      expect(reader.asked!.from!.etag, 'v1');
    });

    test('a failed check is not the first', () async {
      reader.error = const SourceException(SourceProblem.tooSlow);
      await checker.check();
      reader.error = null;
      reader.news = [news('1', dated: false)];
      expect((await checker.check()).found, 0);
      expect((await only()).state, AlertState.seen);
    });

    test('the others go on finding news', () async {
      await firstCheck();
      await filters.save(Filter(name: 'Attacchi', keywords: ['attacco']));
      reader.news = [news('1', dated: false)];
      await checker.check();
      expect(await pending(), {'Attacco a Nexi': Notice.found});
    });

    test('one saved during the check waits for the next', () async {
      await firstCheck();
      final hold = Completer<void>();
      reader
        ..hold = hold.future
        ..asked = null;
      final check = checker.check();
      while (reader.asked == null) {
        await Future<void>.delayed(Duration.zero);
      }
      final filter = (await filters.all()).single;
      await filters.save(
        Filter(id: filter.id, name: 'Nexi', keywords: ['unieuro']),
      );
      hold.complete();
      await check;
      expect(await db.query('watches'), isEmpty);
    });
  });

  group('an old CVE that NVD has just changed', () {
    /// Checks NVD with [cve], for the first time or not.
    Future<Alert?> check(News cve, {bool isFirst = false}) async {
      await db.update('sources', {'active': 1}, where: "key = 'nvd'");
      if (!isFirst) await firstCheck();
      reader.onlyChanges = true;
      reader.newsOf['nvd'] = [cve];
      await checker.check();
      final [row] = await db.query('alerts', columns: ['id']);
      return alerts.byId(row['id']! as int);
    }

    final old = start.subtract(const Duration(days: 60));

    test('is new if it is critical', () async {
      final alert = await check(
        news('1', date: old, severity: Severity.critical),
      );
      expect((alert!.state, alert.notice), (AlertState.unseen, Notice.found));
      expect(await alerts.list(), hasLength(1));
    });

    test('is new if it is exploited, whatever its severity', () async {
      final alert = await check(news('1', date: old, exploited: true));
      expect((alert!.state, alert.notice), (AlertState.unseen, Notice.found));
    });

    test('stays hidden otherwise', () async {
      await check(news('1', date: old, severity: Severity.high));
      expect(await alerts.list(), isEmpty);
      expect(await pending(), isEmpty);
    });

    test('stays hidden at the first check', () async {
      await check(
        news('1', date: old, severity: Severity.critical),
        isFirst: true,
      );
      expect(await alerts.list(), isEmpty);
      expect(await pending(), isEmpty);
    });
  });

  test('a filter that changes only its name finds what is new', () async {
    await firstCheck();
    final filter = (await filters.all()).single;
    await filters.save(
      Filter(id: filter.id, name: 'Pagamenti', keywords: ['nexi']),
    );
    reader.news = [news('1', dated: false)];
    expect((await checker.check()).found, 1);
    expect((await only()).filters, ['Pagamenti']);
  });

  test('a source switched on again starts over', () async {
    await firstCheck();
    final id = (await byKey('cert-agid')).id!;
    await sources.setSchedule(id, active: false);
    await sources.setSchedule(id, active: true);
    reader.news = [news('1', dated: false)];
    await checker.check();
    expect((await only()).state, AlertState.seen);
    expect(reader.asked!.from, isNull);
  });

  test('deleting a filter leaves its alerts, with its name', () async {
    await firstCheck();
    reader.news = [news('1')];
    await checker.check();
    await filters.delete((await filters.all()).single.id!);
    expect((await only()).filters, ['Nexi']);
  });

  group('alerts gone from the source', () {
    setUp(() async {
      await firstCheck();
      reader.news = [news('1')];
      await checker.check();
    });

    test('are deleted after 365 days', () async {
      reader.news = [];
      wait(const Duration(days: 364));
      await checker.check();
      expect(await alerts.list(), hasLength(1));
      wait(const Duration(days: 2));
      await checker.check();
      expect(await alerts.list(), isEmpty);
    });

    test('stay as long as the source has them', () async {
      wait(const Duration(days: 400));
      await checker.check();
      expect(await alerts.list(), hasLength(1));
    });

    test('stay if the source only says that nothing changed', () async {
      reader.news = [];
      reader.onlyChanges = true;
      for (var i = 0; i < 3; i++) {
        wait(const Duration(days: 200));
        await checker.check();
      }
      expect(await alerts.list(), hasLength(1));
    });

    test('stay if a source that only tells the changes starts over', () async {
      reader.news = [];
      reader.onlyChanges = true;
      final id = (await byKey('cert-agid')).id!;
      await sources.setSchedule(id, active: false);
      await sources.setSchedule(id, active: true);
      for (var i = 0; i < 2; i++) {
        wait(const Duration(days: 200));
        await checker.check();
      }
      expect(await alerts.list(), hasLength(1));
    });

    test('are deleted even if the source is no longer used', () async {
      await db.update('sources', {'active': 0});
      await db.update('sources', {'active': 1}, where: "key = 'ubuntu'");
      reader.news = [];
      wait(const Duration(days: 366));
      await checker.check();
      expect(await alerts.list(), isEmpty);
    });
  });

  group('errors', () {
    test('of a source do not stop the others', () async {
      await db.update('sources', {'active': 1}, where: "key = 'ubuntu'");
      await firstCheck();
      reader.newsOf['ubuntu'] = [news('1')];
      for (final error in [
        const SourceException(SourceProblem.httpError, '503'),
        // Even one that nobody foresaw.
        const FormatException(),
      ]) {
        reader.errorOf['cert-agid'] = error;
        final result = await checker.check();
        expect((result.checked, result.failed), (2, 1));
        expect(await alerts.list(), hasLength(1));
        expect((await byKey('cert-agid')).error, isNotNull);
        expect((await byKey('ubuntu')).error, isNull);
      }
    });

    test('do not lose the news of the meantime', () async {
      await firstCheck();
      final checkpoint = (await byKey('cert-agid')).checkpoint!.time;
      reader.error = const SourceException(SourceProblem.httpError, '503');
      await checker.check();
      wait(const Duration(hours: 1));
      reader.error = null;
      await checker.check();
      expect(reader.asked!.from!.time, checkpoint);
      expect((await byKey('cert-agid')).error, isNull);
    });

    test('leave nothing of a source half saved', () async {
      await firstCheck();
      await db.execute(
        'CREATE TRIGGER broken BEFORE INSERT ON alerts '
        "WHEN NEW.news_id = '2' BEGIN SELECT RAISE(ABORT, 'x'); END",
      );
      reader.news = [news('1'), news('2')];
      expect((await checker.check()).failed, 1);
      expect(await alerts.list(), isEmpty);
      await db.execute('DROP TRIGGER broken');
      expect((await checker.check()).found, 2);
    });

    test('of the old address do not count for the new one', () async {
      final hold = Completer<void>();
      reader.hold = hold.future;
      reader.error = const SourceException(SourceProblem.httpError, '404');
      final running = checker.check();
      await pumpEventQueue();
      // As when the user changes the address.
      await db.update('sources', {
        'since': start.millisecondsSinceEpoch + 1,
      }, where: "key = 'cert-agid'");
      hold.complete();
      await running;
      final source = await byKey('cert-agid');
      expect((source.error, source.lastCheck), (null, null));
    });

    test('without network are not errors', () async {
      online = false;
      final result = await checker.check();
      expect(result.offline, isTrue);
      expect(reader.asked, isNull);
      expect((await byKey('cert-agid')).lastCheck, isNull);
      expect(await SettingsStore(db).isOffline(), isTrue);

      online = true;
      await checker.check();
      expect(await SettingsStore(db).isOffline(), isFalse);
      expect(await SettingsStore(db).lastCheck(), now);
    });

    test('of a network that goes away meanwhile are not errors', () async {
      final answers = [true, false];
      checker = Checker(
        db,
        reader: reader,
        isOnline: () async => answers.removeAt(0),
        now: () => now,
      );
      reader.error = const SourceException(SourceProblem.unreachable);
      expect((await checker.check()).offline, isTrue);
      expect((await byKey('cert-agid')).error, isNull);
    });
  });

  group('a source that fails for 24 hours', () {
    /// Fails [times] times, an [every] apart.
    Future<void> fail(int times, Duration every) async {
      reader.error = const SourceException(SourceProblem.httpError, '503');
      for (var i = 0; i < times; i++) {
        await checker.check();
        wait(every);
      }
    }

    test('is to be told once', () async {
      await fail(288, const Duration(minutes: 5));
      expect(await sources.toReport(), isEmpty);
      await fail(1, const Duration(minutes: 5));
      final source = (await sources.toReport()).single;
      expect(source.key, 'cert-agid');
      await sources.markReported(source.id!);
      await fail(10, const Duration(minutes: 5));
      expect(await sources.toReport(), isEmpty);

      // Once it works, it starts over.
      reader.error = null;
      await checker.check();
      await fail(289, const Duration(minutes: 5));
      expect(await sources.toReport(), hasLength(1));
    });

    test('does not count the time without checks', () async {
      await fail(1, const Duration(days: 3));
      await fail(1, const Duration(minutes: 5));
      expect(await sources.toReport(), isEmpty);
    });
  });

  group('the schedule', () {
    test('checks only the sources whose time has come', () async {
      await db.update('sources', {
        'active': 1,
        'interval': 900,
      }, where: "key = 'ubuntu'");
      expect((await checker.check(dueOnly: true)).checked, 2);
      expect((await checker.check(dueOnly: true)).checked, 0);
      wait(const Duration(seconds: 299));
      expect((await checker.check(dueOnly: true)).checked, 0);
      wait(const Duration(seconds: 1));
      expect((await checker.check(dueOnly: true)).checked, 1);
      wait(const Duration(seconds: 600));
      expect((await checker.check(dueOnly: true)).checked, 2);
    });

    test('follows the general interval, for sources without one', () async {
      await SettingsStore(db).setInterval(60);
      await checker.check(dueOnly: true);
      wait(const Duration(seconds: 60));
      expect((await checker.check(dueOnly: true)).checked, 1);
    });

    test('a failed source waits for its turn too', () async {
      reader.error = const SourceException(SourceProblem.httpError, '503');
      await checker.check(dueOnly: true);
      expect((await checker.check(dueOnly: true)).checked, 0);
    });

    test('survives a clock moved back', () async {
      await checker.check(dueOnly: true);
      wait(const Duration(days: -30));
      expect((await checker.check(dueOnly: true)).checked, 1);
    });
  });

  test('sources that no active filter uses are not read', () async {
    await filters.setActive((await filters.all()).single.id!, false);
    expect((await checker.check()).checked, 0);
    expect(reader.asked, isNull);
  });

  test('a stopped check leaves the database alone', () async {
    reader.news = [news('1')];
    final hold = Completer<void>();
    reader.hold = hold.future;
    final running = checker.check();
    await pumpEventQueue();
    await checker.stop();
    // As when the service is gone: writing now would throw.
    await db.close();
    hold.complete();
    expect((await running).found, 0);
  });

  test('two checks never overlap', () async {
    await firstCheck();
    reader.news = [news('1')];
    final hold = Completer<void>();
    reader.hold = hold.future;
    final first = checker.check();
    final second = checker.check();
    expect(checker.isBusy, isTrue);
    hold.complete();
    expect((await first).found, 1);
    expect((await second).found, 0);
    expect(checker.isBusy, isFalse);
  });
}
