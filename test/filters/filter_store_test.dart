import 'dart:io';

import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/default_filters.dart';
import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/settings/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late FilterStore store;

  setUp(() async {
    sqfliteFfiInit();
    db = await openAppDatabase(databaseFactoryFfi, inMemoryDatabasePath);
    store = FilterStore(db);
  });
  tearDown(() => db.close());

  /// The stored filters, as name → keywords.
  Future<Map<String, List<String>>> stored() async => {
    for (final f in await store.all()) f.name: f.keywords,
  };

  test('keeps every field of a filter', () async {
    final filter = Filter(
      name: 'Nexi',
      active: false,
      keywords: ['nexi', 'data breach'],
      excluded: ['calcio'],
      minSeverity: Severity.medium,
      sources: {'nvd', 'cert-agid'},
    );
    await store.save(filter);
    final read = (await store.all()).single;
    expect(read.toJson(), filter.toJson());
    expect(read.id, isNotNull);
  });

  test('lists filters by name, ignoring case and accents', () async {
    for (final name in ['ubuntu', 'Énel', 'Nexi']) {
      await store.save(Filter(name: name, keywords: ['x']));
    }
    expect((await stored()).keys, ['Énel', 'Nexi', 'ubuntu']);
  });

  test('changes, switches and deletes a filter', () async {
    await store.save(Filter(name: 'Nexi', keywords: ['nexi']));
    var filter = (await store.all()).single;
    await store.save(
      Filter(id: filter.id, name: 'Nexi SpA', keywords: ['nexi spa']),
    );
    expect(await stored(), {
      'Nexi SpA': ['nexi spa'],
    });

    await store.setActive(filter.id!, false);
    filter = (await store.all()).single;
    expect(filter.active, isFalse);

    await store.delete(filter.id!);
    expect(await store.all(), isEmpty);
  });

  test('changes the sources of a filter', () async {
    await store.save(Filter(name: 'A', keywords: ['a'], sources: {'nvd'}));
    final id = (await store.all()).single.id;
    await store.save(
      Filter(id: id, name: 'B', keywords: ['a'], sources: {'hibp'}),
    );
    expect((await store.all()).single.sources, {'hibp'});
    await store.save(Filter(id: id, name: 'B', keywords: ['a']));
    expect((await store.all()).single.sources, isNull);
  });

  test('refuses a name already taken, changing nothing', () async {
    await store.save(Filter(name: 'Nexi', keywords: ['nexi']));
    await store.save(Filter(name: 'Ubuntu', keywords: ['ubuntu']));
    final ubuntu = (await store.all()).last;

    await expectLater(
      store.save(Filter(name: 'NEXI', keywords: ['altro'])),
      throwsA(isA<DuplicateNameException>()),
    );
    await expectLater(
      store.save(Filter(id: ubuntu.id, name: 'nexi', keywords: ['altro'])),
      throwsA(isA<DuplicateNameException>()),
    );
    expect(await stored(), {
      'Nexi': ['nexi'],
      'Ubuntu': ['ubuntu'],
    });
  });

  group('the default filters', () {
    final names = {for (final filter in defaultFilters) filter.name};

    /// Deletes the stored filter with this [name].
    Future<void> delete(String name) async => store.delete(
      (await store.all()).singleWhere((f) => f.name == name).id!,
    );

    test('are added at the first start, next to those of the user', () async {
      await store.save(Filter(name: 'Nexi', keywords: ['nexi']));
      await store.addDefaultsOnce();
      final filters = await store.all();
      expect({for (final f in filters) f.name}, {'Nexi', ...names});
      expect(filters.every((f) => f.active), isTrue);
      final added = {for (final f in filters) f.name: f.toJson()};
      for (final filter in defaultFilters) {
        expect(added[filter.name], filter.toJson());
      }
    });

    test('do not come back at the next start', () async {
      await store.addDefaultsOnce();
      await delete('Java');
      await store.addDefaultsOnce();
      expect((await stored()).keys.toSet(), names.difference({'Java'}));

      // Not even if there is none left.
      await store.import([
        Filter(name: 'Nexi', keywords: ['nexi']),
      ], replaceAll: true);
      await store.addDefaultsOnce();
      expect((await stored()).keys, ['Nexi']);
    });

    test('need no writing at the next start', () async {
      final dir = await Directory.systemTemp.createTemp('alert_hf');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/test.db';
      final app = await openAppDatabase(databaseFactoryFfi, path);
      addTearDown(app.close);
      await FilterStore(app).addDefaultsOnce();

      // The service, on a connection of its own, is writing.
      final service = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      addTearDown(service.close);
      await service.transaction((_) => FilterStore(app).addDefaultsOnce());
    });

    test('leave alone a filter of the user with the same name', () async {
      await store.save(
        Filter(name: 'BANCHE', active: false, keywords: ['la mia']),
      );
      final before = (await store.all()).single;
      await store.addDefaultsOnce();
      final filters = await store.all();
      expect(filters, hasLength(defaultFilters.length));
      final after = filters.singleWhere((f) => f.id == before.id);
      expect(after.toJson(), before.toJson());
      expect(after.since, before.since);
    });

    test('are restored only where missing', () async {
      await store.addDefaultsOnce();
      await delete('Java');
      final banks = (await store.all()).singleWhere((f) => f.name == 'Banche');
      await store.save(
        Filter(id: banks.id, name: 'Banche', active: false, keywords: ['mia']),
      );
      expect(await store.addDefaults(), 1);
      final filters = {for (final f in await store.all()) f.name: f};
      expect(filters.keys.toSet(), names);
      expect(filters['Banche']!.keywords, ['mia']);
      expect(filters['Banche']!.active, isFalse);
      expect(await store.addDefaults(), 0);
    });

    test('are added all or none, and then at the next start', () async {
      // The last one can't be written.
      await db.execute(
        'CREATE TRIGGER refuse BEFORE INSERT ON filters '
        "WHEN NEW.name = '${defaultFilters.last.name}' "
        "BEGIN SELECT RAISE(ABORT, 'refused'); END",
      );
      await expectLater(
        store.addDefaultsOnce(),
        throwsA(isA<DatabaseException>()),
      );
      expect(await store.all(), isEmpty);
      expect(await SettingsStore(db).hasDefaultFilters(), isFalse);

      await db.execute('DROP TRIGGER refuse');
      await store.addDefaultsOnce();
      expect(await store.all(), hasLength(defaultFilters.length));
      expect(await SettingsStore(db).hasDefaultFilters(), isTrue);
    });
  });

  group('import', () {
    late int nexiId;

    setUp(() async {
      await store.save(Filter(name: 'Nexi', keywords: ['vecchia']));
      await store.save(Filter(name: 'Ubuntu', keywords: ['ubuntu']));
      nexiId = (await store.all()).first.id!;
    });

    final fromFile = [
      Filter(name: 'NEXI', keywords: ['nuova']),
      Filter(name: 'Unieuro', keywords: ['unieuro']),
    ];

    test('merging keeps the others and the file wins on equal names', () async {
      await store.import(fromFile, replaceAll: false);
      expect(await stored(), {
        'NEXI': ['nuova'],
        'Ubuntu': ['ubuntu'],
        'Unieuro': ['unieuro'],
      });
      // Later features link to the id, so an updated filter must keep it.
      expect((await store.all()).first.id, nexiId);
    });

    test('ignores unknown sources and reports them', () async {
      final unknown = await store.import([
        Filter(
          name: 'Nexi',
          keywords: ['a'],
          sources: {'nvd', 'https://example.org/x'},
        ),
        Filter(name: 'Altro', keywords: ['a'], sources: {'boh'}),
      ], replaceAll: false);
      expect(unknown, {'https://example.org/x', 'boh'});
      final byName = {for (final f in await store.all()) f.name: f.sources};
      expect(byName['Nexi'], {'nvd'});
      // Not null: the filter must not end up on every source.
      expect(byName['Altro'], isEmpty);
      expect(byName['Ubuntu'], isNull);
    });

    test('knows a default source by its address too', () async {
      // As in a file from when the user had added that feed by hand.
      const url = 'https://spring.io/security.atom';
      final unknown = await store.import([
        Filter(name: 'Nexi', keywords: ['a'], sources: {url}),
        // The same source twice.
        Filter(name: 'Altro', keywords: ['a'], sources: {'spring', url}),
      ], replaceAll: false);
      expect(unknown, isEmpty);
      final byName = {for (final f in await store.all()) f.name: f.sources};
      expect(byName['Nexi'], {'spring'});
      expect(byName['Altro'], {'spring'});
    });

    test('replacing leaves only what is in the file', () async {
      await store.import(fromFile, replaceAll: true);
      expect(await stored(), {
        'NEXI': ['nuova'],
        'Unieuro': ['unieuro'],
      });
    });

    test('a failure halfway changes nothing', () async {
      final before = await stored();
      await expectLater(
        // Two equal names never pass the file check: here they force an error.
        store.import([
          Filter(name: 'Unieuro', keywords: ['a']),
          Filter(name: 'unieuro', keywords: ['b']),
        ], replaceAll: true),
        throwsA(isA<DatabaseException>()),
      );
      expect(await stored(), before);
    });
  });

  group('a filter starts over', () {
    /// Whether it does when [change] is saved in place of a filter that was
    /// made long ago.
    Future<bool> startsOver(
      Filter Function(int id) change, {
      bool active = true,
    }) async {
      await store.save(
        Filter(name: 'A', keywords: ['a'], active: active, sources: {'nvd'}),
      );
      await db.update('filters', {'since': 0});
      await store.save(change((await store.all()).single.id!));
      return (await store.all()).single.since!.year > 2000;
    }

    test('when it looks for something else', () async {
      expect(
        await startsOver(
          (id) => Filter(id: id, name: 'A', keywords: ['b'], sources: {'nvd'}),
        ),
        isTrue,
      );
    });

    test('when it looks elsewhere', () async {
      expect(
        await startsOver((id) => Filter(id: id, name: 'A', keywords: ['a'])),
        isTrue,
      );
    });

    test('when it is switched on', () async {
      expect(
        await startsOver(
          (id) => Filter(id: id, name: 'A', keywords: ['a'], sources: {'nvd'}),
          active: false,
        ),
        isTrue,
      );
      await db.update('filters', {'since': 0, 'active': 0});
      final id = (await store.all()).single.id!;
      await store.setActive(id, true);
      expect((await store.all()).single.since!.year, greaterThan(2000));
    });

    test('but not with a new name alone, or if nothing changes', () async {
      expect(
        await startsOver(
          (id) => Filter(id: id, name: 'B', keywords: ['a'], sources: {'nvd'}),
        ),
        isFalse,
      );
      final id = (await store.all()).single.id!;
      await store.setActive(id, true);
      await store.import([
        Filter(name: 'b', keywords: ['a'], sources: {'nvd'}),
      ], replaceAll: false);
      expect((await store.all()).single.since!.year, lessThan(2000));
    });
  });
}
