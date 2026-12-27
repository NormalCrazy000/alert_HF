/// The named entities common in feeds. The others stay as they are written.
const _entities = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', //
  'agrave': 'à', 'egrave': 'è', 'eacute': 'é', 'igrave': 'ì', 'ograve': 'ò',
  'ugrave': 'ù', 'Agrave': 'À', 'Egrave': 'È', 'lsquo': '‘', 'rsquo': '’',
  'ldquo': '“', 'rdquo': '”', 'laquo': '«', 'raquo': '»', 'ndash': '–',
  'mdash': '—', 'hellip': '…', 'bull': '•', 'euro': '€', 'copy': '©',
  'reg': '®', 'trade': '™',
};

final _entity = RegExp(r'&(?:#(\d{1,8})|#[xX]([0-9a-fA-F]{1,6})|(\w{1,10}));');
final _tagStart = RegExp('[a-zA-Z/!?]');

/// The tags whose content is not text, by how they start and how they end.
final _hidden = {
  RegExp('<!--'): RegExp('-->'),
  RegExp('<script', caseSensitive: false): RegExp(
    '</script[^>]{0,20}>',
    caseSensitive: false,
  ),
  RegExp('<style', caseSensitive: false): RegExp(
    '</style[^>]{0,20}>',
    caseSensitive: false,
  ),
};

/// The control characters but the new lines and the tabs, those that turn around
/// the direction of the text and those that nobody sees. U+200C and U+200D are
/// not there: they are part of Persian words and of emojis.
final _deceptive = RegExp(
  '[\x00-\x08\x0e-\x1f\x7f-\x9f\u200b\u200e\u200f\u202a-\u202e'
  '\u2060-\u2064\u2066-\u2069\ufeff]',
);

/// Returns [text] without the characters that can make it look like another.
String withoutDeceptive(String text) => text.replaceAll(_deceptive, '');

/// Turns [html] into plain text: no tags, scripts, styles or comments, entities
/// decoded, deceptive characters dropped and every run of whitespace made into
/// one space.
///
/// It goes through the text once. The usual regular expressions on whole tags
/// would start over at each "<": a text made on purpose could keep them busy
/// for hours.
String plainText(String html) {
  final out = StringBuffer();
  var at = 0;
  while (at < html.length) {
    final open = html.indexOf('<', at);
    if (open < 0) break;
    out.write(html.substring(at, open));
    at = open;
    if (!html.startsWith(_tagStart, open + 1)) {
      // As in "versions < 2.0".
      out.write('<');
      at++;
      continue;
    }
    final end = _hidden.entries
        .where((tag) => html.startsWith(tag.key, open))
        .firstOrNull
        ?.value;
    if (end == null) {
      final close = html.indexOf('>', open);
      // No tag ends from here on: the rest is text.
      if (close < 0) break;
      at = close + 1;
    } else {
      // One that never ends hides all the rest.
      at = end.allMatches(html, open).firstOrNull?.end ?? html.length;
    }
    // "<p>one</p><p>two</p>" is two words.
    out.write(' ');
  }
  out.write(html.substring(at));
  // After the entities, which can hide those characters.
  return withoutDeceptive(out.toString().replaceAllMapped(_entity, _decode))
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Returns the character of the entity in [match], or the entity itself if it
/// is unknown.
String _decode(Match match) {
  final name = match[3];
  if (name != null) return _entities[name] ?? match[0]!;
  final code = match[1] != null
      ? int.parse(match[1]!)
      : int.parse(match[2]!, radix: 16);
  // Zero, surrogates and anything past the end are not characters.
  final valid =
      code > 0 && code <= 0x10ffff && (code < 0xd800 || code > 0xdfff);
  return valid ? String.fromCharCode(code) : match[0]!;
}
