import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:alert_hf/filters/filter.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:alert_hf/sources/parsers.dart';
import 'package:alert_hf/sources/sites.dart';
import 'package:alert_hf/sources/source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// The news in a saved real response.
  List<News> saved(String file, [SourceKind kind = SourceKind.feed]) =>
      parseResponse(
        kind,
        File('test/sources/fixtures/$file').readAsBytesSync(),
      ).news;

  /// The news in [text] sent as a feed.
  List<News> feed(String text, {String? charset}) =>
      parseResponse(SourceKind.feed, utf8.encode(text), charset: charset).news;

  /// An RSS feed with one item made of [content].
  String rss(String content) =>
      '<rss version="2.0"><channel><title>x</title><item>$content</item></channel></rss>';

  final refused = throwsA(isA<SourceException>());

  group('real feeds', () {
    test('CSIRT Italia', () {
      final news = saved('csirt.xml');
      expect(news, hasLength(2));
      expect(
        news.first.title,
        'Risolte vulnerabilità in ServiceNow AI Platform',
      );
      expect(news.first.text, startsWith('Aggiornamenti di sicurezza'));
      expect(
        news.first.id,
        'https://www.acn.gov.it/portale/w/risolte-vulnerabilita-in-servicenow-ai-platform',
      );
      expect(news.first.link.toString(), news.first.id);
      expect(news.first.date, DateTime.utc(2026, 12, 18, 13, 29, 9));
      expect(news.first.severity, isNull);
    });

    test('Microsoft, which starts with a byte order mark', () {
      final news = saved('msrc.xml').first;
      expect(news.id, 'CVE-2026-142748');
      expect(news.cves, ['CVE-2026-142748']);
      expect(news.date, DateTime.utc(2026, 12, 23, 16));
    });

    test('Debian, in RDF', () {
      final news = saved('debian.xml');
      expect(news, hasLength(2));
      expect(news.first.title, 'DSA-6732-1 haproxy - security update');
      expect(
        news.first.id,
        'https://lists.debian.org/debian-security-announce/2026/msg00656.html',
      );
      expect(news.first.date, DateTime.utc(2026, 12, 24));
      expect(
        news.first.text,
        'https://security-tracker.debian.org/tracker/DSA-6732-1',
      );
    });

    test('GitHub, in Atom', () {
      final news = saved('atom.xml');
      expect(news, hasLength(2));
      expect(
        news.first.id,
        'tag:github.com,2008:Repository/31792824/3.52.0-0.2.pre',
      );
      expect(
        news.first.link.toString(),
        'https://github.com/flutter/flutter/releases/tag/3.52.0-0.2.pre',
      );
      expect(news.first.date, DateTime.utc(2026, 12, 18, 21, 27, 54));
      expect(news.first.text, startsWith('[beta] [flutter_tools] Roll dwds'));
    });

    test('Google News, with HTML in the text', () {
      final news = saved('google_news.xml').first;
      expect(news.title, startsWith('Nexi, attacco informatico'));
      expect(news.text, isNot(contains('<')));
      expect(news.text, contains('transazioni la Repubblica'));
    });

    // Of each source, what is worth checking of its first item. The text is only
    // how it starts: Node.js and Oracle have none.
    for (final (key, title, text, id, link, date, cves) in [
      (
        'nodejs',
        'Node.js 26.15.1 fixes a critical vulnerability in JSON.parse',
        '',
        '/blog/vulnerability/december-2026-json-parse-vulnerability?1797465600000',
        'https://nodejs.org/en/blog/vulnerability/december-2026-json-parse-vulnerability',
        DateTime.utc(2026, 12, 17),
        <String>[],
      ),
      (
        'spring',
        'cve-2026-123882 - HIGH - Spring Integration JSON deserialization '
            'allowlist does not check array and generic types',
        'The AllowListTypeIdResolver used by JacksonJsonUtils',
        'https://spring.io/security/cve-2026-123882',
        'https://spring.io/security/cve-2026-123882',
        DateTime.utc(2026, 12, 17),
        ['CVE-2026-123882'],
      ),
      (
        'oracle',
        'Oracle Critical Security Patch Update Advisory - December 2026',
        '',
        'CSPUDec2026',
        'https://www.oracle.com/security-alerts/cspunov2026.html',
        DateTime.utc(2026, 12, 15, 20),
        <String>[],
      ),
      (
        'kubernetes',
        'CVE-2026-153061',
        'cluster-api-provider-azure: AzureClusterIdentity',
        'https://www.cve.org/cverecord?id=CVE-2026-153061',
        'https://github.com/kubernetes/kubernetes/issues/145137',
        DateTime.utc(2026, 12, 19, 0, 1, 10),
        ['CVE-2026-153061'],
      ),
      (
        'cert-eu',
        '2026-029: Critical Vulnerability in Keycloak',
        'On 15 December 2026, RedHat published an advisory',
        'security-advisories-10966',
        'https://cert.europa.eu/publications/security-advisories/2026-029/',
        // Written as 16:48 CET.
        DateTime.utc(2026, 12, 21, 15, 48, 57),
        <String>[],
      ),
      (
        'cyber-canada',
        'Grafana security advisory (AV26-1303)',
        // The summary is empty: this is the content.
        'Serial Number: AV26-1303 Date: December 24, 2026',
        'https://cyber.gc.ca/en/alerts-advisories/grafana-security-advisory-av26-1303',
        'https://cyber.gc.ca/en/alerts-advisories/grafana-security-advisory-av26-1303',
        DateTime.utc(2026, 12, 24, 15, 39, 41),
        <String>[],
      ),
      (
        'cisco',
        'Vulnerabilities in nginx Affecting Cisco Products: November 2026',
        'On November 18, 2026, nginx announced',
        'https://sec.cloudapps.cisco.com/security/center/content/CiscoSecurityAdvisory/cisco-sa-nginx-nov-2026-e8jska2s',
        'https://sec.cloudapps.cisco.com/security/center/content/CiscoSecurityAdvisory/cisco-sa-nginx-nov-2026-e8jska2s?vs_f=Cisco%20Security%20Advisory%26vs_cat=Security%20Intelligence%26vs_type=RSS%26vs_p=Vulnerabilities%20in%20nginx%20Affecting%20Cisco%20Products:%20November%202026%26vs_k=1',
        DateTime.utc(2026, 12, 21, 21, 31, 42),
        [
          'CVE-2026-113425',
          'CVE-2026-121810',
          'CVE-2026-123007',
          'CVE-2026-123633',
          'CVE-2026-123634',
        ],
      ),
      (
        'fortinet',
        'Path confusion vulnerability in GUI',
        'CVSSv3 Score: 9.8 An Improper Limitation of a Pathname',
        'https://fortiguard.fortinet.com/psirt/FG-IR-26-280',
        'https://fortiguard.fortinet.com/psirt/FG-IR-26-280',
        DateTime.utc(2026, 12, 9, 7),
        <String>[],
      ),
    ]) {
      test(key, () {
        final news = saved('${key.replaceAll('-', '_')}.xml');
        expect(news, hasLength(2));
        final first = news.first;
        expect(first.title, title);
        expect(first.text, text.isEmpty ? isEmpty : startsWith(text));
        expect((first.id, '${first.link}', first.date), (id, link, date));
        expect(first.cves, cves);
        for (final item in news) {
          expect(isOnSites(item.link!, defaultSites[key]!), isTrue);
        }
      });
    }

    for (final file in [
      'cert_agid.xml',
      'ubuntu.xml',
      'ransomware_live.xml',
      'bleeping_computer.xml',
      'hacker_news.xml',
    ]) {
      test(file, () {
        final news = saved(file);
        expect(news, hasLength(2));
        for (final item in news) {
          expect(item.id, isNotEmpty);
          expect(item.title, isNotEmpty);
          expect(item.text, isNotEmpty);
          expect(item.link!.isScheme('https'), isTrue);
          expect(item.date!.year, 2026);
        }
      });
    }
  });

  group('real JSON', () {
    test('CISA KEV', () {
      final news = saved('kev.json', SourceKind.kev).first;
      expect(news.id, 'CVE-2026-156442');
      expect(news.title, startsWith('Quantum CatDV Server'));
      expect(news.text, startsWith('Quantum CatDV'));
      expect(news.cves, ['CVE-2026-156442']);
      expect(news.date, DateTime.utc(2026, 12, 23));
      expect(news.exploited, isTrue);
      expect(
        news.link.toString(),
        'https://nvd.nist.gov/vuln/detail/CVE-2026-156442',
      );
    });

    test('NVD, with the highest of its severities', () {
      final news = saved('nvd.json', SourceKind.nvd);
      expect(news.map((n) => n.id), ['CVE-2026-93304', 'CVE-2026-134923']);
      expect(news.first.severity, Severity.medium);
      expect(news.last.severity, Severity.high);
      expect(news.first.date, DateTime.utc(2026, 9, 27, 10, 16, 59, 563));
      expect(news.first.text, contains('ChangeCipherSpec'));
    });

    test('Have I Been Pwned', () {
      final news = saved('hibp.json', SourceKind.hibp).first;
      expect(news.id, '000webhost');
      expect(news.title, '000webhost');
      expect(news.text, contains('000webhost suffered a major data breach'));
      expect(news.text, contains('000webhost.com'));
      expect(news.text, isNot(contains('<a')));
      expect(news.date, DateTime.utc(2015, 10, 26, 23, 35, 45));
      expect(
        news.link.toString(),
        'https://haveibeenpwned.com/Breach/000webhost',
      );
    });

    test('GitHub advisories, without the one withdrawn', () {
      final news = saved('github_advisories.json', SourceKind.githubAdvisories);
      expect(news.map((n) => n.id), [
        'GHSA-q57w-g8rw-8595',
        'GHSA-5948-5q78-cvg6',
        'GHSA-fcw5-h6vw-hqqh',
      ]);
      expect(
        news.first.title,
        'Snowflake drivers: Workload identity attestation generated before '
        'login host validation',
      );
      expect(
        news.first.text,
        startsWith(
          'npm snowflake-sdk: >= 2.1.1, < 3.3.0 (fixed in 3.3.0)\n'
          'pip snowflake-connector-python: >= 3.14.1, < 4.7.3 (fixed in 4.7.3)\n',
        ),
      );
      // Not all of them have a version that fixes it.
      expect(
        news.first.text,
        contains(
          '\ngo github.com/snowflakedb/gosnowflake: >= 1.15.0, <= 1.19.1\n',
        ),
      );
      expect(
        news.first.text,
        contains('(fixed in 2.2.0)\n\nIn affected Snowflake drivers, '),
      );
      expect(
        news.first.link.toString(),
        'https://github.com/advisories/GHSA-q57w-g8rw-8595',
      );
      expect(news.first.date, DateTime.utc(2026, 12, 22, 19, 45, 53));
      expect(news.first.cves, ['CVE-2026-86600']);
      // GitHub reviews some before they have a CVE.
      expect(news[1].cves, isEmpty);
      expect(news.map((n) => n.severity), [
        Severity.high,
        Severity.high,
        Severity.medium,
      ]);
      for (final item in news) {
        expect(
          isOnSites(item.link!, defaultSites['github-pip']!),
          isTrue,
          reason: item.id,
        );
      }
    });
  });

  /// The news in an answer of GitHub with one advisory, changed by [fields].
  List<News> advisory(Map<String, Object?> fields) => parseResponse(
    SourceKind.githubAdvisories,
    utf8.encode(
      jsonEncode([
        {
          'ghsa_id': 'GHSA-1',
          'cve_id': null,
          'html_url': 'https://github.com/advisories/GHSA-1',
          'summary': 'x',
          'description': 'x',
          'severity': 'high',
          'published_at': '2026-12-01T00:00:00Z',
          'github_reviewed_at': '2026-12-25T00:00:00Z',
          'withdrawn_at': null,
          'vulnerabilities': [
            {
              'package': {'ecosystem': 'npm', 'name': 'axios'},
              'vulnerable_version_range': '< 2',
              'first_patched_version': null,
            },
          ],
          ...fields,
        },
      ]),
    ),
  ).news;

  test('dates a GitHub advisory by its review, not its publication', () {
    // Published on the 1st: by that date it would look like old news.
    expect(advisory({}).single.date, DateTime.utc(2026, 12, 25));
  });

  test('reads the severities of GitHub, and no other', () {
    for (final (name, severity) in [
      ('critical', Severity.critical),
      ('high', Severity.high),
      ('medium', Severity.medium),
      ('low', Severity.low),
      ('unknown', null),
      (null, null),
    ]) {
      expect(
        advisory({'severity': name}).single.severity,
        severity,
        reason: name,
      );
    }
  });

  test('reads a GitHub advisory with the fields that can be null', () {
    final news = advisory({
      // Markdown, not HTML: this is not a tag.
      'description': 'via <script>',
      'vulnerabilities': [
        {
          'package': {'ecosystem': 'npm', 'name': 'axios'},
          'vulnerable_version_range': null,
          'first_patched_version': null,
        },
      ],
    }).single;
    expect(news.text, 'npm axios\n\nvia <script>');
    expect(advisory({'description': null}).single.text, 'npm axios: < 2');
  });

  test('cuts the endless titles and texts of GitHub', () {
    final news = advisory({'summary': 'a' * 1000, 'description': 'b' * 50000})
        .single;
    expect(news.title, 'a' * 500);
    expect(news.text, hasLength(20000));
    expect(news.text, startsWith('npm axios: < 2\n\nb'));
  });

  test('without a severity NVD news has none', () {
    final body = utf8.encode(
      '{"totalResults": 1, "vulnerabilities": [{"cve": {"id": "CVE-2026-1", '
      '"published": "2026-12-25T00:00:00.000", "descriptions": '
      '[{"lang": "es", "value": "no"}, {"lang": "en", "value": "via <script>"}]}}]}',
    );
    final news = parseResponse(SourceKind.nvd, body).news.single;
    expect(news.severity, isNull);
    // NVD sends plain text: this is not a tag.
    expect(news.text, 'via <script>');
  });

  test('NVD says which CVEs are already exploited', () {
    News cve(String fields) => parseResponse(
      SourceKind.nvd,
      utf8.encode(
        '{"totalResults": 1, "vulnerabilities": [{"cve": {"id": "CVE-2026-1", '
        '"published": "2026-12-20T10:00:00.000", $fields '
        '"descriptions": [{"lang": "en", "value": "x"}]}}]}',
      ),
    ).news.single;
    expect(cve('').exploited, isFalse);
    expect(cve('"cisaExploitAdd": "2026-12-21",').exploited, isTrue);
  });

  test('finds every CVE once, in upper case', () {
    final news = feed(
      rss(
        '<title>cve-2026-1234</title><description>CVE-2026-1234 e CVE-2025-99999</description>',
      ),
    ).single;
    expect(news.cves, ['CVE-2026-1234', 'CVE-2025-99999']);
  });

  test('makes up for missing fields', () {
    expect(
      feed(rss('<title>a</title><link>https://x.it/1</link>')).single.id,
      'https://x.it/1',
    );
    final bare = feed(rss('<title>a</title>')).single;
    expect((bare.id, bare.text, bare.link, bare.date), ('a', '', null, null));
    // Nothing to show or to tell it apart by.
    expect(feed(rss('<pubDate>x</pubDate>')), isEmpty);
  });

  test('reads dates with named and numeric time zones', () {
    DateTime? date(String text) =>
        feed(rss('<title>a</title><pubDate>$text</pubDate>')).single.date;
    expect(
      date('Fri, 25 Dec 2026 10:00:00 EST'),
      DateTime.utc(2026, 12, 25, 15),
    );
    expect(date('Mon, 06 Jul 2026 10:00:00 CEST'), DateTime.utc(2026, 7, 6, 8));
    expect(date('25 Dec 2026 10:00 +0530'), DateTime.utc(2026, 12, 25, 4, 30));
    expect(date('2026-12-25T10:00:00+01:00'), DateTime.utc(2026, 12, 25, 9));
    expect(date('ieri'), isNull);
  });

  test('keeps only web links', () {
    for (final link in ['javascript:alert(1)', 'file:///etc/passwd', '/a']) {
      expect(
        feed(rss('<title>a</title><link>$link</link>')).single.link,
        isNull,
        reason: link,
      );
    }
  });

  test('reads the encoding in the header or in the document', () {
    final body = Uint8List.fromList(
      latin1.encode(
        '<?xml version="1.0" encoding="ISO-8859-1"?>${rss('<title>città</title>')}',
      ),
    );
    expect(parseResponse(SourceKind.feed, body).news.single.title, 'città');
    final plain = Uint8List.fromList(
      latin1.encode(rss('<title>città</title>')),
    );
    expect(
      parseResponse(
        SourceKind.feed,
        plain,
        charset: 'iso-8859-1',
      ).news.single.title,
      'città',
    );
  });

  test('reads the quotes of Windows, whatever name the encoding has', () {
    for (final charset in ['windows-1252', 'iso-8859-1']) {
      final body = Uint8List.fromList([
        ...latin1.encode('<rss><channel><item><title>Banca d'),
        0x92, // The typographic apostrophe.
        ...latin1.encode('Italia</title></item></channel></rss>'),
      ]);
      expect(
        parseResponse(
          SourceKind.feed,
          body,
          charset: charset,
        ).news.single.title,
        'Banca d\u2019Italia',
      );
    }
  });

  test('drops the deceptive characters from every kind of source', () {
    const bad = r'\u202Ea\u200Bb';
    for (final (kind, body) in [
      (
        SourceKind.feed,
        rss(
          '<title>&#x202E;a&#x200B;b</title>'
          '<description>&amp;#x202E;a&amp;#x200B;b</description>',
        ),
      ),
      (
        SourceKind.kev,
        '{"vulnerabilities": [{"cveID": "CVE-2026-1", '
            '"vulnerabilityName": "$bad", "vendorProject": "$bad", '
            '"product": "$bad", "shortDescription": "$bad", '
            '"dateAdded": "2026-12-25"}]}',
      ),
      (
        SourceKind.nvd,
        '{"totalResults": 1, "vulnerabilities": [{"cve": {"id": "$bad", '
            '"published": "2026-12-25T00:00:00.000", '
            '"descriptions": [{"lang": "en", "value": "$bad"}]}}]}',
      ),
      (
        SourceKind.hibp,
        '[{"Name": "x", "Title": "$bad", "Description": "$bad", '
            '"Domain": "$bad", "AddedDate": "2026-12-25T00:00:00Z"}]',
      ),
      (
        SourceKind.githubAdvisories,
        '[{"ghsa_id": "x", "summary": "$bad", "description": "$bad", '
            '"html_url": "https://github.com/advisories/x", '
            '"github_reviewed_at": "2026-12-25T00:00:00Z", "vulnerabilities": '
            '[{"package": {"ecosystem": "npm", "name": "$bad"}}]}]',
      ),
    ]) {
      final news = parseResponse(kind, utf8.encode(body)).news.single;
      expect(news.title, 'ab', reason: kind.name);
      expect(news.text, contains('ab'), reason: kind.name);
      expect(news.text, isNot(matches('[\u202E\u200B]')), reason: kind.name);
    }
  });

  test('keeps the emojis in the titles of Ransomware.live', () {
    expect(saved('ransomware_live.xml').first.title, startsWith('🏴‍☠️'));
  });

  test('cuts endless titles and texts without splitting a character', () {
    final news = feed(
      rss(
        '<title>${'🏴' * 1000}</title><description>${'a' * 50000}</description>',
      ),
    ).single;
    expect(news.title, '🏴' * 500);
    expect(news.text, 'a' * 20000);
  });

  group('hostile and broken answers', () {
    test('scripts in the text are dropped', () {
      final news = feed(
        rss(
          '<title>&lt;script&gt;x()&lt;/script&gt;Titolo</title>'
          '<description><![CDATA[<img src=x onerror=y()>ciao<script>z()</script>]]></description>',
        ),
      ).single;
      expect(news.title, 'Titolo');
      expect(news.text, 'ciao');
    });

    test('external entities are never read', () {
      final secret = File('${Directory.systemTemp.path}/alert_hf_secret')
        ..writeAsStringSync('SEGRETO');
      addTearDown(secret.deleteSync);
      final news = feed(
        '<!DOCTYPE rss [<!ENTITY e SYSTEM "${secret.uri}">]>'
        '${rss('<title>a &e; b</title>')}',
      ).single;
      expect(news.title, isNot(contains('SEGRETO')));
    });

    test('nested entities do not blow up', () {
      final entities = [
        '<!ENTITY a0 "aaaaaaaaaa">',
        for (var i = 1; i < 12; i++) '<!ENTITY a$i "${'&a${i - 1};' * 10}">',
      ].join();
      final news = feed(
        '<!DOCTYPE rss [$entities]>${rss('<title>&a11;</title>')}',
      ).single;
      expect(news.title.length, lessThan(100));
    });

    test('anything that is not a feed is refused', () {
      for (final body in [
        '',
        'ciao',
        '<html><body>Pagina</body></html>',
        '<svg/>',
        '{"a": 1}',
        '<rss><channel><item><title>a</title>',
        '%PDF-1.7',
        // Read by whole names, its items would look empty.
        '<a:feed xmlns:a="http://www.w3.org/2005/Atom"><a:entry/></a:feed>',
      ]) {
        expect(() => feed(body), refused, reason: body);
      }
      final png = Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0, 1, 2]);
      expect(() => parseResponse(SourceKind.feed, png), refused);
    });

    test('very deep XML is refused or read, without crashing', () {
      try {
        feed(rss('<a>' * 200000 + '</a>' * 200000));
      } on SourceException {
        // Refusing it is fine too.
      }
    });

    test('JSON of another shape is refused', () {
      for (final kind in [
        SourceKind.kev,
        SourceKind.nvd,
        SourceKind.hibp,
        SourceKind.githubAdvisories,
      ]) {
        for (final body in [
          '',
          'null',
          '{}',
          '[1]',
          '{"vulnerabilities": [{"cve": 3}]}',
          '<html/>',
        ]) {
          expect(
            () => parseResponse(kind, utf8.encode(body)),
            refused,
            reason: '$kind $body',
          );
        }
      }
    });
  });
}
