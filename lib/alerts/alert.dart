import '../filters/filter.dart';
import '../sources/news.dart';

/// What the user did with an alert.
///
/// The names are written in the database: renaming one needs a migration.
enum AlertState {
  /// It is new, or has changed since the user handled it.
  unseen,

  /// The user has seen it, or it was already there when the filter was made.
  seen,

  /// The user has dealt with it.
  resolved,
}

/// Why the user still has to be told about an alert.
///
/// The names are written in the database: renaming one needs a migration.
enum Notice {
  /// The news is new.
  found,

  /// The news has changed.
  changed,

  /// The news comes from the first check of a filter or of a source, which are
  /// told all together.
  first,
}

/// What an alert said before a change.
class AlertVersion {
  /// Creates an old version.
  const AlertVersion({
    required this.until,
    required this.title,
    required this.text,
    required this.severity,
    required this.exploited,
  });

  /// When the change was found, in UTC.
  final DateTime until;

  /// The title it had.
  final String title;

  /// The text it had.
  final String text;

  /// The severity it had.
  final Severity? severity;

  /// Whether it was known to be exploited.
  final bool exploited;
}

/// A piece of news that at least one filter looks for.
class Alert {
  /// Creates an alert.
  const Alert({
    required this.id,
    required this.sourceName,
    required this.allowsLinks,
    required this.sites,
    required this.filters,
    required this.news,
    required this.state,
    required this.muted,
    required this.updated,
    this.notice,
    this.changes = const [],
  });

  /// The database id.
  final int id;

  /// The name of the source or, if it was deleted, its address.
  final String sourceName;

  /// Whether its source allows to open its link, or null if the source was
  /// deleted.
  final bool? allowsLinks;

  /// The sites that its link is expected to lead to: none if the source was
  /// deleted.
  final List<String> sites;

  /// The names of the filters that found it, those deleted included.
  final List<String> filters;

  /// The news as it is now. In a list, its text is only the beginning.
  final News news;

  /// What the user did with it.
  final AlertState state;

  /// Whether its changes are not to be notified.
  final bool muted;

  /// When it was found or last changed, in UTC.
  final DateTime updated;

  /// Why the user still has to be told, or null if there is no need.
  final Notice? notice;

  /// The versions before this one, from the latest. Only `AlertStore.byId`
  /// reads them.
  final List<AlertVersion> changes;
}
