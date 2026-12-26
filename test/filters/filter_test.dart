import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/invalid_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('needs at least one of the keywords', () {
    final filter = Filter(name: 'Pagamenti', keywords: ['nexi', 'satispay']);
    expect(filter.matches('Attacco a Satispay'), isTrue);
    expect(filter.matches('Attacco a un ospedale'), isFalse);
  });

  test('an excluded word wins over the keywords', () {
    final filter = Filter(
      name: 'Nexi',
      keywords: ['nexi'],
      excluded: ['calcio'],
    );
    expect(filter.matches('Nexi violata'), isTrue);
    expect(filter.matches('Nexi sponsor del Calcio'), isFalse);
  });

  test('minimum severity drops only news known to be below it', () {
    final filter = Filter(
      name: 'Nexi',
      keywords: ['nexi'],
      minSeverity: Severity.high,
    );
    expect(filter.matches('nexi', severity: Severity.medium), isFalse);
    expect(filter.matches('nexi', severity: Severity.high), isTrue);
    expect(filter.matches('nexi', severity: Severity.critical), isTrue);
    // The source gave no severity: the news passes anyway.
    expect(filter.matches('nexi'), isTrue);
  });

  test('cleans up names and words', () {
    final filter = Filter(
      name: '  Banche   italiane ',
      keywords: [' Nexi ', 'nexi', '', 'data   breach'],
      excluded: ['  '],
    );
    expect(filter.name, 'Banche italiane');
    expect(filter.keywords, ['Nexi', 'data breach']);
    expect(filter.excluded, isEmpty);
  });

  test('rejects a missing name, no keywords, and words of only symbols', () {
    expect(
      () => Filter(name: ' ', keywords: ['nexi']),
      throwsA(isA<InvalidDataException>()),
    );
    expect(
      () => Filter(name: 'A', keywords: [' ']),
      throwsA(isA<InvalidDataException>()),
    );
    expect(
      () => Filter(name: 'A', keywords: ['-']),
      throwsA(isA<InvalidDataException>()),
    );
    expect(
      () => Filter(name: 'A', keywords: ['a'], excluded: ['!']),
      throwsA(isA<InvalidDataException>()),
    );
  });

  test('names differing only by case or accents are the same name', () {
    final upper = Filter(name: 'SOCIETÀ', keywords: ['a']);
    final lower = Filter(name: 'societa', keywords: ['a']);
    expect(upper.nameKey, lower.nameKey);
  });
}
