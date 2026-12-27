import 'dart:async';

import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

/// The name of the database file.
const databaseName = 'alert_hf.db';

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
  [
    // since is when a filter or a source started to be used as it is: older news
    // was already there. What is on the phone starts now.
    'ALTER TABLE filters ADD COLUMN since INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE sources ADD COLUMN since INTEGER NOT NULL DEFAULT 0',
    "UPDATE filters SET since = strftime('%s', 'now') * 1000",
    "UPDATE sources SET since = strftime('%s', 'now') * 1000",
    // last_check is the last attempt. checkpoint, etag and last_modified are
    // where the next one continues from. failing is for how long the source has
    // been failing, in milliseconds, up to last_failure.
    'ALTER TABLE sources ADD COLUMN last_check INTEGER',
    'ALTER TABLE sources ADD COLUMN checkpoint INTEGER',
    'ALTER TABLE sources ADD COLUMN etag TEXT',
    'ALTER TABLE sources ADD COLUMN last_modified TEXT',
    'ALTER TABLE sources ADD COLUMN failing INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE sources ADD COLUMN last_failure INTEGER',
    'ALTER TABLE sources ADD COLUMN reported INTEGER NOT NULL DEFAULT 0',
    // The filters that have already been checked on a source, at least once.
    '''
    CREATE TABLE watches (
      filter_id INTEGER NOT NULL REFERENCES filters (id) ON DELETE CASCADE,
      source_id INTEGER NOT NULL REFERENCES sources (id) ON DELETE CASCADE,
      PRIMARY KEY (filter_id, source_id)
    )
    ''',
    // source_key is not a reference, as alerts outlive their source. folded is
    // the text to search in, without case and accents. cves is a JSON list.
    // notice is empty if there is nothing to tell the user. updated is when the
    // alert was found or changed, last_seen when the source last had it.
    '''
    CREATE TABLE alerts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      source_key TEXT NOT NULL,
      news_id TEXT NOT NULL,
      title TEXT NOT NULL,
      text TEXT NOT NULL,
      severity TEXT,
      exploited INTEGER NOT NULL,
      link TEXT,
      date INTEGER,
      cves TEXT NOT NULL,
      folded TEXT NOT NULL,
      state TEXT NOT NULL,
      muted INTEGER NOT NULL DEFAULT 0,
      hidden INTEGER NOT NULL,
      notice TEXT,
      updated INTEGER NOT NULL,
      last_seen INTEGER NOT NULL,
      UNIQUE (source_key, news_id)
    )
    ''',
    // The name stays here too, for when the filter is deleted.
    '''
    CREATE TABLE alert_filters (
      alert_id INTEGER NOT NULL REFERENCES alerts (id) ON DELETE CASCADE,
      filter_id INTEGER NOT NULL,
      name TEXT NOT NULL,
      PRIMARY KEY (alert_id, filter_id)
    )
    ''',
    // What the alerts said before each change, found at the time in until.
    '''
    CREATE TABLE alert_changes (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      alert_id INTEGER NOT NULL REFERENCES alerts (id) ON DELETE CASCADE,
      until INTEGER NOT NULL,
      title TEXT NOT NULL,
      text TEXT NOT NULL,
      severity TEXT,
      exploited INTEGER NOT NULL
    )
    ''',
    'CREATE INDEX alert_changes_alert ON alert_changes (alert_id)',
    'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
  ],
  [
    // Whether the links of the source can be opened, and what a default source
    // came with, to restore it. The news of Ransomware.live comes from the
    // criminals, and nobody has verified the feeds of the user.
    'ALTER TABLE sources ADD COLUMN allow_links INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE sources ADD COLUMN default_allow_links INTEGER',
    "UPDATE sources SET default_allow_links = key <> 'ransomware-live' "
        'WHERE default_active IS NOT NULL',
    'UPDATE sources SET allow_links = default_allow_links '
        'WHERE default_active IS NOT NULL',
  ],
  [
    // More default feeds, first on their own: the user may have added some by
    // hand.
    '''
    CREATE TABLE new_sources (
      key TEXT NOT NULL,
      name TEXT NOT NULL,
      url TEXT NOT NULL,
      active INTEGER NOT NULL,
      interval INTEGER,
      allow_links INTEGER NOT NULL
    )
    ''',
    '''
    INSERT INTO new_sources (key, name, url, active, interval, allow_links)
    VALUES
      ('cybersecurity360', 'Cybersecurity360',
       'https://www.cybersecurity360.it/feed/',
       1, NULL, 1),
      ('insicurezza-digitale', 'Insicurezza Digitale',
       'https://insicurezzadigitale.com/feed/',
       0, NULL, 0),
      ('securityweek', 'SecurityWeek',
       'https://www.securityweek.com/feed/',
       1, NULL, 1),
      ('nodejs', 'Node.js Security',
       'https://nodejs.org/en/feed/vulnerability.xml',
       1, 3600, 1),
      ('spring', 'Spring Security Advisories',
       'https://spring.io/security.atom',
       1, 3600, 1),
      ('oracle', 'Oracle Security Alerts',
       'https://www.oracle.com/ocom/groups/public/@otn/documents/webcontent/rss-otn-sec.xml',
       1, 3600, 1),
      ('kubernetes', 'Kubernetes CVE',
       'https://kubernetes.io/docs/reference/issues-security/official-cve-feed/feed.xml',
       1, 3600, 1),
      ('krebs', 'Krebs on Security',
       'https://krebsonsecurity.com/feed/',
       1, NULL, 1),
      ('the-record', 'The Record',
       'https://therecord.media/feed/',
       1, NULL, 1),
      ('the-register', 'The Register Security',
       'https://www.theregister.com/security/headlines.atom',
       0, NULL, 1),
      ('databreaches', 'DataBreaches.net',
       'https://databreaches.net/feed/',
       1, NULL, 1),
      ('cert-eu', 'CERT-EU',
       'https://cert.europa.eu/publications/security-advisories-rss',
       1, 3600, 1),
      ('cyber-canada', 'Canadian Centre for Cyber Security',
       'https://www.cyber.gc.ca/api/cccs/rss/v1/get?feed=alerts_advisories&lang=en',
       1, 3600, 1),
      ('cisco', 'Cisco Security Advisories',
       'https://sec.cloudapps.cisco.com/security/center/psirtrss20/CiscoSecurityAdvisory.xml',
       1, 3600, 1),
      ('fortinet', 'Fortinet PSIRT',
       'https://filestore.fortinet.com/fortiguard/rss/ir.xml',
       1, 3600, 1)
    ''',
    // The key of a feed of the user is its address. Its alerts are looked for
    // even if it was deleted: they would come back with it.
    '''
    UPDATE alerts SET source_key =
      (SELECT key FROM new_sources WHERE url = source_key)
    WHERE source_key IN (SELECT url FROM new_sources)
    ''',
    // Those added by hand become the default ones, but stay as the user set
    // them.
    '''
    UPDATE sources SET
      (key, name, default_active, default_interval, default_allow_links) =
      (SELECT key, name, active, interval, allow_links
       FROM new_sources WHERE new_sources.url = sources.url)
    WHERE url IN (SELECT url FROM new_sources)
    ''',
    // The others start now.
    '''
    INSERT INTO sources
      (key, name, kind, url, active, interval, default_active,
       default_interval, allow_links, default_allow_links, since)
    SELECT key, name, 'feed', url, active, interval, active,
           interval, allow_links, allow_links, strftime('%s', 'now') * 1000
    FROM new_sources WHERE url NOT IN (SELECT url FROM sources)
    ORDER BY rowid
    ''',
    'DROP TABLE new_sources',
  ],
  [
    // The libraries in the GitHub Advisory Database, a source for each
    // ecosystem. GitHub allows 60 requests an hour, so one an hour each.
    '''
    CREATE TABLE new_sources (
      key TEXT NOT NULL,
      name TEXT NOT NULL,
      url TEXT NOT NULL
    )
    ''',
    '''
    INSERT INTO new_sources (key, name, url)
    VALUES
      ('github-maven', 'GitHub: Maven',
       'https://api.github.com/advisories?ecosystem=maven&type=reviewed&sort=published&direction=desc&per_page=100'),
      ('github-npm', 'GitHub: npm',
       'https://api.github.com/advisories?ecosystem=npm&type=reviewed&sort=published&direction=desc&per_page=100'),
      ('github-pip', 'GitHub: pip',
       'https://api.github.com/advisories?ecosystem=pip&type=reviewed&sort=published&direction=desc&per_page=100'),
      ('github-composer', 'GitHub: Composer',
       'https://api.github.com/advisories?ecosystem=composer&type=reviewed&sort=published&direction=desc&per_page=100')
    ''',
    // The user may have added one as a feed. It can have the alerts of an
    // address it had before.
    '''
    UPDATE alerts SET source_key =
      (SELECT key FROM new_sources WHERE url = source_key)
    WHERE source_key IN (SELECT url FROM new_sources)
    ''',
    // It could never be read as a feed, so it starts now too, without its old
    // errors, but stays as the user set it.
    '''
    UPDATE sources SET
      (key, name, kind, default_active, default_interval, default_allow_links,
       since) =
      (SELECT key, name, 'githubAdvisories', 1, 3600, 1,
              strftime('%s', 'now') * 1000
       FROM new_sources WHERE new_sources.url = sources.url),
      error = NULL, last_check = NULL, failing = 0, last_failure = NULL,
      reported = 0
    WHERE url IN (SELECT url FROM new_sources)
    ''',
    '''
    INSERT INTO sources
      (key, name, kind, url, active, interval, default_active,
       default_interval, allow_links, default_allow_links, since)
    SELECT key, name, 'githubAdvisories', url, 1, 3600, 1,
           3600, 1, 1, strftime('%s', 'now') * 1000
    FROM new_sources WHERE url NOT IN (SELECT url FROM sources)
    ORDER BY rowid
    ''',
    'DROP TABLE new_sources',
  ],
];

