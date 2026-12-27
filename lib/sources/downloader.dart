import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'news.dart';
import 'sites.dart';

/// The largest answer accepted, once decompressed: 10 MB.
const maxBodyBytes = 10 * 1024 * 1024;

/// How many redirects are followed.
const _maxRedirects = 5;

/// What came from an address.
class Download {
  /// Creates the result of a download.
  const Download({this.body, this.charset, this.etag, this.lastModified});

  /// The answer, or null if nothing changed since the last time.
  final Uint8List? body;

  /// The encoding stated in the header, in lower case.
  final String? charset;

  /// The version of the answer, to ask later only for a newer one.
  final String? etag;

  /// The date of the answer, with the same use as [etag].
  final String? lastModified;
}

/// Downloads the answers of the sources, within the limits of the app: only
/// text, only over HTTPS, and never too big or too slow.
class Downloader {
  /// Creates a downloader on a client, which must come from `publicClient`
  /// outside of the tests.
  Downloader(this._client, {this.timeout = const Duration(seconds: 30)});

  final http.Client _client;

  /// How long a download can take, redirects included.
  final Duration timeout;

  /// Downloads [url]. With [etag] and [lastModified], only if it changed since
  /// the answer that had them. With [sites], it never asks anything to others.
  ///
  /// Throws a [SourceException] if it can't.
  Future<Download> download(
    Uri url, {
    String? etag,
    String? lastModified,
    List<String>? sites,
  }) async {
    final abort = Completer<void>();
    final timer = Timer(timeout, abort.complete);
    const tooSlow = SourceException(SourceProblem.tooSlow);
    try {
      return await Future.any([
        _follow(url, etag, lastModified, sites, abort.future),
        // Aborting the request is not enough: it doesn't stop the search for
        // the address of the server.
        abort.future.then((_) => throw tooSlow),
      ]);
    } on SourceException {
      rethrow;
    } on Exception {
      if (abort.isCompleted) throw tooSlow;
      throw const SourceException(SourceProblem.unreachable);
    } finally {
      timer.cancel();
    }
  }

  /// Requests [url] and then the addresses it redirects to. The client could do
  /// it by itself, but would also follow those that are not HTTPS.
  Future<Download> _follow(
    Uri url,
    String? etag,
    String? lastModified,
    List<String>? sites,
    Future<void> abort,
  ) async {
    for (var redirects = 0; redirects <= _maxRedirects; redirects++) {
      if (!url.isScheme('https')) {
        throw const SourceException(SourceProblem.notHttps);
      }
      if (url.host.isEmpty) {
        throw const SourceException(SourceProblem.badRedirect);
      }
      if (sites != null && !isOnSites(url, sites)) {
        throw SourceException(SourceProblem.otherSite, url.host);
      }
      final request = http.AbortableRequest('GET', url, abortTrigger: abort)
        ..followRedirects = false
        ..headers.addAll({
          // Have I Been Pwned refuses requests without it.
          'user-agent': 'AlertHF/1.0',
          'if-none-match': ?etag,
          'if-modified-since': ?lastModified,
        });
      final response = await _client.send(request);
      if (response.statusCode == HttpStatus.ok) return _read(response);

      // The body is of no use: this closes the connection.
      await response.stream.listen(null).cancel();
      if (response.statusCode == HttpStatus.notModified) {
        return Download(etag: etag, lastModified: lastModified);
      }
      final location = response.headers['location'];
      if (response.statusCode ~/ 100 != 3 || location == null) {
        throw SourceException(
          SourceProblem.httpError,
          '${response.statusCode}',
        );
      }
      url = url.resolve(location);
    }
    throw const SourceException(SourceProblem.tooManyRedirects);
  }

  /// Reads the body of [response], if it is text and not too big.
  Future<Download> _read(http.StreamedResponse response) async {
    final [type, ...parameters] = (response.headers['content-type'] ?? '')
        .toLowerCase()
        .split(';');
    // Only a first check, before downloading: the header may be missing or
    // wrong, so the parsers have the last word.
    if (type.isNotEmpty && !type.contains(RegExp('^text/|xml|json'))) {
      await response.stream.listen(null).cancel();
      throw SourceException(SourceProblem.wrongType, type);
    }
    final body = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      body.add(chunk);
      if (body.length > maxBodyBytes) {
        throw const SourceException(SourceProblem.tooLarge);
      }
    }
    return Download(
      body: body.takeBytes(),
      charset: parameters
          .map((p) => p.trim().split('='))
          .where((p) => p.first == 'charset' && p.length == 2)
          .firstOrNull
          ?.last
          .replaceAll('"', ''),
      etag: response.headers['etag'],
      lastModified: response.headers['last-modified'],
    );
  }
}
