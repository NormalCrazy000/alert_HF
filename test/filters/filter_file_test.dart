import 'dart:convert';

import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_file.dart';
import 'package:alert_hf/invalid_data.dart';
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

  /// Matches the rejection of a file for this [problem], with this [detail], in
  /// this [filter] of the file.
  Matcher rejectedFor(InvalidData problem, {String detail = '', int? filter}) =>
      throwsA(
        isA<InvalidDataException>()
            .having((e) => e.problem, 'problem', problem)
            .having((e) => e.detail, 'detail', detail)
            .having((e) => e.filterNumber, 'filterNumber', filter),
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
    expect(
      () => decode(file),
      rejectedFor(InvalidData.fieldUnknown, detail: 'sources', filter: 1),
    );
    ((file['filters'] as List).single as Map).remove('sources');
    expect(decode(file).single.sources, isNull);
  });

  test('rejects files that are not JSON text', () {
    expect(() => decodeFilters([]), rejectedFor(InvalidData.fileNotJson));
    expect(
      () => decodeFilters(utf8.encode('ciao')),
      rejectedFor(InvalidData.fileNotJson),
    );
    expect(
      () => decodeFilters([0xff, 0xfe, 0x00]),
      rejectedFor(InvalidData.fileNotJson),
    );
  });

  test('rejects JSON that is not a filter file', () {
    expect(() => decode([]), rejectedFor(InvalidData.fileWithoutFilters));
    expect(
      () => decode({'version': 1}),
      rejectedFor(InvalidData.fieldInvalid, detail: 'filters'),
    );
    expect(
      () => decode({...validFile(), 'filters': {}}),
      rejectedFor(InvalidData.fieldInvalid, detail: 'filters'),
    );
  });

  test('rejects missing and unknown versions', () {
    expect(
      () => decode(validFile()..remove('version')),
      rejectedFor(InvalidData.versionUnsupported),
    );
    expect(
      () => decode({...validFile(), 'version': 3}),
      rejectedFor(InvalidData.versionUnsupported),
    );
    expect(
      () => decode({...validFile(), 'version': '1'}),
      rejectedFor(InvalidData.versionUnsupported),
    );
  });

  test('rejects wrong, missing and unknown fields, naming the filter', () {
    for (final (field, value, problem, detail) in [
      ('name', 3, InvalidData.fieldInvalid, 'name'),
      ('name', ' ', InvalidData.nameMissing, ''),
      ('active', 'yes', InvalidData.fieldInvalid, 'active'),
      ('active', null, InvalidData.fieldInvalid, 'active'),
      ('keywords', 'nexi', InvalidData.fieldInvalid, 'keywords'),
      ('keywords', <String>[], InvalidData.keywordMissing, ''),
      ('keywords', ['-'], InvalidData.wordWithoutLetters, '-'),
      ('keywords', [1], InvalidData.fieldNotTexts, 'keywords'),
      ('excluded', null, InvalidData.fieldInvalid, 'excluded'),
      ('excluded', [null], InvalidData.fieldNotTexts, 'excluded'),
      ('minSeverity', 'enorme', InvalidData.severityUnknown, 'enorme'),
      ('minSeverity', 2, InvalidData.fieldInvalid, 'minSeverity'),
      ('sources', 'nvd', InvalidData.fieldInvalid, 'sources'),
      ('sources', [1], InvalidData.fieldNotTexts, 'sources'),
      ('exclude', ['typo'], InvalidData.fieldUnknown, 'exclude'),
    ]) {
      final file = validFile();
      ((file['filters'] as List).single as Map)[field] = value;
      expect(
        () => decode(file),
        rejectedFor(problem, detail: detail, filter: 1),
        reason: '$field: $value',
      );
    }
    expect(
      () => decode({
        ...validFile(),
        'filters': [7],
      }),
      rejectedFor(InvalidData.notAnObject, filter: 1),
    );
  });

  test('rejects two filters with the same name', () {
    final file = validFile();
    final filters = file['filters'] as List;
    filters.add({...filters.first as Map<String, Object?>, 'name': 'NEXI'});
    expect(
      () => decode(file),
      rejectedFor(InvalidData.nameRepeated, detail: 'NEXI', filter: 2),
    );
  });

  test('accepts exactly 1 MB and rejects one byte more', () {
    final bytes = utf8.encode(jsonEncode(validFile()));
    // JSON allows trailing spaces: they bring the file to the wanted size.
    List<int> padded(int size) => [
      ...bytes,
      ...List.filled(size - bytes.length, 0x20),
    ];
    expect(decodeFilters(padded(maxFileBytes)), hasLength(1));
    expect(
      () => decodeFilters(padded(maxFileBytes + 1)),
      rejectedFor(InvalidData.fileTooLarge),
    );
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

    await expectLater(
      readLimited(endless()),
      rejectedFor(InvalidData.fileTooLarge),
    );
    expect(chunks, 3);
  });
}