/// Opens the database at [path], creating or updating it as needed.
///
/// The app and its service, on two isolates, both open it: sqflite gives them the
/// same connection, where the transactions of one wait for those of the other.
/// So neither must ever close it. Only if they open it in the same instant they
/// get one each: then a writing can fail because the other is writing.
///
/// Who [isAlone] undoes the transaction that it finds open, if any: see
/// [undoAbandoned].
///
/// Tests pass their own [steps] in place of [migrations].
Future<Database> openAppDatabase(
  DatabaseFactory factory,
  String path, {
  List<List<String>> steps = migrations,
  bool isAlone = false,
}) => factory.openDatabase(
  path,
  options: OpenDatabaseOptions(
    version: steps.length,
    // By default, in debug, opening it undoes what the other is writing.
    rollbackActiveTransactionOnOpen: isAlone,
    // SQLite ignores REFERENCES unless asked at each opening.
    onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    onCreate: (db, version) => _migrate(db, steps),
    onUpgrade: (db, from, to) => _migrate(db, steps.skip(from)),
  ),
);

/// Waits for the [answer] of the database, however long it takes. Each time
/// [patience], much longer than any writing, goes by without it, does [undo].
Future<T> untilAnswered<T>(
  Future<T> answer, {
  Duration patience = const Duration(minutes: 1),
  Future<void> Function() undo = undoAbandoned,
}) async {
  while (true) {
    try {
      return await answer.timeout(patience);
    } on TimeoutException {
      await undo();
    }
  }
}

/// Undoes the transaction open in the database, if any.
///
/// Android can throw away the screens of the app in the middle of a writing, and
/// keep the connection: nobody will end that transaction, and the service would
/// wait for it forever.
///
/// It speaks to sqflite as sqflite itself does when it opens a database in that
/// state. A normal opening can't be used: here the database is open already.
Future<void> undoAbandoned() async {
  const channel = MethodChannel('com.tekartik.sqflite');
  final folder = await channel.invokeMethod<String>('getDatabasesPath');
  final open = (await channel.invokeMapMethod<String, Object?>('openDatabase', {
    'path': '$folder/$databaseName',
    'singleInstance': true,
  }))!;
  if (open['recoveredInTransaction'] != true) return;
  await channel.invokeMethod<void>('execute', {
    'id': open['id'],
    'sql': 'ROLLBACK',
    // Whoever started it.
    'transactionId': -1,
    'inTransaction': false,
  });
}

/// Runs [steps] in order. sqflite wraps them in a transaction, so a failure
/// leaves the database as it was.
Future<void> _migrate(Database db, Iterable<List<String>> steps) async {
  for (final sql in steps.expand((step) => step)) {
    await db.execute(sql);
  }
}
