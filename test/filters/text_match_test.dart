import 'package:alert_hf/filters/text_match.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// Shorthand: does [word] appear in [text] as a whole word?
  bool found(String word, String text) =>
      wholeWords([word]).hasMatch(foldText(text));

  test('finds a word on its own, at the edges and next to punctuation', () {
    expect(found('nexi', 'nexi'), isTrue);
    expect(found('nexi', 'Attacco a Nexi, servizi fermi'), isTrue);
    expect(found('nexi', 'Attacco (nexi)'), isTrue);
    expect(found('nexi', 'nexi-pay violata'), isTrue);
    expect(found('nexi', "l'app di Nexi: dati rubati"), isTrue);
  });

  test('does not match inside longer words', () {
    expect(found('nexi', 'connexion refused'), isFalse);
    expect(found('nexi', 'nexit'), isFalse);
    expect(found('nexi', 'nexi2'), isFalse);
    // The neighbouring letter is accented: it is still a letter.
    expect(found('citt', 'città'), isFalse);
  });

  test('ignores case and accents, on both sides', () {
    expect(found('NEXI', 'nexi'), isTrue);
    expect(found('societa', 'La SOCIETÀ colpita'), isTrue);
    expect(found('società', 'La societa colpita'), isTrue);
    expect(found('Škoda', 'skoda'), isTrue);
    expect(found('Groß', 'GROSS'), isTrue);
  });

  test('ignores accents written as separate combining characters', () {
    expect(found('società', 'societa\u0300'), isTrue);
    expect(found('societa\u0300', 'società'), isTrue);
  });

  test('takes every kind of apostrophe as the same', () {
    expect(found("McDonald's", 'Attacco a McDonald\u2019s'), isTrue);
    expect(found('McDonald\u2019s', "Attacco a McDonald's"), isTrue);
  });

  test('matches phrases across any whitespace', () {
    expect(found('data breach', 'Data\n  breach confermato'), isTrue);
    expect(found('data breach', 'data e breach'), isFalse);
  });

  test('takes symbols literally', () {
    expect(found('c++', 'bug in C++ 20'), isTrue);
    expect(found('node.js', 'nodexjs'), isFalse);
    expect(found('.net', 'Microsoft .NET'), isTrue);
  });

  test('matches any of several words, and nothing for an empty list', () {
    expect(wholeWords(['nexi', 'ubuntu']).hasMatch('ubuntu 26'), isTrue);
    expect(wholeWords([]).hasMatch('anything'), isFalse);
    expect(wholeWords([]).hasMatch(''), isFalse);
  });
}
