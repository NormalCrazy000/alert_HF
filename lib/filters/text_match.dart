/// Accented and special characters, by the plain ones they fold to.
///
/// It covers the languages of Europe written in Latin letters. Others, such as
/// Vietnamese, have accented letters that are not here and stay as they are.
const _variants = {
  // News often has the typographic apostrophe, phone keyboards the plain one.
  "'": '’‘ʼ',
  'a': 'àáâãäåāăąǎ',
  'ae': 'æ',
  'c': 'çćĉċč',
  'd': 'ďđð',
  'e': 'èéêëēĕėęě',
  'g': 'ĝğġģ',
  'h': 'ĥħ',
  'i': 'ìíîïĩīĭįıǐ',
  'j': 'ĵ',
  'k': 'ķ',
  'l': 'ĺļľŀł',
  'n': 'ñńņňŋ',
  'o': 'òóôõöøōŏőǒ',
  'oe': 'œ',
  'r': 'ŕŗř',
  's': 'śŝşšș',
  'ss': 'ß',
  't': 'ţťŧț',
  'th': 'þ',
  'u': 'ùúûüũūŭůűųǔ',
  'w': 'ŵ',
  'y': 'ýÿŷ',
  'z': 'źżž',
};

/// [_variants] turned around: from each special character to its plain form.
final _plain = {
  for (final MapEntry(key: plain, value: letters) in _variants.entries)
    for (final letter in letters.split('')) letter: plain,
};

/// The special characters above, plus accents stored as separate characters.
final _toFold = RegExp('[${_plain.keys.join()}]|[\u0300-\u036f]');

/// Returns [text] in lower case, without accents and with plain apostrophes,
/// ready to be compared.
String foldText(String text) => text.toLowerCase().replaceAllMapped(
  _toFold,
  // A separate accent has no plain form: it just goes away.
  (match) => _plain[match[0]] ?? '',
);

/// Builds a pattern that finds any of [words] as whole words.
///
/// It must be run on text that went through [foldText]. A word is whole when no
/// letter or digit touches it, so "nexi" is not found in "connexion". The usual
/// `\b` would not do: it fails around symbols, as in "c++".
RegExp wholeWords(Iterable<String> words) {
  // Without words the pattern would match everything: this one never matches.
  if (words.isEmpty) return RegExp('(?!)');
  final alternatives = words
      .map((w) => foldText(w).split(RegExp(r'\s+')).map(RegExp.escape))
      .map((parts) => parts.join(r'\s+'))
      .join('|');
  return RegExp(
    '(?<![\\p{L}\\p{N}])(?:$alternatives)(?![\\p{L}\\p{N}])',
    unicode: true,
  );
}
