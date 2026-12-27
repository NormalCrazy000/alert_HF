import 'dart:convert';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import '../filters/filter.dart';
import 'news.dart';
import 'plain_text.dart';
import 'source.dart';

/// What was in an answer: its news and how many there are in all the pages
/// together. Only NVD has more than one page.
typedef Parsed = ({List<News> news, int total});

/// Reads the news in the [body] of an answer from a source of this [kind].
///
/// Throws a [SourceException] if it is anything but what that kind sends.
Parsed parseResponse(SourceKind kind, Uint8List body, {String? charset}) {
  try {
    final text = _decodeText(body, charset);
    if (kind == SourceKind.nvd) return _parseNvd(jsonDecode(text) as Map);
    final news = switch (kind) {
      SourceKind.kev => _parseKev(jsonDecode(text) as Map),
      SourceKind.hibp => _parseHibp(jsonDecode(text) as List),
      SourceKind.githubAdvisories => _parseAdvisories(jsonDecode(text) as List),
      _ => _parseFeed(text),
    };
    return (news: news, total: news.length);
  } on SourceException {
    rethrow;
  } catch (_) {
    // Errors too, not only exceptions: what comes from outside can have any
    // shape, or be nested enough to exhaust the stack.
    throw const SourceException(SourceProblem.badFormat);
  }
}

/// Decodes [body] with the encoding in the header of the answer or, without
/// one, in the first line of the XML. UTF-8 if neither has it.
String _decodeText(Uint8List body, String? charset) {
  final start = latin1.decode(body.sublist(0, body.length.clamp(0, 100)));
  final declared = RegExp('<\\?xml[^>]*encoding=["\']([^"\']+)');
  final name = charset ?? declared.firstMatch(start)?[1]?.toLowerCase();
  return switch (name) {
    // As browsers do, all of them as the one of Windows: it is Latin-1 with
    // quotes and other signs in place of characters that nobody uses.
    'iso-8859-1' || 'iso-8859-15' || 'windows-1252' =>
      latin1
          .decode(body)
          .replaceAllMapped(
            RegExp('[\x80-\x9f]'),
            (match) => _windowsSigns[match[0]!.codeUnitAt(0) - 0x80],
          ),
    _ => utf8.decode(body, allowMalformed: true),
  };
}

/// The characters from 0x80 to 0x9f in the encoding of Windows. The five that
/// it leaves out are spaces.
const _windowsSigns = '€ ‚ƒ„…†‡ˆ‰Š‹Œ Ž  ‘’“”•–—˜™š›œ žŸ';

/// Reads an RSS, RDF or Atom feed.
///
/// The XML library never loads external entities, and leaves those it doesn't
/// know as they are written.
List<News> _parseFeed(String text) {
  final root = XmlDocument.parse(text).rootElement;
  // By whole names, as the fields of the items: with others in front, as
  // "atom:feed", the items would look empty.
  final items = switch (root.qualifiedName) {
    'rss' => root.childElements.expand((channel) => channel.childElements),
    'rdf:RDF' || 'feed' => root.childElements,
    _ => throw const SourceException(SourceProblem.notFeed),
  };
  return [
    for (final item in items)
      if (item.qualifiedName == 'item' || item.qualifiedName == 'entry')
        ?_parseItem(item),
  ];
}

