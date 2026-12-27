import 'dart:convert';

import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/default_filters.dart';
import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_file.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/l10n/app_localizations.dart';
import 'package:alert_hf/main.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../test_app.dart';

/// A picked file that lives in memory.
final class _MemoryFile extends PlatformFile {
  _MemoryFile(this.bytes);

  final List<int> bytes;

  @override
  Stream<Uint8List> readAsByteStream() =>
      Stream.value(Uint8List.fromList(bytes));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A store as slow as a busy phone, to act while it writes.
class _SlowStore extends FilterStore {
  _SlowStore(super.db);

  static const delay = Duration(milliseconds: 200);

  @override
  Future<void> save(Filter filter) async {
    await Future<void>.delayed(delay);
    await super.save(filter);
  }

  @override
  Future<void> delete(int id) async {
    await Future<void>.delayed(delay);
    await super.delete(id);
  }
}

/// Stands in for the file dialogs of Android.
class _FakePicker extends FilePickerPlatform {
  /// What the user picks, or null for a cancelled dialog.
  List<int>? toPick;

  /// The last file saved.
  Uint8List? saved;

  /// The name proposed for the last file saved.
  String? savedName;

  /// Whether the user cancels the save dialog.
  bool cancelSave = false;

  /// What the dialogs throw, if anything.
  Exception? error;

