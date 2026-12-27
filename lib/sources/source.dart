import '../invalid_data.dart';
import 'news.dart';
import 'source_reader.dart';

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

  /// The vulnerabilities of libraries in the GitHub Advisory Database.
  githubAdvisories,
}

/// How often a source is checked unless it has its own interval, in seconds. The
/// user can change it in the settings.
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
    this.allowsLinks = false,
    this.lastSuccess,
    this.error,
    this.since,
    this.lastCheck,
    this.checkpoint,
  });

  /// Creates a feed added by the user.
  ///
  /// Throws an [InvalidDataException] if the name is missing, [url] is not a
  /// whole HTTPS address or [interval] is too short.
  factory Source.custom({
    int? id,
    required String name,
    required String url,
    bool active = true,
    int? interval,
    bool allowsLinks = false,
  }) {
    if (name.trim().isEmpty) {
      throw const InvalidDataException(InvalidData.nameMissing);
    }
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !uri.isScheme('https') ||
        uri.host.isEmpty ||
        // A space or another character that no server name has.
        uri.host.contains('%') ||
        uri.userInfo.isNotEmpty) {
      throw const InvalidDataException(InvalidData.addressInvalid);
    }
    if (interval != null && interval < minInterval) {
      throw const InvalidDataException(InvalidData.intervalTooShort);
    }
    return Source(
      id: id,
      key: '$uri',
      name: name.trim(),
      kind: SourceKind.feed,
      url: uri,
      active: active,
      interval: interval,
      allowsLinks: allowsLinks,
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

  /// How often to check it, in seconds, or null for the general one.
  final int? interval;

  /// Whether it came with the app: such a source can't be deleted.
  final bool isDefault;

  /// Whether the links of its news can be opened, if the settings don't block
  /// them all.
  final bool allowsLinks;

  /// When it was last read without errors, in UTC.
  final DateTime? lastSuccess;

  /// Why the last reading failed, or null if it didn't.
  final SourceException? error;

  /// When it started to be used, in UTC, or null if it was never saved. News
  /// from before was already there.
  final DateTime? since;

  /// When the last check of the app started, failed ones included, in UTC.
  final DateTime? lastCheck;

  /// Where the next check continues from, or null to read it all.
  final Checkpoint? checkpoint;

  /// How often it is checked, given the [general] interval in seconds.
  Duration every(int general) => Duration(seconds: interval ?? general);

  /// Whether at the time [now] it has to be checked again.
  bool isDue(DateTime now, int general) {
    final last = lastCheck;
    // With the clock moved back the last check is in the future.
    return last == null ||
        last.isAfter(now) ||
        now.difference(last) >= every(general);
  }
}
