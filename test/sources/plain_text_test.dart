import 'package:alert_hf/sources/plain_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('drops tags and keeps words apart', () {
    expect(plainText('<p>Uno</p><p>due</p>'), 'Uno due');
    expect(plainText('a<br/>b\n\n  c'), 'a b c');
    expect(plainText('<a href="https://x.it">link</a>'), 'link');
  });

  test('decodes entities, named and numeric', () {
    expect(
      plainText('l&#8217;attacco &amp; l&#x27;altro'),
      "l’attacco & l'altro",
    );
    expect(plainText('citt&agrave;&nbsp;&rsquo;'), 'città ’');
    // Unknown names and impossible characters stay as they are written.
    expect(
      plainText('&boh; &#99999999; &#xD800;'),
      '&boh; &#99999999; &#xD800;',
    );
  });

  test('drops scripts, styles and comments with their content', () {
    expect(plainText('a<script>alert(1)</script>b'), 'a b');
    expect(plainText('a<STYLE type="x">p{}</style >b'), 'a b');
    expect(plainText('a<!-- <b>no</b> -->b'), 'a b');
    expect(plainText('a<script>never closed'), 'a');
  });

  test('leaves alone a "<" that opens no tag', () {
    expect(plainText('versioni < 2.0 e > 1'), 'versioni < 2.0 e > 1');
    expect(plainText('a <b'), 'a <b');
  });

  test('an escaped tag is text, not a tag', () {
    expect(plainText('&lt;script&gt; nel nome'), '<script> nel nome');
  });

  test('drops the characters that deceive, even when they are escaped', () {
    // Turned around, "gpj.exe" would be read "exe.jpg".
    expect(plainText('a\u202Egpj.exe'), 'agpj.exe');
    expect(plainText('a&#x202E;b&#8203;c'), 'abc');
    expect(plainText('a\u200B b \uFEFF c\uFEFFd'), 'a b cd');
    for (final code in [
      0, 0x08, 0x1b, 0x7f, 0x9f, 0x200b, 0x200e, 0x200f, 0x202a, 0x202e, //
      0x2060, 0x2061, 0x2062, 0x2063, 0x2064, 0x2066, 0x2069, 0xfeff,
    ]) {
      final text = 'a${String.fromCharCode(code)}b';
      expect(withoutDeceptive(text), 'ab', reason: '$code');
    }
  });

  test('keeps new lines, and the characters that emojis are made of', () {
    const text = 'a\n\tb 👨\u200D👩\u200D👧 🏴‍☠️ می\u200Cخواهم';
    expect(withoutDeceptive(text), text);
    expect(plainText('👨\u200D👩\u200D👧'), '👨\u200D👩\u200D👧');
  });

  test('stays fast on hostile text', () {
    final time = Stopwatch()..start();
    plainText('<script' * 300000);
    plainText('<a' * 1000000);
    plainText('<!--' * 500000);
    plainText('&' * 2000000);
    expect(time.elapsed, lessThan(const Duration(seconds: 5)));
  });
}