  /// How many times the temporary copies were removed.
  int cleanups = 0;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (error != null) throw error!;
    return toPick == null ? null : _MemoryFile(toPick!);
  }

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (error != null) throw error!;
    if (cancelSave) return null;
    saved = bytes;
    savedName = fileName;
    return Uri.parse('content://test/$fileName');
  }

  @override
  Future<void> clearTemporaryFiles() async => cleanups++;
}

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
  late FilterStore store;
  late _FakePicker picker;

  setUp(() async {
    // Widget tests fake the clock: a database on another isolate would hang.
    db = await openAppDatabase(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    store = FilterStore(db);
    FilePickerPlatform.instance = picker = _FakePicker();
  });
  tearDown(() => db.close());

  /// The app on the test database, with [filters] in place of its store.
  AlertHfApp app({FilterStore? filters}) =>
      testApp(db, key: UniqueKey(), filters: filters ?? store);

  /// Opens the filters: the app starts from the alerts.
  Future<void> openFilters(WidgetTester tester) async {
    await tester.tap(find.text(texts.filters));
    await tester.pumpAndSettle();
  }

  /// Matches the title of the list, not its button at the bottom.
  final list = find.widgetWithText(AppBar, texts.filters);

  /// Starts the app with [filters] already stored.
  Future<void> start(
    WidgetTester tester, [
    List<Filter> filters = const [],
  ]) async {
    tester.platformDispatcher.localesTestValue = [Locale(texts.localeName)];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    for (final filter in filters) {
      await store.save(filter);
    }
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await openFilters(tester);
  }

  /// Taps the widget showing [text] and waits for the screen to settle.
  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  /// Opens the menu of the list and picks [item].
  Future<void> menu(WidgetTester tester, String item) async {
    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pumpAndSettle();
    await tapText(tester, item);
  }

  /// The names of the stored filters.
  Future<List<String>> names() async => [
    for (final filter in await store.all()) filter.name,
  ];

  final nexi = Filter(name: 'Nexi', keywords: ['nexi']);

  testWidgets('creates a filter', (tester) async {
    await start(tester);
    expect(find.text(texts.noFilters), findsOneWidget);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.bySemanticsLabel(texts.name), 'Banche');
    await tester.enterText(
      find.bySemanticsLabel(texts.keywords),
      'nexi\ndata breach\n',
    );
    await tester.enterText(find.bySemanticsLabel(texts.excluded), 'calcio');
    await tapText(tester, texts.anySeverity);
    await tapText(tester, texts.severityHigh);
    await tapText(tester, texts.save);

    expect(find.text('Banche'), findsOneWidget);
    expect((await store.all()).single.toJson(), {
      'name': 'Banche',
      'active': true,
      'keywords': ['nexi', 'data breach'],
      'excluded': ['calcio'],
      'minSeverity': 'high',
      'sources': null,
    });
  });

  testWidgets('explains what is missing or taken', (tester) async {
    await start(tester, [nexi]);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tapText(tester, texts.save);
    expect(find.text(texts.nameMissing), findsOneWidget);
    expect(find.text(texts.keywordMissing), findsOneWidget);

    await tester.enterText(find.bySemanticsLabel(texts.name), 'NEXI');
    await tester.enterText(find.bySemanticsLabel(texts.keywords), 'altro');
    await tapText(tester, texts.save);
    expect(find.text(texts.nameTaken), findsOneWidget);

    await tester.enterText(find.bySemanticsLabel(texts.name), 'Altro');
    await tapText(tester, texts.save);
    expect(await names(), ['Altro', 'Nexi']);
  });

  testWidgets('changes a filter', (tester) async {
    await start(tester, [nexi]);
    await tapText(tester, 'Nexi');
    await tester.enterText(find.bySemanticsLabel(texts.name), 'Nexi SpA');
    await tapText(tester, texts.save);
    expect(find.text('Nexi SpA'), findsOneWidget);
    expect(await names(), ['Nexi SpA']);
  });

  testWidgets('chooses the sources of a filter', (tester) async {
    await start(tester, [nexi]);
    await tapText(tester, 'Nexi');
    // Google News is on, and the filter uses every source.
    expect(find.text(texts.googleNotice), findsOneWidget);

    await tester.ensureVisible(find.text(texts.allSources));
    await tapText(tester, texts.allSources);
    expect(find.text(texts.googleNotice), findsNothing);
    await tapText(tester, texts.save);
    expect(find.text(texts.chooseSource), findsOneWidget);

    await tester.ensureVisible(find.text('CERT-AGID'));
    await tapText(tester, 'CERT-AGID');
    await tapText(tester, texts.save);
    expect((await store.all()).single.sources, {'cert-agid'});
  });

  testWidgets('warns about a filter left without sources', (tester) async {
    await start(tester, [
      Filter(name: 'Nexi', keywords: ['nexi'], sources: {}),
    ]);
    expect(find.text(texts.filterWithoutSources), findsOneWidget);
  });

  testWidgets('switches a filter off from the list', (tester) async {
    await start(tester, [nexi]);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect((await store.all()).single.active, isFalse);
  });

  testWidgets('deletes a filter only after a confirmation', (tester) async {
    await start(tester, [nexi]);
    await tapText(tester, 'Nexi');
    await tester.tap(find.byTooltip(texts.delete));
    await tester.pumpAndSettle();
    await tapText(tester, texts.cancel);
    expect(await names(), ['Nexi']);

    await tester.tap(find.byTooltip(texts.delete));
    await tester.pumpAndSettle();
    await tapText(tester, texts.delete);
    expect(await names(), isEmpty);
    expect(find.text(texts.noFilters), findsOneWidget);
  });

  testWidgets('saving twice in a hurry closes only the form', (tester) async {
    await start(tester, [nexi]);
    await tester.pumpWidget(app(filters: _SlowStore(db)));
    await tester.pumpAndSettle();
    await openFilters(tester);
    await tapText(tester, 'Nexi');
    await tester.tap(find.text(texts.save));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text(texts.save));
    await tester.pumpAndSettle(_SlowStore.delay);
    expect(list, findsOneWidget);
  });

  testWidgets('leaving while it deletes closes only the form', (tester) async {
    await start(tester, [nexi]);
    await tester.pumpWidget(app(filters: _SlowStore(db)));
    await tester.pumpAndSettle();
    await openFilters(tester);
    await tapText(tester, 'Nexi');
    await tester.tap(find.byTooltip(texts.delete));
    await tester.pumpAndSettle();
    await tester.tap(find.text(texts.delete));
    // Long enough to close the dialog, not to end the deletion.
    await tester.pump(const Duration(milliseconds: 20));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pumpAndSettle(_SlowStore.delay);
    expect(list, findsOneWidget);
  });

  testWidgets('exports every filter', (tester) async {
    await start(tester, [nexi]);
    await menu(tester, texts.exportFilters);
    expect(decodeFilters(picker.saved!).single.name, 'Nexi');
    expect(find.text(texts.filtersExported), findsOneWidget);
    // A new name each time: see the comment in the export.
    expect(
      picker.savedName,
      matches('^${texts.exportFileName(r'\d{4}-\d\d-\d\d_\d\d-\d\d')}\$'),
    );
  });

  testWidgets('says when an export fails, not when cancelled', (tester) async {
    await start(tester, [nexi]);
    picker.cancelSave = true;
    await menu(tester, texts.exportFilters);
    expect(find.byType(SnackBar), findsNothing);

    picker.error = PlatformException(code: 'file_picker_error');
    await menu(tester, texts.exportFilters);
    expect(find.text(texts.fileNotSaved), findsOneWidget);
  });

  testWidgets('restores the default filters that are missing', (tester) async {
    await start(tester, [
      Filter(name: 'Banche', keywords: ['la mia']),
    ]);
    await menu(tester, texts.restoreFilters);
    expect(
      find.text(texts.filtersRestored(defaultFilters.length - 1)),
      findsOneWidget,
    );
    expect(find.text('Java'), findsOneWidget);
    final filters = await store.all();
    expect(filters, hasLength(defaultFilters.length));
    expect(filters.singleWhere((f) => f.name == 'Banche').keywords, ['la mia']);
  });

  group('import', () {
    final file = encodeFilters([
      Filter(name: 'Unieuro', keywords: ['unieuro']),
    ]);

    testWidgets('merges', (tester) async {
      picker.toPick = file;
      await start(tester, [nexi]);
      await menu(tester, texts.importFilters);
      await tapText(tester, texts.merge);
      expect(await names(), ['Nexi', 'Unieuro']);
      expect(find.text('Unieuro'), findsOneWidget);
      expect(picker.cleanups, 1);
    });

    testWidgets('replaces everything', (tester) async {
      picker.toPick = file;
      await start(tester, [nexi]);
      await menu(tester, texts.importFilters);
      await tapText(tester, texts.replaceAll);
      expect(await names(), ['Unieuro']);
    });

    testWidgets('names the unknown sources', (tester) async {
      picker.toPick = encodeFilters([
        Filter(
          name: 'Unieuro',
          keywords: ['unieuro'],
          sources: {'nvd', 'https://example.org/feed'},
        ),
      ]);
      await start(tester);
      await menu(tester, texts.importFilters);
      await tapText(tester, texts.merge);
      expect(
        find.text(texts.unknownSources('https://example.org/feed')),
        findsOneWidget,
      );
      expect((await store.all()).single.sources, {'nvd'});
    });

    testWidgets('does nothing when cancelled', (tester) async {
      await start(tester, [nexi]);
      await menu(tester, texts.importFilters);
      expect(find.text(texts.merge), findsNothing);

      picker.toPick = file;
      await menu(tester, texts.importFilters);
      await tapText(tester, texts.cancel);
      expect(await names(), ['Nexi']);
    });

    testWidgets('says when a file cannot be read', (tester) async {
      picker.error = PlatformException(code: 'unknown_path');
      await start(tester, [nexi]);
      await menu(tester, texts.importFilters);
      expect(find.text(texts.fileRefused(texts.fileNotRead)), findsOneWidget);
      expect(await names(), ['Nexi']);
      expect(picker.cleanups, 1);
    });

    testWidgets('explains why a file is refused', (tester) async {
      picker.toPick = utf8.encode('{"version": 9, "filters": []}');
      await start(tester, [nexi]);
      await menu(tester, texts.importFilters);
      expect(
        find.text(texts.fileRefused(texts.versionUnsupported)),
        findsOneWidget,
      );
      expect(find.text(texts.merge), findsNothing);
      expect(await names(), ['Nexi']);
      expect(picker.cleanups, 1);
    });
  });
}