/// Reads one item of a feed, or returns null if it has nothing to show.
News? _parseItem(XmlElement item) {
  /// The text of the first of [names] that has one. The names are whole, as
  /// "media:title" is the title of an image.
  String? child(List<String> names) {
    for (final name in names) {
      final text = item.getElement(name)?.innerText.trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    return null;
  }

  // Atom has the address in an attribute, and may have other links.
  final link =
      child(['link']) ??
      item
          .findElements('link')
          .where((e) => (e.getAttribute('rel') ?? 'alternate') == 'alternate')
          .firstOrNull
          ?.getAttribute('href');
  final title = _cut(plainText(child(['title']) ?? ''), 500);
  final id =
      child(['guid', 'id']) ?? item.getAttribute('rdf:about') ?? link ?? title;
  if (id.isEmpty) return null;
  final text = _cut(
    plainText(
      child(['description', 'summary', 'content:encoded', 'content']) ?? '',
    ),
    20000,
  );
  return News(
    id: id,
    title: title,
    text: text,
    link: _webLink(link),
    date: _parseDate(child(['pubDate', 'published', 'dc:date', 'updated'])),
    cves: _findCves('$title $text'),
  );
}

/// Returns the first [length] characters of [text]. Anyone can add a feed, and
/// texts of megabytes would freeze the screen.
///
/// It counts whole characters: half an emoji can't be shown.
String _cut(String text, int length) => text.length <= length
    ? text
    : String.fromCharCodes(text.runes.take(length));

/// Reads the catalog of CISA.
List<News> _parseKev(Map json) => [
  for (final item in (json['vulnerabilities'] as List).cast<Map>())
    News(
      id: item['cveID'] as String,
      title: withoutDeceptive(item['vulnerabilityName'] as String),
      // The filters look for names of companies and products, and the title
      // doesn't always have both.
      text: withoutDeceptive(
        '${item['vendorProject']} ${item['product']}. '
        '${item['shortDescription']}',
      ),
      link: _nvdPage(item['cveID'] as String),
      date: _parseDate(item['dateAdded'] as String),
      // It is what the catalog is about.
      exploited: true,
      cves: [item['cveID'] as String],
    ),
];

/// Reads a page of NVD.
Parsed _parseNvd(Map json) => (
  news: [
    for (final item in (json['vulnerabilities'] as List).cast<Map>())
      _parseCve(item['cve'] as Map),
  ],
  total: json['totalResults'] as int,
);

/// Reads one CVE of NVD. Its text is already plain: a "<script>" in there is
/// part of the description.
News _parseCve(Map cve) {
  final id = cve['id'] as String;
  final description = (cve['descriptions'] as List).cast<Map>().firstWhere(
    (d) => d['lang'] == 'en',
  );
  return News(
    id: id,
    title: withoutDeceptive(id),
    text: withoutDeceptive(description['value'] as String),
    link: _nvdPage(id),
    date: _parseDate(cve['published'] as String),
    severity: _highestSeverity(cve['metrics'] as Map? ?? const {}),
    // The day it entered the catalog of CISA, only for those in there.
    exploited: cve['cisaExploitAdd'] != null,
    cves: [id],
  );
}

/// Returns the highest severity in [metrics], which has one for each version of
/// CVSS and for each author. The highest, as an alert too many is better than a
/// missed one.
Severity? _highestSeverity(Map metrics) {
  Severity? highest;
  for (final MapEntry(:key, :value) in metrics.entries) {
    // There are other metrics, without a severity.
    if (!(key as String).startsWith('cvssMetric')) continue;
    for (final metric in (value as List).cast<Map>()) {
      // CVSS 2 has it outside of cvssData.
      final name =
          (metric['cvssData'] as Map)['baseSeverity'] ?? metric['baseSeverity'];
      final severity = switch (name) {
        'CRITICAL' => Severity.critical,
        'HIGH' => Severity.high,
        'MEDIUM' => Severity.medium,
        'LOW' || 'NONE' => Severity.low,
        _ => null,
      };
      if (severity != null && severity.index > (highest?.index ?? -1)) {
        highest = severity;
      }
    }
  }
  return highest;
}

/// Reads the breaches of Have I Been Pwned.
List<News> _parseHibp(List json) => [
  for (final item in json.cast<Map>())
    News(
      id: item['Name'] as String,
      title: withoutDeceptive(item['Title'] as String),
      // With the site, which the filters may look for.
      text: withoutDeceptive(
        '${plainText(item['Description'] as String)} ${item['Domain']}',
      ).trim(),
      link: Uri.https('haveibeenpwned.com', '/Breach/${item['Name']}'),
      date: _parseDate(item['AddedDate'] as String),
    ),
];

/// Reads the advisories of GitHub, but not those withdrawn. The description is
/// Markdown: a "<script>" in there is part of it.
List<News> _parseAdvisories(List json) => [
  for (final item in json.cast<Map>())
    if (item['withdrawn_at'] == null)
      News(
        id: item['ghsa_id'] as String,
        title: _cut(withoutDeceptive(item['summary'] as String), 500),
        // The packages come first, so that the cut leaves them: the filters
        // look for the name of their ecosystem.
        text: _cut(
          withoutDeceptive(
            [
              for (final entry in item['vulnerabilities'] as List)
                _describe(entry as Map),
              '\n${item['description'] ?? ''}',
            ].join('\n'),
          ).trim(),
          20000,
        ),
        link: _webLink(item['html_url'] as String),
        // Not when it was published, even weeks before: only from the review on
        // it is in the answers, and until then it is no old news.
        date: _parseDate(item['github_reviewed_at'] as String),
        severity: Severity.values.asNameMap()[item['severity']],
        cves: [?item['cve_id'] as String?],
      ),
];

/// Returns a line on one of the packages of an advisory, as
/// "npm axios: >= 1.0.0, < 1.2.0 (fixed in 1.2.0)".
String _describe(Map vulnerability) {
  final package = vulnerability['package'] as Map;
  final range = vulnerability['vulnerable_version_range'];
  final fixed = vulnerability['first_patched_version'];
  return '${package['ecosystem']} ${package['name']}'
      '${range == null ? '' : ': $range'}'
      '${fixed == null ? '' : ' (fixed in $fixed)'}';
}

/// The page of NVD about [cve].
Uri _nvdPage(String cve) => Uri.https('nvd.nist.gov', '/vuln/detail/$cve');

/// Returns [text] as a link if it leads to a web page. Others, as
/// "javascript:", are dropped.
Uri? _webLink(String? text) {
  final uri = Uri.tryParse(text ?? '');
  final isWeb = uri != null && (uri.isScheme('https') || uri.isScheme('http'));
  return isWeb && uri.host.isNotEmpty ? uri : null;
}

/// Returns the CVE codes in [text], each one once.
List<String> _findCves(String text) => RegExp(
  r'CVE-\d{4}-\d{4,}',
  caseSensitive: false,
).allMatches(text).map((m) => m[0]!.toUpperCase()).toSet().toList();

const _months = [
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', //
  'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
];

/// The time zones that RSS allows by name, and those of CERT-EU, in hours from
/// UTC.
const _zones = {
  'CET': 1, 'CEST': 2, //
  'EST': -5, 'EDT': -4, 'CST': -6, 'CDT': -5, //
  'MST': -7, 'MDT': -6, 'PST': -8, 'PDT': -7,
};

/// A date of RSS, as "Fri, 25 Dec 2026 10:15:48 +0000".
final _rssDate = RegExp(
  r'(\d{1,2}) ([A-Za-z]{3})[a-z]* (\d{4}) (\d{2}):(\d{2})(?::(\d{2}))?'
  r'(?: (?:([+-])(\d{2}):?(\d{2})|([A-Z]+)))?',
);

/// Reads a date as written in RSS or in ISO 8601, and returns it in UTC. Null
/// if it is neither.
DateTime? _parseDate(String? text) {
  if (text == null) return null;
  final match = _rssDate.firstMatch(text);
  final month = _months.indexOf(match?[2]!.toLowerCase() ?? '') + 1;
  if (match == null || month == 0) {
    final date = DateTime.tryParse(text);
    if (date == null || date.isUtc) return date;
    // Without a time zone Dart takes the one of the phone. NVD and
    // Cisco, which leave it out, mean UTC.
    return DateTime.tryParse('${text}Z') ??
        DateTime.utc(date.year, date.month, date.day);
  }
  final sign = match[7];
  final offset = sign == null
      ? Duration(hours: _zones[match[10]] ?? 0)
      : Duration(hours: int.parse(match[8]!), minutes: int.parse(match[9]!)) *
            (sign == '-' ? -1 : 1);
  return DateTime.utc(
    int.parse(match[3]!),
    month,
    int.parse(match[1]!),
    int.parse(match[4]!),
    int.parse(match[5]!),
    int.parse(match[6] ?? '0'),
  ).subtract(offset);
}
