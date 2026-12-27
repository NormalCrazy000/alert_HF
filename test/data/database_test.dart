import 'dart:async';
import 'dart:io';

import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/settings/settings_store.dart';
import 'package:alert_hf/sources/source.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late String path;

  setUp(() async {
    sqfliteFfiInit();
    dir = await Directory.systemTemp.createTemp('alert_hf');
    path = '${dir.path}/test.db';
  });
  tearDown(() => dir.delete(recursive: true));

  group('a transaction left open by a part of the app that is gone', () {
    const patience = Duration(milliseconds: 20);

    test('is undone until the database answers', () async {
      final answer = Completer<int>();
      var undone = 0;
      final result = untilAnswered(
        answer.future,
        patience: patience,
        // Someone else who is gone too can be next in the queue.
        undo: () async => ++undone == 2 ? answer.complete(7) : null,
      );
      expect(await result, 7);
      expect(undone, 2);
    });

    test('is not looked for if the database answers', () async {
      await untilAnswered(
        Future<void>.delayed(patience ~/ 4),
        patience: patience,
        undo: () async => fail('undone'),
      );
    });

    test('is undone only if there is one', () async {
      const channel = MethodChannel('com.tekartik.sqflite');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final sql = <Object?>[];
      var isOpen = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getDatabasesPath':
            return '/databases';
          case 'openDatabase':
            expect(call.arguments['path'], '/databases/$databaseName');
            return {'id': 3, 'recoveredInTransaction': isOpen};
        }
        expect(call.arguments['id'], 3);
        sql.add(call.arguments['sql']);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await undoAbandoned();
      expect(sql, ['ROLLBACK']);
      isOpen = false;
      await undoAbandoned();
      expect(sql, hasLength(1));
    });
  });

  test('a new database gets every migration, and keeps data', () async {
    var db = await openAppDatabase(databaseFactoryFfi, path);
    expect(await db.getVersion(), migrations.length);
    await db.insert('filters', {
      'name': 'Nexi',
      'name_key': 'nexi',
      'active': 1,
      'keywords': '["nexi"]',
      'excluded': '[]',
    });
    await db.close();

    db = await openAppDatabase(databaseFactoryFfi, path);
    expect(await db.query('filters'), hasLength(1));
    await db.close();
  });

  test('filters made before the sources existed use them all', () async {
    var db = await openAppDatabase(
      databaseFactoryFfi,
      path,
      steps: migrations.take(1).toList(),
    );
    await db.insert('filters', {
      'name': 'Nexi',
      'name_key': 'nexi',
      'active': 1,
      'keywords': '["nexi"]',
      'excluded': '[]',
    });
    await db.close();

    db = await openAppDatabase(databaseFactoryFfi, path);
    final filter = (await FilterStore(db).all()).single;
    expect((filter.name, filter.sources), ('Nexi', null));
    await db.close();
  });

  test('errors written in Italian by an older version are dropped', () async {
    var db = await openAppDatabase(
      databaseFactoryFfi,
      path,
      steps: migrations.take(2).toList(),
    );
    await db.update('sources', {'error': 'Guasto', 'last_success': 1});
    await db.close();

    db = await openAppDatabase(databaseFactoryFfi, path);
    final source = (await SourceStore(db).all()).first;
    expect(source.error, isNull);
    expect(source.lastSuccess, isNotNull);
    await db.close();
  });

  test('filters and sources of an older version start now', () async {
    // SQLite writes whole seconds.
    final before = DateTime.now().subtract(const Duration(seconds: 1));
    var db = await openAppDatabase(
      databaseFactoryFfi,
      path,
      steps: migrations.take(3).toList(),
    );
    await db.insert('filters', {
      'name': 'Nexi',
      'name_key': 'nexi',
      'active': 1,
      'keywords': '["nexi"]',
      'excluded': '[]',
    });
    await db.close();

    db = await openAppDatabase(databaseFactoryFfi, path);
    // Otherwise the first check would tell years of news as new.
    expect((await FilterStore(db).all()).single.since!.isAfter(before), isTrue);
    for (final source in await SourceStore(db).all()) {
      expect(source.since!.isAfter(before), isTrue);
      expect(source.checkpoint, isNull);
    }
    await db.close();
  });

  test('links are allowed only for the default sources but two', () async {
    var db = await openAppDatabase(
      databaseFactoryFfi,
      path,
      steps: migrations.take(4).toList(),
    );
    await db.insert('sources', {
      'key': 'https://example.org/feed',
      'name': 'Mio',
      'kind': 'feed',
      'url': 'https://example.org/feed',
      'active': 1,
    });
    await db.close();

    db = await openAppDatabase(databaseFactoryFfi, path);
    final sources = await SourceStore(db).all();
    expect(sources, hasLength(32));
    expect(sources.where((s) => !s.allowsLinks).map((s) => s.key), [
      'ransomware-live',
      'insicurezza-digitale',
      'https://example.org/feed',
    ]);
    // For who already has the app too.
    expect(await SettingsStore(db).blocksLinks(), isTrue);
    await db.close();
  });

  /// An alert of the source with this [key].
  Map<String, Object?> alertOf(String key) => {
    'source_key': key,
    'news_id': 'a',
    'title': 'A',
    'text': '',
    'exploited': 0,
    'cves': '[]',
    'folded': 'a',
    'state': 'seen',
    'hidden': 0,
    'updated': 1,
    'last_seen': 1,
  };

  /// A database with only the first [count] migrations, changed by [prepare]
  /// and then updated.
  Future<Database> updated(
    int count,
    Future<void> Function(Database db) prepare,
  ) async {
    final old = await openAppDatabase(
      databaseFactoryFfi,
      path,
      steps: migrations.take(count).toList(),
    );
    await prepare(old);
    await old.close();
    final db = await openAppDatabase(databaseFactoryFfi, path);
    addTearDown(db.close);
    return db;
  }

  group('the default feeds of an update', () {
    test('start now, and leave the other sources as they were', () async {
      // SQLite writes whole seconds.
      final before = DateTime.now().subtract(const Duration(seconds: 1));
      late List<Map<String, Object?>> old;
      final db = await updated(5, (db) async {
        await db.update('sources', {
          'active': 0,
          'interval': 7200,
          'allow_links': 0,
          'since': 1,
        }, where: "key = 'nvd'");
        await db.insert('sources', {
          'key': 'https://example.org/feed',
          'name': 'Mio',
          'kind': 'feed',
          'url': 'https://example.org/feed',
          'active': 1,
        });
        old = await db.query('sources', orderBy: 'id');
      });
      final rows = await db.query('sources', orderBy: 'id');
      expect(rows.take(13), old);
      expect(rows, hasLength(32));
      for (final source in (await SourceStore(
        db,
      ).all()).where((s) => s.id! > 13)) {
        // Otherwise the first check would tell the news already there as new.
        expect(source.since!.isAfter(before), isTrue, reason: source.key);
        expect(source.isDefault, isTrue, reason: source.key);
      }
    });

    test('take the place of the same one added by hand', () async {
      const url = 'https://spring.io/security.atom';
      late Map<String, Object?> old;
      final db = await updated(5, (db) async {
        final id = await db.insert('sources', {
          'key': url,
          'name': 'Primavera',
          'kind': 'feed',
          'url': url,
          'active': 0,
          'interval': 7200,
          'allow_links': 0,
          'since': 1,
          'checkpoint': 2,
          'etag': '"x"',
        });
        await db.insert('alerts', alertOf(url));
        await db.insert('alerts', alertOf('nvd'));
        await FilterStore(db)
            .save(Filter(name: 'A', keywords: ['a'], sources: {url}));
        old = (await db.query('sources', where: 'id = $id')).single;
      });
      final row = (await db.query('sources', where: "key = 'spring'")).single;
      expect(row, {
        ...old,
        'key': 'spring',
        'name': 'Spring Security Advisories',
        'default_active': 1,
        'default_interval': 3600,
        'default_allow_links': 1,
      });
      expect(await db.query('sources'), hasLength(31));
      final alerts = await db.query('alerts', orderBy: 'id');
      expect(alerts.map((a) => a['source_key']), ['spring', 'nvd']);
      expect((await FilterStore(db).all()).single.sources, {'spring'});
    });

    test('get back the alerts of the same one deleted', () async {
      const url = 'https://krebsonsecurity.com/feed/';
      final db = await updated(5, (db) => db.insert('alerts', alertOf(url)));
      expect((await db.query('alerts')).single['source_key'], 'krebs');
    });
  });

  group('the GitHub sources of an update', () {
    test('start now, and leave the other sources as they were', () async {
      // SQLite writes whole seconds.
      final before = DateTime.now().subtract(const Duration(seconds: 1));
      late List<Map<String, Object?>> old;
      final db = await updated(6, (db) async {
        await db.update('sources', {
          'active': 0,
          'interval': 7200,
          'allow_links': 0,
          'since': 1,
        }, where: "key = 'spring'");
        old = await db.query('sources', orderBy: 'id');
      });
      final rows = await db.query('sources', orderBy: 'id');
      expect(rows.take(27), old);
      final added = (await SourceStore(db).all()).skip(27);
      expect(added.map((s) => (s.key, s.name, '${s.url}')), [
        for (final (ecosystem, name) in [
          ('maven', 'Maven'),
          ('npm', 'npm'),
          ('pip', 'pip'),
          ('composer', 'Composer'),
        ])
          (
            'github-$ecosystem',
            'GitHub: $name',
            'https://api.github.com/advisories?ecosystem=$ecosystem'
                '&type=reviewed&sort=published&direction=desc&per_page=100',
          ),
      ]);
      for (final source in added) {
        expect(source.kind, SourceKind.githubAdvisories, reason: source.key);
        expect(
          (source.active, source.interval, source.allowsLinks),
          (true, 3600, true),
          reason: source.key,
        );
        expect(source.isDefault, isTrue, reason: source.key);
        // Otherwise the first check would tell the news already there as new.
        expect(source.since!.isAfter(before), isTrue, reason: source.key);
      }
    });

    test('take the place of the same address added by hand', () async {
      const url =
          'https://api.github.com/advisories?ecosystem=npm'
          '&type=reviewed&sort=published&direction=desc&per_page=100';
      final before = DateTime.now().subtract(const Duration(seconds: 1));
      final db = await updated(6, (db) async {
        await db.insert('sources', {
          'key': url,
          'name': 'Mio',
          'kind': 'feed',
          'url': url,
          'active': 0,
          'interval': 7200,
          'allow_links': 0,
          'since': 1,
          'error': 'badFormat ',
          'last_check': 2,
          'failing': 3,
          'last_failure': 2,
          'reported': 1,
        });
        // From another address, which the user then changed to this one.
        await db.insert('alerts', alertOf(url));
        await db.insert('alerts', alertOf('nvd'));
        await FilterStore(db)
            .save(Filter(name: 'A', keywords: ['a'], sources: {url}));
      });
      final sources = await SourceStore(db).all();
      expect(sources, hasLength(31));
      final npm = sources.singleWhere((s) => '${s.url}' == url);
      expect((npm.key, npm.name), ('github-npm', 'GitHub: npm'));
      // As a feed it could never be read.
      expect(npm.kind, SourceKind.githubAdvisories);
      expect(npm.since!.isAfter(before), isTrue);
      expect(npm.isDefault, isTrue);
      // Its errors were those of the feed.
      expect((npm.error, npm.lastCheck), (null, null));
      final row = (await db.query(
        'sources',
        where: "key = 'github-npm'",
      )).single;
      expect(
        (row['failing'], row['last_failure'], row['reported']),
        (0, null, 0),
      );
      expect((npm.active, npm.interval, npm.allowsLinks), (false, 7200, false));
      expect((await FilterStore(db).all()).single.sources, {'github-npm'});
      final alerts = await db.query('alerts', orderBy: 'id');
      expect(alerts.map((a) => a['source_key']), ['github-npm', 'nvd']);

      await SourceStore(db).restoreDefaults();
      final restored = (await SourceStore(
        db,
      ).all()).singleWhere((s) => s.key == 'github-npm');
      expect(
        (restored.active, restored.interval, restored.allowsLinks),
        (true, 3600, true),
      );
    });
  });

  test('an older database gets only the missing migrations', () async {
    final first = [
      ['CREATE TABLE a (x)'],
    ];
    var db = await openAppDatabase(databaseFactoryFfi, path, steps: first);
    await db.insert('a', {'x': 1});
    await db.close();

    db = await openAppDatabase(
      databaseFactoryFfi,
      path,
      // Running the first step again would fail: the table exists.
      steps: [
        ...first,
        ['CREATE TABLE b (y)'],
      ],
    );
    expect(await db.query('a'), hasLength(1));
    expect(await db.query('b'), isEmpty);
    await db.close();
  });
}
