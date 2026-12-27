import 'package:alert_hf/data/database.dart';
import 'package:alert_hf/sources/sites.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('a site includes its subdomains, not the names that look like it', () {
    bool isOracle(String url) => isOnSites(Uri.parse(url), ['oracle.com']);
    expect(isOracle('https://oracle.com/a'), isTrue);
    expect(isOracle('https://WWW.Oracle.com'), isTrue);
    expect(isOracle('https://a.b.oracle.com'), isTrue);
    for (final other in [
      'https://falsooracle.com',
      'https://oracle.com.evil.example',
      'https://oracle.com@evil.example',
      r'https://evil.example\@oracle.com',
      'https://evil.example/oracle.com',
      'https://com',
    ]) {
      expect(isOracle(other), isFalse, reason: other);
    }
  });

  test('every default source has its sites, and is on one of them', () async {
    sqfliteFfiInit();
    final db = await openAppDatabase(databaseFactoryFfi, inMemoryDatabasePath);
    addTearDown(db.close);
    final sources = await SourceStore(db).all();
    expect(defaultSites.keys.toSet(), {for (final s in sources) s.key});
    for (final source in sources) {
      final sites = defaultSites[source.key]!;
      // Otherwise it would refuse its own address.
      expect(isOnSites(source.url, sites), isTrue, reason: source.key);
      expect(sitesOf(source.key, source.url), sites);
    }
  });

  test('a feed of the user has the site of its address', () {
    List<String> sites(String url) => sitesOf(url, Uri.parse(url));
    expect(sites('https://www.example.org/feed'), ['example.org']);
    expect(sites('https://blog.example.org/feed'), ['blog.example.org']);
    // Without its "www." it would include every Italian site.
    expect(sites('https://www.it/feed'), ['www.it']);
  });

  test('stays fast on hostile links', () {
    final time = Stopwatch()..start();
    for (final part in [
      '/',
      ';',
      '.',
      '%20',
      '.zip',
      '.zip/',
      '.zip;',
      '/%20',
      '/;',
    ]) {
      for (final end in ['x', '/x', ';x']) {
        isFile(Uri.parse('https://a.it/x.zip${part * 100000}$end'));
      }
    }
    expect(time.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('tells the files by the end of the path', () {
    for (final file in [
      'https://a.it/x.apk',
      'https://a.it/x.APK',
      'https://a.it/x%2Eapk',
      'https://a.it/x.%61pk',
      'https://a.it/%FF/x.exe',
      'https://a.it/x.apk?y=1#z',
      'https://a.it/x.tar.gz',
      'https://a.it/x.7z',
      // What follows doesn't stop a server from sending the file.
      'https://a.it/x.apk/',
      'https://a.it/x.apk.',
      'https://a.it/x.apk ',
      'https://a.it/x.apk%20%0A',
      'https://a.it/x.apk;v=1',
      'https://a.it/x.apk%20;v=1.2/',
      'https://a.it/x.apk/%20',
      'https://a.it/x.apk/;v=1',
      'https://a.it/x.apk/%20/.%0A;v=1/',
      'https://a.it/a/;n=x.apk',
    ]) {
      expect(isFile(Uri.parse(file)), isTrue, reason: file);
    }
    for (final page in [
      'https://a.it',
      'https://a.it/bollettino.pdf',
      'https://a.it/apk',
      'https://a.it/x.apk/note',
      'https://a.it/x.apk/details',
      'https://a.it/x.apk;v=1/details',
      'https://a.it/x.apk/details/;v=1',
      'https://a.it/x.apk%20note',
      'https://a.it/guide-to-zip',
      'https://a.it/bollettino.pdf;v=1',
      'https://a.it/x.apkfoo',
      'https://a.it/?file=x.apk',
      'https://zip.example.zip/',
    ]) {
      expect(isFile(Uri.parse(page)), isFalse, reason: page);
    }
  });
}
