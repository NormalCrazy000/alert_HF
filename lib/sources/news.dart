import '../filters/filter.dart';

/// A piece of news, the same for every kind of source.
class News {
  /// Creates a piece of news.
  const News({
    required this.id,
    required this.title,
    this.text = '',
    this.link,
    this.date,
    this.severity,
    this.cves = const [],
  });

  /// What tells it apart from the others of its source.
  final String id;

  /// The title, as plain text.
  final String title;

  /// The text, as plain text. It may be empty.
  final String text;

  /// The web page about it, if any.
  final Uri? link;

  /// When it came out, in UTC, or null if the source doesn't say.
  final DateTime? date;

  /// How serious it is, or null if the source doesn't say.
  final Severity? severity;

  /// The CVE codes it is about.
  final List<String> cves;
}

/// Thrown when a source can't be read.
class SourceException implements Exception {
  /// Creates an exception with a [message] for the user.
  const SourceException(this.message);

  /// Why the source can't be read.
  final String message;
}
