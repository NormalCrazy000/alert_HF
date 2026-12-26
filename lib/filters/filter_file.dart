import 'dart:convert';
import 'dart:typed_data';

import '../invalid_data.dart';
import 'filter.dart';

/// The version written in exported files. Version 1, without the sources, can
/// still be read.
const _version = 2;

/// The largest file accepted, 1 MB.
const maxFileBytes = 1024 * 1024;

const _tooLarge = InvalidDataException(InvalidData.fileTooLarge);

/// Returns the content of an export file with [filters].
Uint8List encodeFilters(List<Filter> filters) => utf8.encode(
  const JsonEncoder.withIndent('  ').convert({
    'version': _version,
    'filters': [for (final filter in filters) filter.toJson()],
  }),
);

/// Collects the bytes of [stream], giving up as soon as they pass
/// [maxFileBytes] so that a huge file never fills the memory.
Future<Uint8List> readLimited(Stream<List<int>> stream) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    bytes.add(chunk);
    if (bytes.length > maxFileBytes) throw _tooLarge;
  }
  return bytes.takeBytes();
}

/// Reads the filters in an exported file, checking all of it.
///
/// Throws an [InvalidDataException] at the first thing wrong. Unknown fields
/// are refused too: ignoring a mistyped "excluded" would silently lose part of
/// a filter.
List<Filter> decodeFilters(List<int> bytes) {
  if (bytes.length > maxFileBytes) throw _tooLarge;
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    throw const InvalidDataException(InvalidData.fileNotJson);
  }
  if (json is! Map<String, Object?>) {
    throw const InvalidDataException(InvalidData.fileWithoutFilters);
  }
  final version = json['version'];
  if (version != 1 && version != _version) {
    throw const InvalidDataException(InvalidData.versionUnsupported);
  }
  _refuseUnknownFields(json, const {'version', 'filters'});

  final names = <String>{};
  final filters = <Filter>[];
  for (final (index, item) in _field<List<Object?>>(json, 'filters').indexed) {
    try {
      final filter = _decodeFilter(item, hasSources: version != 1);
      if (!names.add(filter.nameKey)) {
        throw InvalidDataException(
          InvalidData.nameRepeated,
          detail: filter.name,
        );
      }
      filters.add(filter);
    } on InvalidDataException catch (e) {
      throw InvalidDataException(
        e.problem,
        detail: e.detail,
        filterNumber: index + 1,
      );
    }
  }
  return filters;
}

/// Reads one filter of the file. In version 1 files it has no sources and uses
/// them all.
Filter _decodeFilter(Object? json, {required bool hasSources}) {
  if (json is! Map<String, Object?>) {
    throw const InvalidDataException(InvalidData.notAnObject);
  }
  _refuseUnknownFields(json, {
    'name',
    'active',
    'keywords',
    'excluded',
    'minSeverity',
    if (hasSources) 'sources',
  });
  final severity = _field<String?>(json, 'minSeverity');
  if (severity != null && !Severity.values.any((s) => s.name == severity)) {
    throw InvalidDataException(InvalidData.severityUnknown, detail: severity);
  }
  return Filter(
    name: _field(json, 'name'),
    active: _field(json, 'active'),
    keywords: _texts(json, 'keywords'),
    excluded: _texts(json, 'excluded'),
    minSeverity: severity == null ? null : Severity.values.byName(severity),
    sources: json['sources'] == null ? null : _texts(json, 'sources').toSet(),
  );
}

/// Returns the list of texts in the field [name] of [json].
List<String> _texts(Map<String, Object?> json, String name) {
  final list = _field<List<Object?>>(json, name);
  if (list.any((word) => word is! String)) {
    throw InvalidDataException(InvalidData.fieldNotTexts, detail: name);
  }
  return list.cast<String>();
}

/// Returns the field [name] of [json], which must be a [T].
T _field<T>(Map<String, Object?> json, String name) {
  final value = json[name];
  if (value is T) return value;
  throw InvalidDataException(InvalidData.fieldInvalid, detail: name);
}

/// Throws if [json] has a field that is not in [known].
void _refuseUnknownFields(Map<String, Object?> json, Set<String> known) {
  for (final name in json.keys) {
    if (!known.contains(name)) {
      throw InvalidDataException(InvalidData.fieldUnknown, detail: name);
    }
  }
}
