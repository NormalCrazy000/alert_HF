import 'dart:convert';

import '../invalid_data.dart';
import 'text_match.dart';

/// How serious a piece of news is, from the least to the most.
///
/// The names are written in the database and in exported files: renaming one
/// needs a migration and a new file version.
enum Severity { low, medium, high, critical }

/// What the user wants to be alerted about.
class Filter {
  /// Creates a filter, tidying up spaces and dropping repeated words.
  ///
  /// Throws an [InvalidDataException] if the name or the keywords are missing or
  /// a word has no letters or digits.
  Filter({
    this.id,
    required String name,
    this.active = true,
    required Iterable<String> keywords,
    Iterable<String> excluded = const [],
    this.minSeverity,
    this.sources,
    this.since,
  }) : name = _tidy(name),
       keywords = _tidyWords(keywords),
       excluded = _tidyWords(excluded) {
    if (this.name.isEmpty) {
      throw const InvalidDataException(InvalidData.nameMissing);
    }
    if (this.keywords.isEmpty) {
      throw const InvalidDataException(InvalidData.keywordMissing);
    }
  }

  /// The database id, or null if the filter was never saved.
  final int? id;

  /// The name, unique among all filters (see [nameKey]).
  final String name;

  /// Whether the filter is in use. [matches] doesn't look at it.
  final bool active;

  /// The words to look for: one is enough.
  final List<String> keywords;

  /// The words that rule a piece of news out, even if a keyword is there.
  final List<String> excluded;

  /// The lowest severity of interest, or null for any.
  final Severity? minSeverity;

  /// The keys of the sources to look in, or null for all of them. It is empty
  /// if the chosen ones are gone: the filter then finds nothing, rather than
  /// spreading to sources the user left out.
  final Set<String>? sources;

  /// When it started to look for what it looks for, in UTC, or null if it was
  /// never saved. News from before was already there.
  final DateTime? since;

  late final _keywordsPattern = wholeWords(keywords);
  late final _excludedPattern = wholeWords(excluded);

  /// The name as compared for uniqueness: "Nexi" and "NEXI" are the same.
  String get nameKey => foldText(name);

  /// Whether to look in the source with this [key].
  bool usesSource(String key) => sources?.contains(key) ?? true;

  /// Whether news with this [text] and [severity] is of interest.
  bool matches(String text, {Severity? severity}) {
    final min = minSeverity;
    // Without a severity from the source the news passes: better one alert too
    // many than a missed one.
    if (min != null && severity != null && severity.index < min.index) {
      return false;
    }
    final folded = foldText(text);
    return _keywordsPattern.hasMatch(folded) &&
        !_excludedPattern.hasMatch(folded);
  }

  /// Whether it finds the same news as [other], active or not.
  bool findsSameAs(Filter other) {
    String search(Filter filter) => jsonEncode(
      filter.toJson()
        ..remove('name')
        ..remove('active'),
    );
    return search(this) == search(other);
  }

  /// The filter as written in exported files. The id only makes sense on this
  /// phone, so it stays out.
  Map<String, Object?> toJson() => {
    'name': name,
    'active': active,
    'keywords': keywords,
    'excluded': excluded,
    'minSeverity': minSeverity?.name,
    'sources': sources?.toList()?..sort(),
  };
}

/// Trims [text] and turns every run of whitespace into one space.
String _tidy(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Tidies up [words], dropping the empty ones and those equal once folded.
List<String> _tidyWords(Iterable<String> words) {
  final byKey = <String, String>{};
  for (final word in words.map(_tidy).where((w) => w.isNotEmpty)) {
    final key = foldText(word);
    // A lone "-" would match almost any news.
    if (!key.contains(RegExp(r'[\p{L}\p{N}]', unicode: true))) {
      throw InvalidDataException(InvalidData.wordWithoutLetters, detail: word);
    }
    byKey.putIfAbsent(key, () => word);
  }
  return List.unmodifiable(byKey.values);
}
