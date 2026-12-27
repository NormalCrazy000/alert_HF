import 'dart:async';

import 'package:alert_hf/alerts/alert.dart';
import 'package:alert_hf/alerts/alert_store.dart';
import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/l10n/app_localizations.dart';
import 'package:alert_hf/settings/settings_store.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../fake_reader.dart';
import '../fake_service.dart';
import '../sample_alerts.dart';
import '../test_app.dart';

void main() {
  // In both languages: a text written in the code would fail in one.
  for (final language in ['it', 'en']) {
    group(language, () => _tests(lookupAppLocalizations(Locale(language))));
  }
}

/// Tests the screens on a phone whose language is that of [texts].
void _tests(AppLocalizations texts) {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late AlertStore store;
  late FakeReader reader;
  late FakeService service;

  /// The pages opened in the browser of the phone.
  final opened = <Object?>[];

  /// Whether the phone has a browser.
  late bool hasBrowser;

  setUp(() async {
    db = await openAppDatabase(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    store = AlertStore(db);
    reader = FakeReader()..time = DateTime.now().toUtc();
    service = FakeService();
    opened.clear();
    hasBrowser = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          (call) async {
            expect(call.method, 'launch');
            // Never a page inside the app.
            expect(call.arguments['useWebView'], isFalse);
            if (hasBrowser) opened.add(call.arguments['url']);
            return hasBrowser;
          },
        );
  });
  tearDown(() => db.close());

  /// Taps [finder] and waits for the screen to settle.
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Starts the app, whose first section is the alerts.
  Future<void> start(
    WidgetTester tester, {
    Stream<int?>? taps,
    bool online = true,
  }) async {
    tester.platformDispatcher.localesTestValue = [Locale(texts.localeName)];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.physicalSize = const Size(1500, 4000);
    addTearDown(tester.view.reset);
    final background = testBackground(db, reader: reader, online: online);
    await background.init(texts);
    await tester.pumpWidget(testApp(db, background: background, taps: taps));
    await tester.pumpAndSettle();
  }

  testWidgets('lists the alerts and searches them', (tester) async {
    await addAlerts(db, [
      const News(id: '1', title: 'Falla in Nexi', text: 'Il testo'),
      const News(id: '2', title: 'Ubuntu'),
    ], filter: 'Nomi');
    await start(tester);
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(find.text('Il testo'), findsOneWidget);
    expect(
      find.textContaining('${texts.stateNew} · Nomi · CERT-AGID'),
      findsNWidgets(2),
    );

    await tester.enterText(find.byType(TextField), 'nexi');
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'assente');
    await tester.pumpAndSettle();
    expect(find.text(texts.noMatchingAlerts), findsOneWidget);
  });

  testWidgets('selects by state, filter and source', (tester) async {
    await addAlerts(db, [const News(id: '1', title: 'Uno')], filter: 'A');
    await addAlerts(
      db,
      [const News(id: '2', title: 'Due')],
      filter: 'B',
      source: 'ubuntu',
    );
    await store.setState(
      (await store.list(filter: 'B')).single,
      AlertState.seen,
    );
    await start(tester);
    for (final (menu, choice, left) in [
      (texts.allStates, texts.stateSeen, 'Due'),
      (texts.allFilters, 'A', 'Uno'),
      (texts.allSources, 'Ubuntu Security Notices', 'Due'),
    ]) {
      await tap(tester, find.text(menu));
      // The menu opens over the button, which has the same words.
      await tap(tester, find.text(choice).last);
      expect(find.byType(ListTile), findsOneWidget, reason: menu);
      expect(find.text(left), findsOneWidget);
      await tap(tester, find.text(choice).first);
      await tap(tester, find.text(menu).last);
      expect(find.byType(ListTile), findsNWidgets(2));
    }
  });

  group('checking now', () {
    testWidgets('without service shows what it finds', (tester) async {
      await FilterStore(db).save(Filter(name: 'Nexi', keywords: ['nexi']));
      await start(tester);
      expect(find.text(texts.noAlerts), findsOneWidget);
      reader.newsOf['cert-agid'] = [
        News(id: '1', title: 'Nexi', date: DateTime.utc(2100)),
      ];
      await tap(tester, find.text(texts.checkNow));
      expect(find.byType(ListTile), findsOneWidget);
      expect(find.text(texts.checkDone(1, 0)), findsOneWidget);
      // The user has them in front: the service must not tell them later.
      expect(await store.pending(), isEmpty);
    });

    testWidgets('says what went wrong', (tester) async {
      await FilterStore(db)
          .save(Filter(name: 'Nexi', keywords: ['nexi'], sources: {'nvd'}));
      reader.error = const SourceException(SourceProblem.httpError, '503');
      await start(tester);
      await tap(tester, find.text(texts.checkNow));
      expect(
        find.text('${texts.checkDone(0, 0)} ${texts.failingSources(1)}'),
        findsOneWidget,
      );
    });

    testWidgets('says that there is no network', (tester) async {
      await FilterStore(db).save(Filter(name: 'Nexi', keywords: ['nexi']));
      await start(tester, online: false);
      await tap(tester, find.text(texts.checkNow));
      expect(find.text(texts.noNetwork), findsOneWidget);
    });

    testWidgets('says that no filter is active', (tester) async {
      await start(tester);
      await tap(tester, find.text(texts.checkNow));
      expect(find.text(texts.nothingToCheck), findsOneWidget);
    });

    testWidgets('leaves it to the service, if it is on', (tester) async {
      await FilterStore(db).save(Filter(name: 'Nexi', keywords: ['nexi']));
      service.isOn = true;
      await start(tester);
      await tester.tap(find.text(texts.checkNow));
      await tester.pump();
      expect(service.received, ['check']);
      expect(find.text(texts.checking), findsOneWidget);

      // A check of the schedule is not the answer.
      const result = (offline: false, checked: 2, failed: 0, found: 3);
      Map<String, Object> message({required bool asked}) => {
        'asked': asked,
        'offline': result.offline,
        'checked': result.checked,
        'failed': result.failed,
        'found': result.found,
        'changed': 1,
      };
      service.send(message(asked: false));
      await tester.pump();
      expect(find.text(texts.checking), findsOneWidget);
      service.send(message(asked: true));
      await tester.pumpAndSettle();
      expect(find.text(texts.checkDone(3, 1)), findsOneWidget);
      // The app itself read nothing.
      expect(reader.asked, isNull);
    });

    testWidgets('gives up if the service never answers', (tester) async {
      service.isOn = true;
      await start(tester);
      await tester.tap(find.text(texts.checkNow));
      await tester.pump(const Duration(minutes: 9));
      expect(find.text(texts.checking), findsOneWidget);
      await tester.pump(const Duration(minutes: 2));
      await tester.pump();
      expect(find.text(texts.unexpectedError), findsOneWidget);
      expect(find.text(texts.checkNow), findsOneWidget);
    });

    testWidgets('checks by itself if the service dies', (tester) async {
      await FilterStore(db).save(Filter(name: 'Nexi', keywords: ['nexi']));
      service.isOn = true;
      await start(tester);
      await tester.tap(find.text(texts.checkNow));
      await tester.pump();
      service.isOn = false;
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(reader.asked, isNotNull);
      expect(find.text(texts.checkDone(0, 0)), findsOneWidget);
    });
  });

  group('an alert', () {
    /// Adds an alert that said other things before, and opens it.
    Future<void> open(
      WidgetTester tester, {
      String link = 'https://cert-agid.gov.it/x',
      String source = 'cert-agid',
      bool blocksLinks = false,
    }) async {
      await SettingsStore(db).setBlocksLinks(blocksLinks);
      await addAlerts(db, [
        const News(id: '1', title: 'Nexi', text: 'Vecchio'),
      ], source: source);
      await addAlerts(db, [
        News(
          id: '1',
          title: 'Nexi',
          text: 'Recente',
          link: Uri.parse(link),
          severity: Severity.high,
          exploited: true,
        ),
      ], source: source);
      await start(tester);
      await tap(tester, find.text('Nexi'));
    }

    testWidgets('shows what changed, before and after', (tester) async {
      await open(tester);
      expect(find.text(texts.before('Vecchio')), findsOneWidget);
      expect(find.text(texts.after('Recente')), findsOneWidget);
      expect(find.text(texts.before(texts.unknownSeverity)), findsOneWidget);
      expect(find.text(texts.after(texts.severityHigh)), findsOneWidget);
      expect(find.text(texts.before(texts.no)), findsOneWidget);
      expect(find.text(texts.after(texts.yes)), findsOneWidget);
      // The title is the same.
      expect(find.text(texts.newsTitle), findsNothing);
    });

    testWidgets('has the buttons before its many CVEs', (tester) async {
      await addAlerts(db, [
        News(
          id: '1',
          title: 'Nexi',
          cves: [for (var i = 1000; i < 1300; i++) 'CVE-2026-$i'],
        ),
      ]);
      await start(tester);
      await tap(tester, find.text('Nexi'));
      expect(
        tester.getTopLeft(find.text(texts.mute)).dy,
        lessThan(tester.getTopLeft(find.textContaining('CVE-2026-1299')).dy),
      );
    });

    testWidgets('is marked and muted', (tester) async {
      await open(tester);
      Future<Alert> stored() async => (await store.list()).single;
      await tap(tester, find.widgetWithText(FilledButton, texts.markSeen));
      expect((await stored()).state, AlertState.seen);
      await tap(tester, find.widgetWithText(FilledButton, texts.markResolved));
      expect((await stored()).state, AlertState.resolved);
      await tap(tester, find.text(texts.mute));
      expect((await stored()).muted, isTrue);
      await tap(tester, find.text(texts.unmute));
      expect((await stored()).muted, isFalse);
      await tap(tester, find.byType(BackButton));
      expect(find.textContaining(texts.stateResolved), findsOneWidget);
    });

    testWidgets('shows a change found while it is open', (tester) async {
      await open(tester);
      await addAlerts(db, [const News(id: '1', title: 'Nexi', text: 'Oggi')]);
      service.send({'asked': false});
      await tester.pumpAndSettle();
      expect(find.text(texts.after('Oggi')), findsOneWidget);
    });

    testWidgets('is not marked for a change the user has not seen', (
      tester,
    ) async {
      await open(tester);
      await addAlerts(db, [const News(id: '1', title: 'Nexi', text: 'Oggi')]);
      await tap(tester, find.widgetWithText(FilledButton, texts.markSeen));
      final alert = (await store.list()).single;
      expect((alert.state, alert.notice), (AlertState.unseen, Notice.found));
      // Now it shows it: the next tap counts.
      expect(find.text(texts.after('Oggi')), findsOneWidget);
      await tap(tester, find.widgetWithText(FilledButton, texts.markSeen));
      expect((await store.list()).single.state, AlertState.seen);
    });

    testWidgets('opens its link only after a confirmation', (tester) async {
      await open(tester, link: 'https://a.it@evil.example/x');
      await tap(tester, find.text(texts.openLink));
      // The real site, not what the address pretends to be.
      expect(find.text(texts.openQuestion('evil.example')), findsOneWidget);
      expect(find.text(texts.otherSite), findsOneWidget);
      await tap(tester, find.text(texts.cancel));
      expect(opened, isEmpty);
      await tap(tester, find.text(texts.openLink));
      await tap(tester, find.text(texts.open));
      expect(opened, ['https://a.it@evil.example/x']);
    });

    testWidgets('warns of another site even if its name is endless', (
      tester,
    ) async {
      final host = '${'abcdefghi.' * 24}example';
      await open(tester, link: 'https://$host/x');
      tester.view
        ..physicalSize = const Size(320, 480)
        ..devicePixelRatio = 1;
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(texts.openLink), 100);
      await tap(tester, find.text(texts.openLink));
      expect(find.text(texts.openQuestion(host)), findsOneWidget);
      // Whole and on the screen, without scrolling.
      final warning = find.text(texts.otherSite);
      expect(warning.hitTestable(), findsOneWidget);
      expect(tester.getSize(warning).height, greaterThan(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('opens the links of its source without warnings', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, find.text(texts.openLink));
      expect(find.text(texts.openQuestion('cert-agid.gov.it')), findsOneWidget);
      expect(find.text(texts.otherSite), findsNothing);
      expect(find.text(texts.throughGoogle), findsNothing);
    });

    testWidgets('says that Google News leads elsewhere', (tester) async {
      await open(
        tester,
        link: 'https://news.google.com/rss/articles/x',
        source: 'google-news',
      );
      await tap(tester, find.text(texts.openLink));
      expect(find.text(texts.throughGoogle), findsOneWidget);
      expect(find.text(texts.otherSite), findsNothing);
    });

    for (final (blocks, allows) in [
      (true, true),
      (true, false),
      (false, false),
      (false, true),
    ]) {
      testWidgets('with never open $blocks and source allowed $allows '
          '${!blocks && allows ? 'opens' : 'blocks'} the link', (tester) async {
        await db.update('sources', {'allow_links': allows ? 1 : 0});
        await open(tester, blocksLinks: blocks);
        const site = 'cert-agid.gov.it';
        Matcher shown(bool isShown) => isShown ? findsOneWidget : findsNothing;
        expect(find.text(texts.openLink), shown(!blocks && allows));
        expect(find.text(texts.linkBlockedByApp(site)), shown(blocks));
        expect(
          find.text(texts.linkBlockedBySource(site)),
          shown(!blocks && !allows),
        );
      });
    }

    testWidgets('has its link blocked at first', (tester) async {
      await addAlerts(db, [
        News(id: '1', title: 'Nexi', link: Uri.parse('https://a.it/x')),
      ]);
      await start(tester);
      await tap(tester, find.text('Nexi'));
      expect(find.text(texts.linkBlockedByApp('a.it')), findsOneWidget);
      expect(find.text(texts.openLink), findsNothing);
    });

    testWidgets('has its link blocked if its source is gone', (tester) async {
      await db.update('sources', {
        'default_active': null,
      }, where: "key = 'cert-agid'");
      await open(tester);
      final sources = SourceStore(db);
      await sources.delete(
        (await sources.all()).singleWhere((s) => s.key == 'cert-agid'),
      );
      service.send({'asked': false});
      await tester.pumpAndSettle();
      expect(
        find.text(texts.linkBlockedWithoutSource('cert-agid.gov.it')),
        findsOneWidget,
      );
      expect(find.text(texts.openLink), findsNothing);
    });

    testWidgets('does not open a link to a file', (tester) async {
      await open(tester, link: 'https://cert-agid.gov.it/x.APK');
      expect(find.text(texts.openLink), findsNothing);
      expect(find.text(texts.linkIsFile), findsOneWidget);
    });

    testWidgets('without a link says nothing of it', (tester) async {
      await addAlerts(db, [const News(id: '1', title: 'Nexi')]);
      await start(tester);
      await tap(tester, find.text('Nexi'));
      expect(find.text(texts.linkBlockedByApp('')), findsNothing);
      expect(find.text(texts.linkNotSafe), findsNothing);
    });

    testWidgets('says if there is no browser', (tester) async {
      hasBrowser = false;
      await open(tester);
      await tap(tester, find.text(texts.openLink));
      await tap(tester, find.text(texts.open));
      expect(find.text(texts.linkNotOpened), findsOneWidget);
    });

    testWidgets('does not open a link without HTTPS', (tester) async {
      await open(tester, link: 'http://a.it/x');
      expect(find.text(texts.openLink), findsNothing);
      expect(find.text(texts.linkNotSafe), findsOneWidget);
    });

    testWidgets('opened twice shows below what was done above', (tester) async {
      await addAlerts(db, [const News(id: '1', title: 'Nexi', text: 'Tutto')]);
      final taps = StreamController<int?>();
      addTearDown(taps.close);
      await start(tester, taps: taps.stream);
      await tap(tester, find.text('Nexi'));
      taps.add((await store.list()).single.id);
      await tester.pumpAndSettle();
      await tap(tester, find.text(texts.mute));
      await tap(tester, find.byType(BackButton));
      expect(find.widgetWithText(AppBar, texts.alert), findsOneWidget);
      expect(find.text(texts.unmute), findsOneWidget);
    });

    testWidgets('opens from its notification', (tester) async {
      await addAlerts(db, [const News(id: '1', title: 'Nexi', text: 'Tutto')]);
      final taps = StreamController<int?>()
        ..add((await store.list()).single.id);
      addTearDown(taps.close);
      await start(tester, taps: taps.stream);
      expect(find.widgetWithText(AppBar, texts.alert), findsOneWidget);

      // The list below shows at once what the user did.
      await tap(tester, find.widgetWithText(FilledButton, texts.markResolved));
      await tap(tester, find.byType(BackButton));
      expect(find.textContaining(texts.stateResolved), findsOneWidget);
      taps.add((await store.list()).single.id);
      await tester.pumpAndSettle();

      // The one of a summary goes back to the list.
      taps.add(null);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, texts.alerts), findsOneWidget);

      taps.add(99);
      await tester.pumpAndSettle();
      expect(find.text(texts.alertGone), findsOneWidget);
    });
  });
}
