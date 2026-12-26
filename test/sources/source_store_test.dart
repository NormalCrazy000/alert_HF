import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/invalid_data.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/source.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late SourceStore store;

  setUp(() async {
    sqfliteFfiInit();
    db = await openAppDatabase(databaseFactoryFfi, inMemoryDatabasePath);
    store = SourceStore(db);
  });
  tearDown(() => db.close());

  /// The stored source with this [key].
  Future<Source> byKey(String key) async =>
      (await store.all()).singleWhere((s) => s.key == key);

  final feed = Source.custom(name: 'Mio', url: 'https://example.org/feed');

  test('starts with the default sources', () async {
    final sources = await store.all();
    expect(sources, hasLength(12));
    expect(sources.every((s) => s.isDefault), isTrue);
    expect(sources.every((s) => s.url.isScheme('https')), isTrue);
    expect(sources.where((s) => !s.active).map((s) => s.key), [
      'debian',
      'microsoft',
    ]);
    expect((await byKey('google-news')).interval, 900);
    expect((await byKey('hibp')).interval, 6 * 60 * 60);
    expect((await byKey('nvd')).interval, isNull);
    expect((await byKey('nvd')).kind, SourceKind.nvd);
  });

  test('adds, changes and deletes a feed', () async {
    await store.save(feed);
    var stored = await byKey('https://example.org/feed');
    expect(
      (stored.name, stored.isDefault, stored.active),
      ('Mio', false, true),
    );

    await store.save(
      Source.custom(
        id: stored.id,
        name: 'Altro',
        url: 'https://example.org/2',
        interval: 60,
        active: false,
      ),
    );
    stored = await byKey('https://example.org/2');
    expect((stored.name, stored.interval, stored.active), ('Altro', 60, false));

    await store.delete(stored);
    expect(await store.all(), hasLength(12));
  });

  test('refuses an address that is already there', () async {
    await store.save(feed);
    await expectLater(
      store.save(Source.custom(name: 'x', url: 'HTTPS://EXAMPLE.org/feed')),
      throwsA(isA<DuplicateSourceException>()),
    );
    await expectLater(
      store.save(
        Source.custom(name: 'x', url: 'https://cert-agid.gov.it/feed/'),
      ),
      throwsA(isA<DuplicateSourceException>()),
    );
  });

  test('restores the defaults and leaves the other feeds alone', () async {
    final nvd = await byKey('nvd');
    await store.setSchedule(nvd.id!, active: false, interval: 7200);
    expect((await byKey('nvd')).active, isFalse);
    await store.setSchedule((await byKey('debian')).id!, active: true);
    await store.save(
      Source.custom(name: 'x', url: 'https://example.org/feed', active: false),
    );

    await store.restoreDefaults();
    final restored = await byKey('nvd');
    expect((restored.active, restored.interval), (true, null));
    expect((await byKey('debian')).active, isFalse);
    expect((await byKey('hibp')).interval, 6 * 60 * 60);
    expect((await byKey('https://example.org/feed')).active, isFalse);
  });

  test('a default source is never deleted', () async {
    await store.delete(await byKey('nvd'));
    expect(await store.all(), hasLength(12));
  });

  test('an error keeps the time of the last success', () async {
    final id = (await byKey('nvd')).id!;
    final time = DateTime.utc(2026, 12, 26, 10);
    await store.recordSuccess(id, time);
    await store.recordError(
      id,
      const SourceException(SourceProblem.wrongType, 'image/png'),
    );
    var nvd = await byKey('nvd');
    expect(nvd.lastSuccess, time);
    expect(
      (nvd.error?.problem, nvd.error?.detail),
      (SourceProblem.wrongType, 'image/png'),
    );

    await store.recordSuccess(id, time);
    nvd = await byKey('nvd');
    expect(nvd.error, isNull);
    // The other sources are not touched.
    expect((await byKey('hibp')).lastSuccess, isNull);
  });

  test('deleting a feed never widens the filters that used it', () async {
    final filters = FilterStore(db);
    await store.save(feed);
    final mine = await byKey('https://example.org/feed');
    await filters.save(
      Filter(name: 'Solo', keywords: ['a'], sources: {mine.key}),
    );
    await filters.save(Filter(name: 'Tutte', keywords: ['a']));

    await store.delete(mine);
    final [only, all] = await filters.all();
    expect(only.sources, isEmpty);
    expect(only.usesSource('nvd'), isFalse);
    expect(all.usesSource('nvd'), isTrue);
  });

  group('a feed address', () {
    test('must be a whole HTTPS one', () {
      for (final url in [
        '',
        'ciao',
        'http://example.org',
        'https://',
        'ftp://example.org',
        'https://user:pw@example.org',
        'https://ex ample.org/%',
      ]) {
        expect(
          () => Source.custom(name: 'x', url: url),
          throwsA(isA<InvalidDataException>()),
          reason: url,
        );
      }
    });

    test('goes with a name and an interval of at least 60 seconds', () {
      const url = 'https://example.org';
      expect(
        () => Source.custom(name: ' ', url: url),
        throwsA(isA<InvalidDataException>()),
      );
      expect(
        () => Source.custom(name: 'x', url: url, interval: 59),
        throwsA(isA<InvalidDataException>()),
      );
      expect(Source.custom(name: 'x', url: url, interval: 60).interval, 60);
    });
  });
}
