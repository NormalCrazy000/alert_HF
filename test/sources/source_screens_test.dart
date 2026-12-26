import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/main.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/source.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../fake_reader.dart';

void main() {
  late Database db;
  late SourceStore store;
  late FilterStore filters;
  late FakeReader reader;

  setUp(() async {
    // Widget tests fake the clock: a database on another isolate would hang.
    db = await openAppDatabase(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    store = SourceStore(db);
    filters = FilterStore(db);
    reader = FakeReader();
  });
  tearDown(() => db.close());

  /// Taps [finder], scrolling to it if needed, and waits for the screen to
  /// settle.
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Starts the app and opens the sources.
  Future<void> start(WidgetTester tester) async {
    // Tall enough for the whole list.
    tester.view.physicalSize = const Size(1200, 5000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AlertHfApp(filters: filters, sources: store, reader: reader),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Fonti'));
  }

  /// The stored source with this [key].
  Future<Source> byKey(String key) async =>
      (await store.all()).singleWhere((s) => s.key == key);

  /// The tile of the source called [name].
  Finder tile(String name) => find.widgetWithText(ListTile, name);

  testWidgets('lists the sources and switches them', (tester) async {
    await start(tester);
    expect(find.byType(ListTile), findsNWidgets(12));
    expect(find.textContaining('inviate a Google'), findsOneWidget);
    await tap(
      tester,
      find.descendant(of: tile('Debian'), matching: find.byType(Switch)),
    );
    expect((await byKey('debian')).active, isTrue);

    // Switching must not touch the interval.
    await tap(
      tester,
      find.descendant(
        of: tile('Have I Been Pwned'),
        matching: find.byType(Switch),
      ),
    );
    final hibp = await byKey('hibp');
    expect((hibp.active, hibp.interval), (false, 6 * 60 * 60));
  });

  testWidgets('shows the last success and the error', (tester) async {
    final id = (await byKey('nvd')).id!;
    await store.recordSuccess(id, DateTime.utc(2026, 12, 20, 12));
    await store.recordError(id, 'Guasto di prova');
    await start(tester);
    expect(find.textContaining('20/12/2026'), findsOneWidget);
    expect(find.textContaining('Guasto di prova'), findsOneWidget);
  });

  testWidgets('adds a feed, explaining what is wrong', (tester) async {
    await start(tester);
    await tap(tester, find.byType(FloatingActionButton));
    await tester.enterText(find.bySemanticsLabel('Indirizzo'), 'http://x.it');
    await tester.enterText(
      find.bySemanticsLabel('Intervallo in secondi'),
      '30',
    );
    await tap(tester, find.text('Salva'));
    expect(find.text('Il nome è obbligatorio.'), findsOneWidget);
    expect(find.textContaining('https://'), findsWidgets);
    expect(find.text('Il minimo è 60 secondi.'), findsOneWidget);

    await tester.enterText(find.bySemanticsLabel('Nome'), 'Mio');
    await tester.enterText(
      find.bySemanticsLabel('Indirizzo'),
      'https://cert-agid.gov.it/feed/',
    );
    await tester.enterText(find.bySemanticsLabel('Intervallo in secondi'), '');
    await tap(tester, find.text('Salva'));
    expect(find.text('Questo indirizzo c\'è già.'), findsOneWidget);

    await tester.enterText(
      find.bySemanticsLabel('Indirizzo'),
      'https://example.org/feed',
    );
    await tap(tester, find.text('Salva'));
    expect(tile('Mio'), findsOneWidget);
    expect((await byKey('https://example.org/feed')).interval, isNull);
  });

  testWidgets('changes and deletes a feed', (tester) async {
    await store.save(
      Source.custom(name: 'Mio', url: 'https://example.org/feed'),
    );
    await start(tester);
    await tap(tester, tile('Mio'));
    await tester.enterText(find.bySemanticsLabel('Nome'), 'Altro');
    await tap(tester, find.text('Salva'));
    expect((await byKey('https://example.org/feed')).name, 'Altro');

    await tap(tester, tile('Altro'));
    await tap(tester, find.byTooltip('Elimina'));
    await tap(tester, find.text('Elimina'));
    expect(await store.all(), hasLength(12));
  });

  testWidgets('a default source changes only its schedule', (tester) async {
    await start(tester);
    await tap(tester, tile('NVD'));
    expect(find.bySemanticsLabel('Nome'), findsNothing);
    expect(find.byTooltip('Elimina'), findsNothing);
    await tester.enterText(
      find.bySemanticsLabel('Intervallo in secondi'),
      '600',
    );
    await tap(tester, find.text('Salva'));
    expect((await byKey('nvd')).interval, 600);
  });

  testWidgets('restores the default sources after a confirmation', (
    tester,
  ) async {
    await store.setSchedule((await byKey('nvd')).id!, active: false);
    await start(tester);
    await tap(tester, find.byType(PopupMenuButton<VoidCallback>));
    await tap(tester, find.text('Ripristina predefinite'));
    await tap(tester, find.text('Annulla'));
    expect((await byKey('nvd')).active, isFalse);

    await tap(tester, find.byType(PopupMenuButton<VoidCallback>));
    await tap(tester, find.text('Ripristina predefinite'));
    await tap(tester, find.text('Ripristina'));
    expect((await byKey('nvd')).active, isTrue);
  });

  group('trying a source', () {
    testWidgets('shows its news and notes the success', (tester) async {
      reader.news = [
        News(
          id: '1',
          title: 'Falla in Nexi',
          text: 'Il testo',
          date: DateTime.utc(2026, 12, 20, 12),
          severity: Severity.high,
          cves: const ['CVE-2026-1234'],
        ),
      ];
      await start(tester);
      await tap(tester, tile('CERT-AGID'));
      await tap(tester, find.text('Prova fonte'));
      expect(find.text('Falla in Nexi'), findsOneWidget);
      expect(find.text('Il testo'), findsOneWidget);
      expect(find.textContaining('Alta'), findsOneWidget);
      expect(find.textContaining('CVE-2026-1234'), findsOneWidget);
      expect(find.text('Notizie ricevute: 1'), findsOneWidget);
      // A trial reads everything again, whatever was read before.
      expect(reader.asked!.from, isNull);
      expect((await byKey('cert-agid')).lastSuccess, isNotNull);
    });

    testWidgets('shows an error and notes it', (tester) async {
      reader.error = const SourceException('Guasto di prova');
      await start(tester);
      await tap(tester, tile('CERT-AGID'));
      await tap(tester, find.text('Prova fonte'));
      expect(find.text('Guasto di prova'), findsOneWidget);
      expect((await byKey('cert-agid')).error, 'Guasto di prova');
    });

    testWidgets('works on a feed not saved yet, noting nothing', (
      tester,
    ) async {
      await store.save(
        Source.custom(name: 'Mio', url: 'https://example.org/feed'),
      );
      await start(tester);
      await tap(tester, tile('Mio'));
      await tester.enterText(
        find.bySemanticsLabel('Indirizzo'),
        'https://example.org/altro',
      );
      await tap(tester, find.text('Prova fonte'));
      expect('${reader.asked!.source.url}', 'https://example.org/altro');
      expect(find.textContaining('nessuna notizia'), findsOneWidget);
      // The saved address was not the one tried.
      expect((await byKey('https://example.org/feed')).lastSuccess, isNull);
    });

    testWidgets('reads only one day of NVD', (tester) async {
      await start(tester);
      await tap(tester, tile('NVD'));
      await tap(tester, find.text('Prova fonte'));
      final age = DateTime.now().difference(reader.asked!.from!.time);
      expect(age.inHours, inInclusiveRange(23, 25));
    });

    testWidgets('gives the filters to Google News', (tester) async {
      await filters.save(Filter(name: 'Nexi', keywords: ['nexi']));
      await start(tester);
      await tap(tester, tile('Google News Italia'));
      expect(find.textContaining('inviate a Google'), findsOneWidget);
      await tap(tester, find.text('Prova fonte'));
      expect(reader.asked!.filters.single.name, 'Nexi');
    });
  });
}
