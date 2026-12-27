import 'package:alert_hf/alerts/alert.dart';
import 'package:alert_hf/alerts/alert_store.dart';
import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/source.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../sample_alerts.dart';

void main() {
  late Database db;
  late AlertStore store;

  setUp(() async {
    sqfliteFfiInit();
    db = await openAppDatabase(databaseFactoryFfi, inMemoryDatabasePath);
    store = AlertStore(db);
    await addAlerts(db, [
      const News(id: '1', title: 'Nexi è giù', text: 'Società di pagamenti'),
      const News(id: '2', title: 'Unieuro', cves: ['CVE-2026-1234']),
    ], filter: 'Nomi');
    await addAlerts(
      db,
      [const News(id: '3', title: 'Ubuntu')],
      filter: 'Sistemi',
      source: 'ubuntu',
    );
  });
  tearDown(() => db.close());

  /// The titles of [alerts].
  Future<Set<String>> titles(Future<List<Alert>> alerts) async => {
    for (final alert in await alerts) alert.news.title,
  };

  test('searches every word, ignoring case and accents', () async {
    expect(await titles(store.list(search: 'NEXI e')), {'Nexi è giù'});
    expect(await titles(store.list(search: ' societa  giu')), {'Nexi è giù'});
    expect(await titles(store.list(search: 'cve-2026-1234')), {'Unieuro'});
    expect(await titles(store.list(search: 'nexi unieuro')), isEmpty);
    // These mean something to SQL, but the user is looking for them.
    expect(await titles(store.list(search: "%' _")), isEmpty);
    expect(await store.list(), hasLength(3));
  });

  test('selects by state, filter and source together', () async {
    final unieuro = (await store.list(search: 'unieuro')).single;
    await store.setState(unieuro, AlertState.resolved);
    expect(await titles(store.list(state: AlertState.resolved)), {'Unieuro'});
    expect(await titles(store.list(filter: 'Sistemi')), {'Ubuntu'});
    expect(await titles(store.list(source: 'ubuntu')), {'Ubuntu'});
    expect(await titles(store.list(filter: 'Nomi', state: AlertState.unseen)), {
      'Nexi è giù',
    });
    expect(await titles(store.list(filter: 'Nomi', source: 'ubuntu')), isEmpty);
    expect(await store.filterNames(), ['Nomi', 'Sistemi']);
    expect(await store.sourceNames(), {
      'cert-agid': 'CERT-AGID',
      'ubuntu': 'Ubuntu Security Notices',
    });
  });

  test('the links of a feed lead to the site of its address', () async {
    final sources = SourceStore(db);
    const url = 'https://www.example.org/feed';
    await sources.save(Source.custom(name: 'Mio', url: url));
    await addAlerts(db, [const News(id: '4', title: 'Mia')], source: url);
    Future<(bool?, List<String>)> links() async {
      final alert = (await store.list(source: url)).single;
      return (alert.allowsLinks, alert.sites);
    }

    final (allowed, sites) = await links();
    expect(allowed, isFalse);
    expect(sites, ['example.org']);

    await sources.delete(
      (await sources.all()).singleWhere((s) => s.key == url),
    );
    final (gone, none) = await links();
    expect(gone, isNull);
    expect(none, isEmpty);
  });

  test('alerts saved with deceptive characters are read without', () async {
    await addAlerts(db, [const News(id: '1', title: 'Nexi è giù', text: 'b')]);
    // As they were saved before those characters were dropped.
    const bad = {'title': 'a\u202Eb', 'text': 'c\u200Bd'};
    await db.update('alerts', bad);
    await db.update('alert_changes', bad);
    final alert = (await store.byId(1))!;
    final change = alert.changes.single;
    expect((change.title, change.text), ('ab', 'cd'));
    // The list and the notifications too.
    for (final read in [
      alert,
      ...await store.list(),
      ...await store.pending(),
    ]) {
      expect((read.news.title, read.news.text), ('ab', 'cd'));
    }
  });

  test('the list has only the beginning of long texts', () async {
    await addAlerts(db, [News(id: '4', title: 'Lunga', text: 'a' * 5000)]);
    final alert = (await store.list(search: 'lunga')).single;
    expect(alert.news.text, hasLength(200));
    expect((await store.byId(alert.id))!.news.text, hasLength(5000));
  });

  test('what the user handles is no longer to be told', () async {
    final [a, b, c] = await store.pending();
    await store.setState(a, AlertState.seen);
    await store.setMuted(b.id, true);
    expect((await store.pending()).single.id, c.id);
    await store.markNotified([c]);
    expect(await store.pending(), isEmpty);
    expect((await store.byId(b.id))!.muted, isTrue);
  });

  test('alerts follow a feed to its new address, and outlive it', () async {
    final sources = SourceStore(db);
    await sources.save(Source.custom(name: 'Mio', url: 'https://a.it/'));
    final id = (await sources.all()).last.id;
    await addAlerts(db, [
      const News(id: '5', title: 'Mia'),
    ], source: 'https://a.it/');
    await sources.save(
      Source.custom(id: id, name: 'Mio', url: 'https://b.it/'),
    );
    expect((await store.list(search: 'mia')).single.sourceName, 'Mio');
    await sources.delete((await sources.all()).last);
    expect(
      (await store.list(search: 'mia')).single.sourceName,
      'https://b.it/',
    );
  });

  test('an alert that is gone is null', () async {
    expect(await store.byId(99), isNull);
  });
}
