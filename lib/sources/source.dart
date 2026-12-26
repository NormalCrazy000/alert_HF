/// How the answers of a source are asked for and read.
///
/// The names are written in the database: renaming one needs a migration.
enum SourceKind {
  /// RSS, Atom or RDF.
  feed,

  /// The known exploited vulnerabilities of CISA.
  kev,

  /// The CVE list of NVD.
  nvd,

  /// The breaches of Have I Been Pwned.
  hibp,

  /// The search of Google News.
  googleNews,
}

/// How often a source is checked unless it has its own interval, in seconds.
const defaultInterval = 300;

/// The shortest interval allowed, in seconds.
const minInterval = 60;

/// A place where news comes from.
class Source {
  /// Creates a source from data already checked.
  const Source({
    this.id,
    required this.key,
    required this.name,
    required this.kind,
    required this.url,
    this.active = true,
    this.interval,
    this.isDefault = false,
    this.lastSuccess,
    this.error,
  });

  /// Creates a feed added by the user.
  ///
  /// Throws a [FormatException], with a message for the user, if the name is
  /// missing, [url] is not a whole HTTPS address or [interval] is too short.
  factory Source.custom({
    int? id,
    required String name,
    required String url,
    bool active = true,
    int? interval,
  }) {
    if (name.trim().isEmpty) {
      throw const FormatException('Il nome è obbligatorio.');
    }
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !uri.isScheme('https') ||
        uri.host.isEmpty ||
        // A space or another character that no server name has.
        uri.host.contains('%') ||
        uri.userInfo.isNotEmpty) {
      throw const FormatException(
        'Serve un indirizzo completo che inizia con https://',
      );
    }
    if (interval != null && interval < minInterval) {
      throw const FormatException('Il minimo è $minInterval secondi.');
    }
    return Source(
      id: id,
      key: '$uri',
      name: name.trim(),
      kind: SourceKind.feed,
      url: uri,
      active: active,
      interval: interval,
    );
  }

  /// The database id, or null if the source was never saved.
  final int? id;

  /// What names the source in exported filters, on any phone: a fixed word for
  /// the default ones, the address for the others.
  final String key;

  /// The name shown to the user.
  final String name;

  /// How to read it.
  final SourceKind kind;

  /// Where to read it.
  final Uri url;

  /// Whether it is in use.
  final bool active;

  /// How often to check it, in seconds, or null for [defaultInterval].
  final int? interval;

  /// Whether it came with the app: such a source can't be deleted.
  final bool isDefault;

  /// When it was last read without errors, in UTC.
  final DateTime? lastSuccess;

  /// Why the last reading failed, or null if it didn't.
  final String? error;
}
