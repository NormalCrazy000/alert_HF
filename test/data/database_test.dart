import 'dart:async';
import 'dart:io';

import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/settings/settings_store.dart';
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

  test('links are allowed only for the default sources but one', () async {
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
    expect(sources, hasLength(13));
    expect(sources.where((s) => !s.allowsLinks).map((s) => s.key), [
      'ransomware-live',
      'https://example.org/feed',
    ]);
    // For who already has the app too.
    expect(await SettingsStore(db).blocksLinks(), isTrue);
    await db.close();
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
