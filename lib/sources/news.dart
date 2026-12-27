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
    this.exploited = false,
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

  /// Whether the source says that attackers are already using it.
  final bool exploited;

  /// The CVE codes it is about.
  final List<String> cves;
}

/// Why a source can't be read.
///
/// The names are written in the database: renaming one needs a migration.
enum SourceProblem {
  /// The server didn't answer in time.
  tooSlow,

  /// There is no connection to the server.
  unreachable,

  /// The address, or one it redirects to, is not HTTPS.
  notHttps,

  /// It redirects to an address without a server.
  badRedirect,

  /// It redirects to the site in the detail, which is not one of the source.
  otherSite,

  /// The address is of the local network.
  localNetwork,

  /// It redirects too many times.
  tooManyRedirects,

  /// The server answered with the HTTP code in the detail.
  httpError,

  /// The answer is a file of the type in the detail.
  wrongType,

  /// The answer is over 10 MB.
  tooLarge,

  /// The answer is not what the source should send.
  badFormat,

  /// The answer is XML, but not a feed.
  notFeed,

  /// The parser died, as when the memory is over.
  unreadable,

  /// The answer keeps the parser busy for too long.
  parsingTooSlow,
}

/// Thrown when a source can't be read. It has no words for the user: the
/// screens write them, in the language of the phone.
class SourceException implements Exception {
  /// Creates the exception for this [problem].
  const SourceException(this.problem, [this.detail = '']);

  /// Why the source can't be read.
  final SourceProblem problem;

  /// The code or type it is about, or empty if [problem] needs none.
  final String detail;
}
