import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/l10n/app_localizations.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/source.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../fake_reader.dart';
import '../test_app.dart';

void main() {
  // In both languages: a text checked here but written in the code would show up
  // the same in both, and fail in one.
  for (final language in ['it', 'en']) {
    group(language, () => _tests(lookupAppLocalizations(Locale(language))));
  }
}

/// Tests the screens on a phone whose language is that of [texts].
void _tests(AppLocalizations texts) {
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
    tester.platformDispatcher.localesTestValue = [Locale(texts.localeName)];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    // Tall enough for the whole list.
    tester.view.physicalSize = const Size(1200, 5000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(testApp(db, reader: reader));
    await tester.pumpAndSettle();
    await tap(tester, find.text(texts.sources));
  }

  /// The stored source with this [key].
  Future<Source> byKey(String key) async =>
      (await store.all()).singleWhere((s) => s.key == key);

  /// The row of the permission to open links.
  final linksSwitch = find.widgetWithText(SwitchListTile, texts.allowLinks);

  /// The tile of the source called [name].
  Finder tile(String name) => find.widgetWithText(ListTile, name);

  testWidgets('lists the sources and switches them', (tester) async {
    await start(tester);
    expect(find.byType(ListTile), findsNWidgets(12));
    expect(find.text(texts.neverChecked), findsNWidgets(12));
    expect(find.textContaining(texts.googleNotice), findsOneWidget);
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
    await store.recordError(
      id,
      const SourceException(SourceProblem.httpError, '503'),
    );
    await start(tester);
    expect(
      find.textContaining(
        // The month in letters: 01/02 is another day in another country.
        texts.localeName == 'it' ? '20 dic 2026' : 'Dec 20, 2026',
      ),
      findsOneWidget,
    );
    expect(find.text(texts.sourceHttpError('503')), findsOneWidget);
  });

  testWidgets('adds a feed, explaining what is wrong', (tester) async {
    await start(tester);
    await tap(tester, find.byType(FloatingActionButton));
    await tester.enterText(find.bySemanticsLabel(texts.address), 'http://x.it');
    await tester.enterText(find.bySemanticsLabel(texts.interval), '30');
    await tap(tester, find.text(texts.save));
    expect(find.text(texts.nameMissing), findsOneWidget);
    expect(find.text(texts.addressInvalid), findsOneWidget);
    expect(find.text(texts.intervalTooShort(60)), findsOneWidget);

    await tester.enterText(find.bySemanticsLabel(texts.name), 'Mio');
    await tester.enterText(
      find.bySemanticsLabel(texts.address),
      'https://cert-agid.gov.it/feed/',
    );
    await tester.enterText(find.bySemanticsLabel(texts.interval), '');
    await tap(tester, find.text(texts.save));
    await tap(tester, find.text(texts.goOn));
    expect(find.text(texts.addressTaken), findsOneWidget);

    await tester.enterText(
      find.bySemanticsLabel(texts.address),
      'https://example.org/feed',
    );
    // It can't be allowed to open links yet.
    expect(tester.widget<SwitchListTile>(linksSwitch).onChanged, isNull);
    await tap(tester, find.text(texts.save));
    expect(find.text(texts.unverifiedDetails), findsOneWidget);
    await tap(tester, find.text(texts.cancel));
    expect(await store.all(), hasLength(12));
    await tap(tester, find.text(texts.save));
    await tap(tester, find.text(texts.goOn));
    expect(tile('Mio'), findsOneWidget);
    expect((await byKey('https://example.org/feed')).interval, isNull);
  });

  testWidgets('allows the links of a feed until its address changes', (
    tester,
  ) async {
    const first = 'https://example.org/feed';
    const second = 'https://example.org/2';
    await store.save(Source.custom(name: 'Mio', url: first));
    await start(tester);
    await tap(tester, tile('Mio'));
    await tap(tester, linksSwitch);
    // The address is the same: there is nothing to confirm.
    await tap(tester, find.text(texts.save));
    expect((await byKey(first)).allowsLinks, isTrue);

    await tap(tester, tile('Mio'));
    await tester.enterText(find.bySemanticsLabel(texts.address), second);
    await tester.pumpAndSettle();
    final row = tester.widget<SwitchListTile>(linksSwitch);
    expect((row.value, row.onChanged), (false, null));
    await tap(tester, find.text(texts.save));
    await tap(tester, find.text(texts.cancel));
    expect((await byKey(first)).allowsLinks, isTrue);
    await tap(tester, find.text(texts.save));
    await tap(tester, find.text(texts.goOn));
    expect((await byKey(second)).allowsLinks, isFalse);
  });

  testWidgets('changes and deletes a feed', (tester) async {
    await store.save(
      Source.custom(name: 'Mio', url: 'https://example.org/feed'),
    );
    await start(tester);
    await tap(tester, tile('Mio'));
    await tester.enterText(find.bySemanticsLabel(texts.name), 'Altro');
    await tap(tester, find.text(texts.save));
    expect((await byKey('https://example.org/feed')).name, 'Altro');

    await tap(tester, tile('Altro'));
    await tap(tester, find.byTooltip(texts.delete));
    await tap(tester, find.text(texts.delete));
    expect(await store.all(), hasLength(12));
  });

  testWidgets('a default source changes only its schedule and links', (
    tester,
  ) async {
    await start(tester);
    await tap(tester, tile('NVD'));
    expect(find.bySemanticsLabel(texts.name), findsNothing);
    expect(find.byTooltip(texts.delete), findsNothing);
    await tester.enterText(find.bySemanticsLabel(texts.interval), '600');
    await tap(tester, find.text(texts.save));
    expect((await byKey('nvd')).interval, 600);
    expect((await byKey('nvd')).allowsLinks, isTrue);

    await tap(tester, tile('NVD'));
    await tap(tester, linksSwitch);
    await tap(tester, find.text(texts.save));
    expect((await byKey('nvd')).allowsLinks, isFalse);
  });

  testWidgets('restores the default sources after a confirmation', (
    tester,
  ) async {
    await store.setSchedule((await byKey('nvd')).id!, active: false);
    await start(tester);
    await tap(tester, find.byType(PopupMenuButton<VoidCallback>));
    await tap(tester, find.text(texts.restoreDefaults));
    await tap(tester, find.text(texts.cancel));
    expect((await byKey('nvd')).active, isFalse);

    await tap(tester, find.byType(PopupMenuButton<VoidCallback>));
    await tap(tester, find.text(texts.restoreDefaults));
    await tap(tester, find.text(texts.restore));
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
      await tap(tester, find.text(texts.trySource));
      expect(find.text('Falla in Nexi'), findsOneWidget);
      expect(find.text('Il testo'), findsOneWidget);
      expect(
        find.textContaining(texts.newsSeverity(texts.severityHigh)),
        findsOneWidget,
      );
      expect(find.textContaining('CVE-2026-1234'), findsOneWidget);
      expect(find.text(texts.newsReceived(1)), findsOneWidget);
      // A trial reads everything again, whatever was read before.
      expect(reader.asked!.from, isNull);
      expect((await byKey('cert-agid')).lastSuccess, isNotNull);
    });

    testWidgets('shows an error and notes it', (tester) async {
      reader.error = const SourceException(SourceProblem.tooLarge);
      await start(tester);
      await tap(tester, tile('CERT-AGID'));
      await tap(tester, find.text(texts.trySource));
      expect(find.text(texts.sourceTooLarge), findsOneWidget);
      expect((await byKey('cert-agid')).error?.problem, SourceProblem.tooLarge);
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
        find.bySemanticsLabel(texts.address),
        'https://example.org/altro',
      );
      await tap(tester, find.text(texts.trySource));
      expect('${reader.asked!.source.url}', 'https://example.org/altro');
      expect(find.text(texts.noNews), findsOneWidget);
      // The saved address was not the one tried.
      expect((await byKey('https://example.org/feed')).lastSuccess, isNull);
    });

    testWidgets('reads only one day of NVD', (tester) async {
      await start(tester);
      await tap(tester, tile('NVD'));
      await tap(tester, find.text(texts.trySource));
      final age = DateTime.now().difference(reader.asked!.from!.time);
      expect(age.inHours, inInclusiveRange(23, 25));
    });

    testWidgets('gives the filters to Google News', (tester) async {
      await filters.save(Filter(name: 'Nexi', keywords: ['nexi']));
      await start(tester);
      await tap(tester, tile('Google News Italia'));
      expect(find.textContaining(texts.googleNotice), findsOneWidget);
      await tap(tester, find.text(texts.trySource));
      expect(reader.asked!.filters.single.name, 'Nexi');
      expect(find.text(texts.noGoogleNews), findsOneWidget);
    });
  });
}
