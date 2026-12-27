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
    expect(sources, hasLength(31));
    expect(sources.every((s) => s.isDefault), isTrue);
    expect(sources.every((s) => s.url.isScheme('https')), isTrue);
    expect(sources.where((s) => !s.active).map((s) => s.key), [
      'debian',
      'microsoft',
      'insicurezza-digitale',
      'the-register',
    ]);
    expect(sources.where((s) => !s.allowsLinks).map((s) => s.key), [
      'ransomware-live',
      'insicurezza-digitale',
    ]);
    expect(sources.where((s) => s.interval == 60 * 60).map((s) => s.key), [
      'nodejs',
      'spring',
      'oracle',
      'kubernetes',
      'cert-eu',
      'cyber-canada',
      'cisco',
      'fortinet',
      'github-maven',
      'github-npm',
      'github-pip',
      'github-composer',
    ]);
    expect((await byKey('google-news')).interval, 900);
    expect((await byKey('hibp')).interval, 6 * 60 * 60);
    expect((await byKey('nvd')).interval, isNull);
    expect((await byKey('nvd')).kind, SourceKind.nvd);
    expect((await byKey('github-pip')).kind, SourceKind.githubAdvisories);
  });

  test('lists the default sources first, even those of an update', () async {
    await store.save(feed);
    // As if it had come after the feed.
    await db.update('sources', {'id': 1000}, where: "key = 'cisco'");
    final keys = (await store.all()).map((s) => s.key).toList();
    expect(keys.skip(30), ['cisco', feed.key]);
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
    expect(await store.all(), hasLength(31));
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

  group('the permission to open links', () {
    /// Whether the source with this [key] has it.
    Future<bool> isAllowed(String key) async => (await byKey(key)).allowsLinks;

    /// Saves the [feed], at this [url], with the permission on.
    Future<void> saveAllowed(String url, {int? id}) => store.save(
      Source.custom(id: id, name: 'Mio', url: url, allowsLinks: true),
    );

    test('goes back to its initial state only for the defaults', () async {
      for (final (key, allowed) in [
        ('nvd', false),
        ('ransomware-live', true),
      ]) {
        final id = (await byKey(key)).id!;
        await store.setSchedule(id, active: true, allowsLinks: allowed);
        expect(await isAllowed(key), allowed);
        // Switching the source does not touch it.
        await store.setSchedule(id, active: true);
        expect(await isAllowed(key), allowed);
      }
      await store.save(feed);
      await saveAllowed(feed.key, id: (await byKey(feed.key)).id);

      await store.restoreDefaults();
      expect(await isAllowed('nvd'), isTrue);
      expect(await isAllowed('ransomware-live'), isFalse);
      expect(await isAllowed(feed.key), isTrue);
    });

    test('of a feed is off until its address is saved', () async {
      await saveAllowed(feed.key);
      expect(await isAllowed(feed.key), isFalse);
      final id = (await byKey(feed.key)).id;
      await saveAllowed(feed.key, id: id);
      expect(await isAllowed(feed.key), isTrue);
      await saveAllowed('https://example.org/2', id: id);
      expect(await isAllowed('https://example.org/2'), isFalse);
    });
  });

  test('a default source is never deleted', () async {
    await store.delete(await byKey('nvd'));
    expect(await store.all(), hasLength(31));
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

  test('a success forgets the failures before it', () async {
    final id = (await byKey('cert-agid')).id!;
    await store.recordError(
      id,
      const SourceException(SourceProblem.httpError, '503'),
    );
    await db.update('sources', {
      'failing': const Duration(hours: 24).inMilliseconds,
    }, where: 'id = $id');
    expect(await store.toReport(), hasLength(1));
    await store.recordSuccess(id, DateTime.utc(2026, 12, 26, 10));
    expect(await store.toReport(), isEmpty);
  });

  group('starting over', () {
    /// Makes every source look as if it was checked long ago.
    Future<void> checked() => db.update('sources', {
      'since': 0,
      'last_check': 1,
      'checkpoint': 1,
      'etag': 'v1',
    });

    /// Whether the source with this [key] starts over.
    Future<bool> startsOver(String key) async {
      final source = await byKey(key);
      final isNew = source.since!.year > 2000;
      expect(source.checkpoint == null, isNew);
      expect(source.lastCheck == null, isNew);
      return isNew;
    }

    test('happens when a source is switched on', () async {
      await checked();
      final (nvd, debian) = (await byKey('nvd'), await byKey('debian'));
      await store.setSchedule(nvd.id!, active: true, interval: 900);
      expect(await startsOver('nvd'), isFalse);
      await store.setSchedule(debian.id!, active: true);
      expect(await startsOver('debian'), isTrue);
    });

    test('happens when the defaults switch it on again', () async {
      await store.setSchedule((await byKey('nvd')).id!, active: false);
      await checked();
      await store.restoreDefaults();
      expect(await startsOver('nvd'), isTrue);
      expect(await startsOver('hibp'), isFalse);
      expect(await startsOver('debian'), isFalse);
    });

    test('happens to a feed with a new address, not a new name', () async {
      await store.save(feed);
      expect((await byKey(feed.key)).since, isNotNull);
      await checked();
      final id = (await byKey(feed.key)).id;
      await store.save(
        Source.custom(id: id, name: 'Altro', url: '${feed.url}'),
      );
      expect(await startsOver(feed.key), isFalse);
      await store.save(
        Source.custom(id: id, name: 'Altro', url: 'https://example.org/2'),
      );
      expect(await startsOver('https://example.org/2'), isTrue);
    });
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
