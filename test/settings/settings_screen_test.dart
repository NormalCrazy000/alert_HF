import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/l10n/app_localizations.dart';
import 'package:alert_hf/settings/settings_store.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../fake_reader.dart';
import '../fake_service.dart';
import '../fake_tray.dart';
import '../test_app.dart';

void main() {
  for (final language in ['it', 'en']) {
    group(language, () => _tests(lookupAppLocalizations(Locale(language))));
  }
}

/// Tests the screen on a phone whose language is that of [texts].
void _tests(AppLocalizations texts) {
  late Database db;
  late SettingsStore store;
  late FakeService service;
  late FakeTray tray;

  setUp(() async {
    db = await openAppDatabase(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    store = SettingsStore(db);
    service = FakeService();
    tray = FakeTray()..allowed = false;
  });
  tearDown(() => db.close());

  /// Taps [finder] and waits for the screen to settle.
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// The switch of the row called [title].
  Finder switchOf(String title) => find.descendant(
    of: find.widgetWithText(SwitchListTile, title),
    matching: find.byType(Switch),
  );

  /// Starts the app and opens the settings.
  Future<void> start(WidgetTester tester) async {
    tester.platformDispatcher.localesTestValue = [Locale(texts.localeName)];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.physicalSize = const Size(1500, 3000);
    addTearDown(tester.view.reset);
    final background = testBackground(db, reader: FakeReader());
    await background.init(texts);
    await tester.pumpWidget(testApp(db, background: background, tray: tray));
    await tester.pumpAndSettle();
    await tap(tester, find.text(texts.settings));
  }

  testWidgets('asks for the permissions, then starts the service', (
    tester,
  ) async {
    await start(tester);
    await tap(tester, switchOf(texts.automaticCheck));
    expect(find.text(texts.notificationsQuestion), findsOneWidget);
    await tap(tester, find.text(texts.goOn));
    expect(tray.allowed, isTrue);
    expect(find.text(texts.batteryQuestion), findsOneWidget);
    await tap(tester, find.text(texts.goOn));
    expect(service.unrestricted, isTrue);
    expect(service.isOn, isTrue);
    expect(service.options!.autoRunOnBoot, isTrue);
    expect(await store.isAutomatic(), isTrue);
    expect(find.text(texts.allowed), findsNWidgets(2));

    await tap(tester, switchOf(texts.automaticCheck));
    expect(service.isOn, isFalse);
    expect(await store.isAutomatic(), isFalse);
  });

  testWidgets('works without the permissions, saying what is missing', (
    tester,
  ) async {
    await start(tester);
    await tap(tester, switchOf(texts.automaticCheck));
    await tap(tester, find.text(texts.cancel));
    await tap(tester, find.text(texts.cancel));
    expect(service.isOn, isTrue);
    expect(find.text(texts.notificationsReason), findsOneWidget);
    expect(find.text(texts.batteryReason), findsOneWidget);
  });

  testWidgets('opens the phone settings when it is no use asking', (
    tester,
  ) async {
    tray
      ..allowsWhenAsked = false
      ..asksAgain = true;
    await start(tester);
    // The first refusal is an answer.
    await tap(tester, find.text(texts.allow).first);
    await tap(tester, find.text(texts.goOn));
    expect(tray.openedSettings, 0);

    tray.asksAgain = false;
    await tap(tester, find.text(texts.allow).first);
    await tap(tester, find.text(texts.goOn));
    expect(tray.openedSettings, 1);
  });

  testWidgets('says if Android refuses to start the service', (tester) async {
    tray.allowed = true;
    service
      ..unrestricted = true
      ..canStart = false;
    await start(tester);
    await tap(tester, switchOf(texts.automaticCheck));
    expect(find.text(texts.serviceNotStarted), findsOneWidget);
    expect(
      tester.widget<Switch>(switchOf(texts.automaticCheck)).value,
      isFalse,
    );
  });

  testWidgets('stops the service even if a request gets lost', (tester) async {
    service
      ..isOn = true
      ..lostStops = 1;
    await start(tester);
    await tap(tester, switchOf(texts.automaticCheck));
    expect(service.isOn, isFalse);
    expect(find.text(texts.serviceNotStopped), findsNothing);
  });

  testWidgets('says if the service does not stop', (tester) async {
    service
      ..isOn = true
      ..lostStops = 99;
    await start(tester);
    await tap(tester, switchOf(texts.automaticCheck));
    expect(find.text(texts.serviceNotStopped), findsOneWidget);
    expect(tester.widget<Switch>(switchOf(texts.automaticCheck)).value, isTrue);
  });

  testWidgets('a service stopped by the phone starts with the app', (
    tester,
  ) async {
    await store.setAutomatic(true);
    await start(tester);
    expect(service.isOn, isTrue);
  });

  testWidgets('blocks every link until the user says otherwise', (
    tester,
  ) async {
    await start(tester);
    for (final blocked in [true, false, true]) {
      final row = switchOf(texts.neverOpenLinks);
      expect(tester.widget<Switch>(row).value, blocked);
      expect(await store.blocksLinks(), blocked);
      await tap(tester, row);
    }
  });

  testWidgets('changes the general interval', (tester) async {
    await start(tester);
    await tap(tester, find.text(texts.interval));
    await tester.enterText(find.byType(TextFormField), '59');
    await tap(tester, find.text(texts.save));
    expect(find.text(texts.intervalTooShort(60)), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '600');
    await tap(tester, find.text(texts.save));
    expect(await store.interval(), 600);
    expect(find.text('600'), findsOneWidget);

    // The form of a source says it too.
    await tap(tester, find.text(texts.sources));
    await tap(tester, find.text('CERT-AGID'));
    expect(find.text(texts.intervalHelp(60, 600)), findsOneWidget);
  });

  testWidgets('shows how the last check went', (tester) async {
    await start(tester);
    expect(find.text(texts.noCheckYet), findsOneWidget);

    await store.setLastCheck(DateTime.utc(2026, 12, 20, 12));
    final sources = SourceStore(db);
    await sources.recordError(
      (await sources.all()).first.id!,
      const SourceException(SourceProblem.tooSlow),
    );
    // As when the service ends a check.
    service.send({'asked': false});
    await tester.pumpAndSettle();
    expect(find.textContaining('2026'), findsOneWidget);
    expect(find.text(texts.failingSources(1)), findsOneWidget);

    await store.setOffline(true);
    service.send({'asked': false});
    await tester.pumpAndSettle();
    expect(find.text(texts.noNetwork), findsOneWidget);

    // Only the service tries again by itself.
    service
      ..isOn = true
      ..send({'asked': false});
    await tester.pumpAndSettle();
    expect(find.text(texts.noNetworkWaiting), findsOneWidget);
  });
}
