import 'dart:io';

import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  late String path;

  setUp(() async {
    sqfliteFfiInit();
    dir = await Directory.systemTemp.createTemp('alert_hf');
    path = '${dir.path}/test.db';
  });
  tearDown(() => dir.delete(recursive: true));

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
