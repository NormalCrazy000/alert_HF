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

  test('stays fast on hostile text', () {
    final time = Stopwatch()..start();
    plainText('<script' * 300000);
    plainText('<a' * 1000000);
    plainText('<!--' * 500000);
    plainText('&' * 2000000);
    expect(time.elapsed, lessThan(const Duration(seconds: 5)));
  });
}
