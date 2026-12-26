import 'dart:convert';

import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// A valid file as a JSON object, for tests to break one thing at a time.
  Map<String, Object?> validFile() => {
    'version': 2,
    'filters': [
      {
        'name': 'Nexi',
        'active': true,
        'keywords': ['nexi'],
        'excluded': <String>[],
        'minSeverity': null,
        'sources': null,
      },
    ],
  };

  /// Reads [json] after encoding it as a file would be.
  List<Filter> decode(Object? json) =>
      decodeFilters(utf8.encode(jsonEncode(json)));

  /// Matches the rejection of a file with a reason containing [reason].
  Matcher rejectedFor(String reason) => throwsA(
    isA<FormatException>().having(
      (e) => e.message,
      'message',
      contains(reason),
    ),
  );

  test('what is exported can be imported again, unchanged', () {
    final filters = [
      Filter(
        name: 'Società',
        active: false,
        keywords: ['nexi', 'data breach'],
        excluded: ['calcio'],
        minSeverity: Severity.critical,
        sources: {'nvd', 'https://example.org/feed'},
      ),
      Filter(name: 'Nessuna', keywords: ['a'], sources: {}),
      Filter(name: 'Ubuntu', keywords: ['ubuntu']),
    ];
    final read = decodeFilters(encodeFilters(filters));
    expect(read.map((f) => f.toJson()), filters.map((f) => f.toJson()));
    expect(read.first.active, isFalse);
    expect(read.first.minSeverity, Severity.critical);
  });

  test('the exported file states its version', () {
    final json = jsonDecode(utf8.decode(encodeFilters([]))) as Map;
    expect(json, {'version': 2, 'filters': <Object?>[]});
  });

  test('reads version 1 files, made before filters had sources', () {
    final file = validFile()..['version'] = 1;
    // There "sources" was not a field yet.
    expect(() => decode(file), rejectedFor('sources'));
    ((file['filters'] as List).single as Map).remove('sources');
    expect(decode(file).single.sources, isNull);
  });

  test('rejects files that are not JSON text', () {
    expect(() => decodeFilters([]), rejectedFor('JSON'));
    expect(() => decodeFilters(utf8.encode('ciao')), rejectedFor('JSON'));
    expect(() => decodeFilters([0xff, 0xfe, 0x00]), rejectedFor('JSON'));
  });

  test('rejects JSON that is not a filter file', () {
    expect(() => decode([]), rejectedFor('filtri'));
    expect(() => decode({'version': 1}), rejectedFor('filters'));
    expect(
      () => decode({...validFile(), 'filters': {}}),
      rejectedFor('filters'),
    );
  });

  test('rejects missing and unknown versions', () {
    expect(
      () => decode(validFile()..remove('version')),
      rejectedFor('version'),
    );
    expect(
      () => decode({...validFile(), 'version': 3}),
      rejectedFor('version'),
    );
    expect(
      () => decode({...validFile(), 'version': '1'}),
      rejectedFor('version'),
    );
  });

  test('rejects wrong, missing and unknown fields, naming the filter', () {
    for (final (field, value) in [
      ('name', 3),
      ('name', ' '),
      ('active', 'yes'),
      ('active', null),
      ('keywords', 'nexi'),
      ('keywords', <String>[]),
      ('keywords', [1]),
      ('excluded', null),
      ('excluded', [null]),
      ('minSeverity', 'enorme'),
      ('minSeverity', 2),
      ('sources', 'nvd'),
      ('sources', [1]),
      ('exclude', ['typo']),
    ]) {
      final file = validFile();
      ((file['filters'] as List).single as Map)[field] = value;
      expect(
        () => decode(file),
        rejectedFor('Filtro 1'),
        reason: '$field: $value',
      );
    }
    expect(
      () => decode({
        ...validFile(),
        'filters': [7],
      }),
      rejectedFor('Filtro 1'),
    );
  });

  test('rejects two filters with the same name', () {
    final file = validFile();
    final filters = file['filters'] as List;
    filters.add({...filters.first as Map<String, Object?>, 'name': 'NEXI'});
    expect(() => decode(file), rejectedFor('NEXI'));
  });

  test('accepts exactly 1 MB and rejects one byte more', () {
    final bytes = utf8.encode(jsonEncode(validFile()));
    // JSON allows trailing spaces: they bring the file to the wanted size.
    List<int> padded(int size) => [
      ...bytes,
      ...List.filled(size - bytes.length, 0x20),
    ];
    expect(decodeFilters(padded(maxFileBytes)), hasLength(1));
    expect(() => decodeFilters(padded(maxFileBytes + 1)), rejectedFor('1 MB'));
  });

  test('stops reading a stream as soon as it passes 1 MB', () async {
    var chunks = 0;
    // An endless file: reading it whole would never finish.
    Stream<List<int>> endless() async* {
      while (true) {
        chunks++;
        yield List.filled(maxFileBytes ~/ 2, 0x20);
      }
    }

    await expectLater(readLimited(endless()), rejectedFor('1 MB'));
    expect(chunks, 3);
  });
}
