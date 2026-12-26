import 'dart:io';

import 'package:alert_hf/sources/downloader.dart';
import 'package:alert_hf/sources/network.dart';
import 'package:alert_hf/sources/news.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tells public addresses from those of the local network', () {
    for (final address in [
      '8.8.8.8',
      '172.15.0.1',
      '172.32.0.1',
      '100.63.0.1',
      '2001:4860:4860::8888',
      // A public IPv4 as seen from a mobile network with only IPv6.
      '64:ff9b::808:808',
    ]) {
      expect(isPublic(InternetAddress(address)), isTrue, reason: address);
    }
    for (final address in [
      '0.0.0.0',
      '10.1.2.3',
      '100.64.0.1',
      '127.0.0.1',
      '169.254.169.254',
      '172.16.0.1',
      '172.31.255.255',
      '192.168.1.1',
      '224.0.0.1',
      '255.255.255.255',
      '::',
      '::1',
      'fe80::1',
      'fd00::1',
      'ff02::1',
      '::ffff:192.168.1.1',
      '64:ff9b::c0a8:101',
    ]) {
      expect(isPublic(InternetAddress(address)), isFalse, reason: address);
    }
  });

  test('never connects to the local network, by name or by address', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    var connections = 0;
    server.listen((socket) {
      connections++;
      socket.destroy();
    });

    final downloader = Downloader(publicClient());
    for (final host in ['127.0.0.1', 'localhost', '[::ffff:127.0.0.1]']) {
      await expectLater(
        downloader.download(Uri.parse('https://$host:${server.port}/')),
        throwsA(
          isA<SourceException>().having(
            (e) => e.problem,
            'problem',
            SourceProblem.localNetwork,
          ),
        ),
        reason: host,
      );
    }
    expect(connections, 0);
  });
}
