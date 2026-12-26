import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'news.dart';

/// Returns a client that never connects to the local network.
///
/// It checks the very addresses it connects to. Checking the name beforehand
/// would not be enough: a moment later it could lead elsewhere.
http.Client publicClient() => IOClient(
  HttpClient()
    // A proxy would connect on our behalf, without the check.
    ..findProxy = ((_) => 'DIRECT')
    ..connectionFactory = (url, _, _) async =>
        ConnectionTask.fromSocket(_connect(url), () {}),
);

/// Connects to the server of [url], trying its public addresses in turn.
Future<Socket> _connect(Uri url) async {
  final addresses = await InternetAddress.lookup(url.host);
  SocketException? failure;
  for (final address in addresses.where(isPublic)) {
    try {
      final socket = await Socket.connect(
        address,
        url.port,
        // Where IPv6 is there but broken its addresses never answer, and come
        // first. There may be 4 of them: all must fit in the time of a
        // download, and leave some to the good ones.
        timeout: const Duration(seconds: 3),
      );
      // The name, not the address, is what the certificate must match.
      return await SecureSocket.secure(socket, host: url.host);
    } on SocketException catch (e) {
      failure = e;
    }
  }
  throw failure ??
      const SourceException(
        'L\'indirizzo porta alla rete locale: non è consentito.',
      );
}

/// Whether [address] is on the internet, and not on this phone, on the local
/// network or reserved.
bool isPublic(InternetAddress address) {
  final bytes = address.rawAddress;
  if (bytes.length == 4) return _isPublicV4(bytes);
  // Two kinds of IPv6 addresses hold an IPv4 one in the last 4 bytes:
  // ::ffff:0:0/96 and 64:ff9b::/96. The second is how mobile networks with only
  // IPv6 reach the rest of the internet.
  final prefix = bytes.sublist(0, 12).join('.');
  if (prefix == '0.0.0.0.0.0.0.0.0.0.255.255' ||
      prefix == '0.100.255.155.0.0.0.0.0.0.0.0') {
    return _isPublicV4(bytes.sublist(12));
  }
  // The public addresses given out so far are all in 2000::/3.
  return bytes[0] & 0xe0 == 0x20;
}

/// [isPublic] for the 4 bytes of an IPv4 address.
bool _isPublicV4(List<int> bytes) => switch (bytes) {
  [0 || 10 || 127, ...] => false,
  [100, >= 64 && < 128, ...] => false,
  [169, 254, ...] => false,
  [172, >= 16 && < 32, ...] => false,
  [192, 0, 0, _] || [192, 168, ...] => false,
  [198, 18 || 19, ...] => false,
  // Multicast and reserved.
  _ => bytes[0] < 224,
};
