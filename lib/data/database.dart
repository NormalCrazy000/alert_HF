import 'package:sqflite/sqflite.dart';

/// The SQL statements that build the database, one list per version.
///
/// Phones out there already ran them: never change a list, add a new one.
const migrations = [
  [
    // AUTOINCREMENT never gives the id of a deleted filter to a new one.
    // name_key is the name without case and accents, keywords and excluded are
    // JSON lists.
    '''
    CREATE TABLE filters (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      name_key TEXT NOT NULL UNIQUE,
      active INTEGER NOT NULL,
      keywords TEXT NOT NULL,
      excluded TEXT NOT NULL,
      min_severity TEXT
    )
    ''',
  ],
  [
    // key names the source in exported filters. default_active and
    // default_interval are what the source came with, to restore it: only the
    // default sources have them. Times are milliseconds since 1970.
    '''
    CREATE TABLE sources (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      key TEXT NOT NULL UNIQUE,
      name TEXT NOT NULL,
      kind TEXT NOT NULL,
      url TEXT NOT NULL UNIQUE,
      active INTEGER NOT NULL,
      interval INTEGER,
      default_active INTEGER,
      default_interval INTEGER,
      last_success INTEGER,
      error TEXT
    )
    ''',
    '''
    INSERT INTO sources
      (key, name, kind, url, active, interval, default_active, default_interval)
    VALUES
      ('csirt-italia', 'CSIRT Italia', 'feed',
       'https://www.acn.gov.it/portale/feedrss/-/journal/rss/20119/723192',
       1, NULL, 1, NULL),
      ('cert-agid', 'CERT-AGID', 'feed',
       'https://cert-agid.gov.it/feed/',
       1, NULL, 1, NULL),
      ('ubuntu', 'Ubuntu Security Notices', 'feed',
       'https://ubuntu.com/security/notices/rss.xml',
       1, NULL, 1, NULL),
      ('cisa-kev', 'CISA KEV', 'kev',
       'https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json',
       1, NULL, 1, NULL),
      ('nvd', 'NVD', 'nvd',
       'https://services.nvd.nist.gov/rest/json/cves/2.0',
       1, NULL, 1, NULL),
      ('hibp', 'Have I Been Pwned', 'hibp',
       'https://haveibeenpwned.com/api/v3/breaches',
       1, 21600, 1, 21600),
      ('ransomware-live', 'Ransomware.live', 'feed',
       'https://www.ransomware.live/rss.xml',
       1, NULL, 1, NULL),
      ('bleeping-computer', 'BleepingComputer', 'feed',
       'https://www.bleepingcomputer.com/feed/',
       1, NULL, 1, NULL),
      ('hacker-news', 'The Hacker News', 'feed',
       'https://feeds.feedburner.com/TheHackersNews',
       1, NULL, 1, NULL),
      ('google-news', 'Google News Italia', 'googleNews',
       'https://news.google.com/rss/search',
       1, 900, 1, 900),
      ('debian', 'Debian', 'feed',
       'https://www.debian.org/security/dsa',
       0, NULL, 0, NULL),
      ('microsoft', 'Microsoft MSRC', 'feed',
       'https://api.msrc.microsoft.com/update-guide/rss',
       0, NULL, 0, NULL)
    ''',
    // Without this column, a filter whose only source is deleted would look like
    // one that uses them all.
    'ALTER TABLE filters ADD COLUMN all_sources INTEGER NOT NULL DEFAULT 1',
    '''
    CREATE TABLE filter_sources (
      filter_id INTEGER NOT NULL REFERENCES filters (id) ON DELETE CASCADE,
      source_id INTEGER NOT NULL REFERENCES sources (id) ON DELETE CASCADE,
      PRIMARY KEY (filter_id, source_id)
    )
    ''',
  ],
  [
    // Errors were stored in Italian words. Now they are the name of a
    // SourceProblem, a space and its detail, to be shown in any language.
    'UPDATE sources SET error = NULL',
  ],
];

/// Opens the database at [path], creating or updating it as needed.
///
/// Tests pass their own [steps] in place of [migrations].
Future<Database> openAppDatabase(
  DatabaseFactory factory,
  String path, {
  List<List<String>> steps = migrations,
}) => factory.openDatabase(
  path,
  options: OpenDatabaseOptions(
    version: steps.length,
    // SQLite ignores REFERENCES unless asked at each opening.
    onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    onCreate: (db, version) => _migrate(db, steps),
    onUpgrade: (db, from, to) => _migrate(db, steps.skip(from)),
  ),
);

/// Runs [steps] in order. sqflite wraps them in a transaction, so a failure
/// leaves the database as it was.
Future<void> _migrate(Database db, Iterable<List<String>> steps) async {
  for (final sql in steps.expand((step) => step)) {
    await db.execute(sql);
  }
}
