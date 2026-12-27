import 'dart:convert';
import 'dart:io';

import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/filters/default_filters.dart';
import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/filters/filter_file.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/parsers.dart';
import 'package:alert_hf/sources/source.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  /// The names of the default filters that look for [text] in the source with
  /// this key, as the check of the sources does.
  List<String> finders(String source, String text, {Severity? severity}) => [
    for (final filter in defaultFilters)
      if (filter.usesSource(source) && filter.matches(text, severity: severity))
        filter.name,
  ];

  /// The news in a saved real response, after [change] if there is one.
  List<News> saved(
    String file, {
    SourceKind kind = SourceKind.feed,
    String Function(String text)? change,
  }) {
    final text = File('test/sources/fixtures/$file').readAsStringSync();
    final body = change == null ? text : change(text);
    return parseResponse(kind, utf8.encode(body)).news;
  }

  /// [finders] for a whole piece of [news].
  List<String> findersOf(String source, News news) =>
      finders(source, '${news.title}\n${news.text}', severity: news.severity);

  group('the list', () {
    late Database db;
    late FilterStore store;

    setUp(() async {
      sqfliteFfiInit();
      db = await openAppDatabase(databaseFactoryFfi, inMemoryDatabasePath);
      store = FilterStore(db);
    });
    tearDown(() => db.close());

    test('has different names, all active and from high severity', () {
      final names = {for (final filter in defaultFilters) filter.nameKey};
      expect(names, hasLength(19));
      expect(defaultFilters, hasLength(19));
      for (final filter in defaultFilters) {
        expect(filter.active, isTrue, reason: filter.name);
        expect(filter.minSeverity, Severity.high, reason: filter.name);
      }
    });

    test('only names sources that are in the database', () async {
      final keys = {for (final s in await SourceStore(db).all()) s.key};
      for (final filter in defaultFilters) {
        expect(keys, containsAll(filter.sources ?? {}), reason: filter.name);
        expect(filter.sources, isNot(<String>{}), reason: filter.name);
      }
    });

    test('sends only the names of companies to Google News', () {
      expect(
        [
          for (final filter in defaultFilters)
            if (filter.usesSource('google-news')) filter.name,
        ],
        [
          'Pagamenti',
          'Poste e corrieri',
          'Negozi',
          'Telefonia ed energia',
          'Banche',
          'Pubblico e trasporti',
          'Web e identità digitale',
        ],
      );
    });

    test('is the same once exported and imported', () async {
      List<Object?> plain(List<Filter> filters) => [
        for (final filter in filters) filter.toJson(),
      ];
      await store.addDefaults();
      final before = await store.all();
      final file = decodeFilters(encodeFilters(before));
      expect(await store.import(file, replaceAll: true), isEmpty);
      final after = await store.all();
      expect(after, hasLength(defaultFilters.length));
      expect(plain(after), plain(before));
    });
  });

  group('the words', () {
    test('tell the company A2A from the protocol', () {
      const filter = 'Telefonia ed energia';
      expect(finders('google-news', 'Attacco ad A2A'), [filter]);
      expect(finders('nvd', 'A flaw in A2A (Agent2Agent)'), isEmpty);
      expect(finders('nvd', 'The Agent-to-Agent (A2A) protocol'), isEmpty);
    });

    test('ignore the names of files and of other things', () {
      expect(finders('nvd', 'SQL injection in /admin/login.php'), isEmpty);
      expect(finders('nvd', 'A flaw in com.example.Main.java'), isEmpty);
      expect(finders('nvd', 'An attacker near an ATM'), isEmpty);
      expect(finders('nvd', 'HPE Aruba access points'), isEmpty);
    });

    test('of the software are only looked for in some sources', () {
      const text = 'A flaw in Apache Tomcat';
      for (final source in [
        'cisa-kev',
        'nvd',
        'csirt-italia',
        'cert-eu',
        'cyber-canada',
      ]) {
        expect(finders(source, text), ['Java'], reason: source);
      }
      expect(finders('bleeping-computer', text), isEmpty);
      expect(finders('google-news', text), isEmpty);
    });

    test('leave out what is less than high', () {
      const text = 'A flaw in Apache Tomcat';
      expect(finders('nvd', text, severity: Severity.medium), isEmpty);
      expect(finders('nvd', text, severity: Severity.high), ['Java']);
    });

    test('of Linux and WordPress are not looked for in NVD', () {
      for (final text in [
        'In the Linux kernel, a flaw has been resolved',
        'A flaw in a WordPress plugin',
      ]) {
        for (final source in [
          'cisa-kev',
          'csirt-italia',
          'cert-eu',
          'cyber-canada',
        ]) {
          expect(finders(source, text), ['Linux e WordPress'], reason: source);
        }
        // It has hundreds of them a week.
        expect(finders('nvd', text), isEmpty);
      }
    });

    test('find the libraries of each ecosystem', () {
      final [high, _, medium] = saved(
        'github_advisories.json',
        kind: SourceKind.githubAdvisories,
      );
      // It is about packages of all three.
      expect(high.severity, Severity.high);
      expect(findersOf('github-maven', high), ['Librerie Java']);
      expect(findersOf('github-npm', high), ['Librerie Node.js']);
      expect(findersOf('github-pip', high), ['Librerie Python']);
      expect(medium.severity, Severity.medium);
      expect(medium.text, startsWith('pip '));
      expect(findersOf('github-pip', medium), isEmpty);
      // The saved response has none: this is how the parser writes them.
      const text = 'A flaw\ncomposer some/library: < 1.2.0';
      expect(finders('github-composer', text), ['Librerie PHP']);
    });
  });

  group('the official bulletins', () {
    const found = ['Bollettini ufficiali'];

    for (final source in ['nodejs', 'oracle', 'kubernetes', 'fortinet']) {
      test('of $source are found', () {
        final news = saved('$source.xml');
        expect(news, isNotEmpty);
        for (final item in news) {
          expect(findersOf(source, item), found, reason: item.title);
        }
      });
    }

    test('are found when they only tell of a bypass', () {
      // A real title of Fortinet, with none of the other words.
      const title =
          'Authorization bypass through user-controlled key in dmserver';
      expect(finders('fortinet', title), found);
    });

    test('of Spring are found by the severity in the title', () {
      for (final (severity, expected) in [
        ('CRITICAL', found),
        ('HIGH', found),
        ('MEDIUM', <String>[]),
        ('LOW', <String>[]),
      ]) {
        final news = saved(
          'spring.xml',
          change: (text) => text.replaceAll('- HIGH -', '- $severity -'),
        );
        expect(news, isNotEmpty);
        for (final item in news) {
          expect(item.title, contains('- $severity -'));
          expect(findersOf('spring', item), expected, reason: item.title);
        }
      }
    });

    test('of Cisco are found by the severity in the text', () {
      for (final (severity, expected) in [
        ('Critical', found),
        ('High', found),
        ('Medium', <String>[]),
        ('Informational', <String>[]),
      ]) {
        final news = saved(
          'cisco.xml',
          change: (text) =>
              text.replaceAll('Rating:  High', 'Rating:  $severity'),
        );
        expect(news, isNotEmpty);
        for (final item in news) {
          expect(item.text, contains(severity));
          expect(findersOf('cisco', item), expected, reason: item.title);
        }
      }
    });
  });
}
