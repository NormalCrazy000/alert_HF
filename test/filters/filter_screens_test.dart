import 'dart:convert';

import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_file.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/main.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../fake_reader.dart';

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
  AlertHfApp app({FilterStore? filters}) => AlertHfApp(
    key: UniqueKey(),
    filters: filters ?? store,
    sources: SourceStore(db),
    reader: FakeReader(),
  );

  /// Matches the title of the list, not its button at the bottom.
  final list = find.widgetWithText(AppBar, 'Filtri');

  /// Starts the app with [filters] already stored.
  Future<void> start(
    WidgetTester tester, [
    List<Filter> filters = const [],
  ]) async {
    for (final filter in filters) {
      await store.save(filter);
    }
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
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
    expect(find.textContaining('Nessun filtro'), findsOneWidget);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.bySemanticsLabel('Nome'), 'Banche');
    await tester.enterText(
      find.bySemanticsLabel('Parole da cercare'),
      'nexi\ndata breach\n',
    );
    await tester.enterText(
      find.bySemanticsLabel('Parole da escludere'),
      'calcio',
    );
    await tapText(tester, 'Qualsiasi');
    await tapText(tester, 'Alta');
    await tapText(tester, 'Salva');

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
    await tapText(tester, 'Salva');
    expect(find.text('Il nome è obbligatorio.'), findsOneWidget);
    expect(find.text('Serve almeno una parola da cercare.'), findsOneWidget);

    await tester.enterText(find.bySemanticsLabel('Nome'), 'NEXI');
    await tester.enterText(find.bySemanticsLabel('Parole da cercare'), 'altro');
    await tapText(tester, 'Salva');
    expect(find.text('Esiste già un filtro con questo nome.'), findsOneWidget);

    await tester.enterText(find.bySemanticsLabel('Nome'), 'Altro');
    await tapText(tester, 'Salva');
    expect(await names(), ['Altro', 'Nexi']);
  });

  testWidgets('changes a filter', (tester) async {
    await start(tester, [nexi]);
    await tapText(tester, 'Nexi');
    await tester.enterText(find.bySemanticsLabel('Nome'), 'Nexi SpA');
    await tapText(tester, 'Salva');
    expect(find.text('Nexi SpA'), findsOneWidget);
    expect(await names(), ['Nexi SpA']);
  });

  testWidgets('chooses the sources of a filter', (tester) async {
    await start(tester, [nexi]);
    await tapText(tester, 'Nexi');
    // Google News is on, and the filter uses every source.
    expect(find.textContaining('inviate a Google'), findsOneWidget);

    await tester.ensureVisible(find.text('Tutte le fonti'));
    await tapText(tester, 'Tutte le fonti');
    expect(find.textContaining('inviate a Google'), findsNothing);
    await tapText(tester, 'Salva');
    expect(find.text('Scegli almeno una fonte.'), findsOneWidget);

    await tester.ensureVisible(find.text('CERT-AGID'));
    await tapText(tester, 'CERT-AGID');
    await tapText(tester, 'Salva');
    expect((await store.all()).single.sources, {'cert-agid'});
  });

  testWidgets('warns about a filter left without sources', (tester) async {
    await start(tester, [
      Filter(name: 'Nexi', keywords: ['nexi'], sources: {}),
    ]);
    expect(find.textContaining('Nessuna fonte'), findsOneWidget);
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
    await tester.tap(find.byTooltip('Elimina'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Annulla');
    expect(await names(), ['Nexi']);

    await tester.tap(find.byTooltip('Elimina'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Elimina');
    expect(await names(), isEmpty);
    expect(find.textContaining('Nessun filtro'), findsOneWidget);
  });

  testWidgets('saving twice in a hurry closes only the form', (tester) async {
    await start(tester, [nexi]);
    await tester.pumpWidget(app(filters: _SlowStore(db)));
    await tester.pumpAndSettle();
    await tapText(tester, 'Nexi');
    await tester.tap(find.text('Salva'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle(_SlowStore.delay);
    expect(list, findsOneWidget);
  });

  testWidgets('leaving while it deletes closes only the form', (tester) async {
    await start(tester, [nexi]);
    await tester.pumpWidget(app(filters: _SlowStore(db)));
    await tester.pumpAndSettle();
    await tapText(tester, 'Nexi');
    await tester.tap(find.byTooltip('Elimina'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elimina'));
    // Long enough to close the dialog, not to end the deletion.
    await tester.pump(const Duration(milliseconds: 20));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pumpAndSettle(_SlowStore.delay);
    expect(list, findsOneWidget);
  });

  testWidgets('exports every filter', (tester) async {
    await start(tester, [nexi]);
    await menu(tester, 'Esporta');
    expect(decodeFilters(picker.saved!).single.name, 'Nexi');
    expect(find.text('Filtri esportati.'), findsOneWidget);
    // A new name each time: see the comment in the export.
    expect(
      picker.savedName,
      matches(r'^alert-hf-filtri-\d{4}-\d\d-\d\d_\d\d-\d\d\.json$'),
    );
  });

  testWidgets('says when an export fails, not when cancelled', (tester) async {
    await start(tester, [nexi]);
    picker.cancelSave = true;
    await menu(tester, 'Esporta');
    expect(find.byType(SnackBar), findsNothing);

    picker.error = PlatformException(code: 'file_picker_error');
    await menu(tester, 'Esporta');
    expect(find.text('Impossibile salvare il file.'), findsOneWidget);
  });

  group('import', () {
    final file = encodeFilters([
      Filter(name: 'Unieuro', keywords: ['unieuro']),
    ]);

    testWidgets('merges', (tester) async {
      picker.toPick = file;
      await start(tester, [nexi]);
      await menu(tester, 'Importa');
      await tapText(tester, 'Unisci');
      expect(await names(), ['Nexi', 'Unieuro']);
      expect(find.text('Unieuro'), findsOneWidget);
      expect(picker.cleanups, 1);
    });

    testWidgets('replaces everything', (tester) async {
      picker.toPick = file;
      await start(tester, [nexi]);
      await menu(tester, 'Importa');
      await tapText(tester, 'Sostituisci tutto');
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
      await menu(tester, 'Importa');
      await tapText(tester, 'Unisci');
      expect(find.textContaining('https://example.org/feed'), findsOneWidget);
      expect((await store.all()).single.sources, {'nvd'});
    });

    testWidgets('does nothing when cancelled', (tester) async {
      await start(tester, [nexi]);
      await menu(tester, 'Importa');
      expect(find.text('Unisci'), findsNothing);

      picker.toPick = file;
      await menu(tester, 'Importa');
      await tapText(tester, 'Annulla');
      expect(await names(), ['Nexi']);
    });

    testWidgets('says when a file cannot be read', (tester) async {
      picker.error = PlatformException(code: 'unknown_path');
      await start(tester, [nexi]);
      await menu(tester, 'Importa');
      expect(
        find.textContaining('Impossibile leggere il file.'),
        findsOneWidget,
      );
      expect(await names(), ['Nexi']);
      expect(picker.cleanups, 1);
    });

    testWidgets('explains why a file is refused', (tester) async {
      picker.toPick = utf8.encode('{"version": 9, "filters": []}');
      await start(tester, [nexi]);
      await menu(tester, 'Importa');
      expect(find.textContaining('versione non supportata'), findsOneWidget);
      expect(find.text('Unisci'), findsNothing);
      expect(await names(), ['Nexi']);
      expect(picker.cleanups, 1);
    });
  });
}
