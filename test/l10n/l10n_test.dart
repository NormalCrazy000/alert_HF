import 'dart:convert';
import 'dart:io';

import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/invalid_data.dart';
import 'package:alert_hf/l10n/app_localizations.dart';
import 'package:alert_hf/l10n/texts.dart';
import 'package:alert_hf/main.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../fake_reader.dart';

void main() {
  /// The texts in the file of [language], without the notes about them.
  Map<String, String> textsOf(String language) => {
    for (final MapEntry(:key, :value) in (jsonDecode(
      File('lib/l10n/app_$language.arb').readAsStringSync(),
    ) as Map<String, Object?>).entries)
      if (!key.startsWith('@')) key: value as String,
  };

  // The generator only warns, and shows English in place of a missing text.
  test('every text is in both languages, with the same values in it', () {
    final english = textsOf('en');
    final italian = textsOf('it');
    expect(italian.keys.toSet(), english.keys.toSet());
    Set<String?> values(String text) => {
      for (final match in RegExp(r'\{(\w+)\}').allMatches(text)) match[1],
    };
    for (final key in english.keys) {
      expect(italian[key]!.trim(), isNotEmpty, reason: key);
      expect(english[key]!.trim(), isNotEmpty, reason: key);
      expect(values(italian[key]!), values(english[key]!), reason: key);
    }
  });

  test('problems are told with their details', () {
    final italian = lookupAppLocalizations(const Locale('it'));
    final english = lookupAppLocalizations(const Locale('en'));
    const wrongName = InvalidDataException(
      InvalidData.nameRepeated,
      detail: 'Nexi',
      filterNumber: 2,
    );
    expect(
      italian.invalidData(wrongName),
      'Filtro 2: Il nome "Nexi" è ripetuto.',
    );
    expect(
      english.invalidData(wrongName),
      'Filter 2: The name "Nexi" is repeated.',
    );
    const down = SourceException(SourceProblem.httpError, '503');
    expect(
      italian.sourceError(down),
      'La fonte ha risposto con l\'errore 503.',
    );
    expect(english.sourceError(down), 'The source answered with error 503.');
  });

  for (final (phone, title) in [
    ([const Locale('it', 'IT')], 'Filtri'),
    ([const Locale('it', 'CH')], 'Filtri'),
    ([const Locale('en', 'GB')], 'Filters'),
    ([const Locale('de', 'DE')], 'Filters'),
    // Only the first language counts: the others are what the user also knows.
    ([const Locale('de', 'DE'), const Locale('it', 'IT')], 'Filters'),
  ]) {
    testWidgets('a phone in $phone shows $title', (tester) async {
      final db = await openAppDatabase(
        databaseFactoryFfiNoIsolate,
        inMemoryDatabasePath,
      );
      addTearDown(db.close);
      tester.platformDispatcher.localesTestValue = phone;
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await tester.pumpWidget(
        AlertHfApp(
          filters: FilterStore(db),
          sources: SourceStore(db),
          reader: FakeReader(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, title), findsOneWidget);

      // The language of the phone can change while the app is open.
      tester.platformDispatcher.localesTestValue = [
        Locale(title == 'Filtri' ? 'en' : 'it'),
      ];
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, title), findsNothing);
    });
  }
}
