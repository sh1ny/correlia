import 'dart:io';

import 'package:test/test.dart';

import '../../support/child_server.dart';

void main() {
  group('isBindFailure', () {
    test('recognizes the fixed bind line for a port in use', () {
      for (final listener in ['api', 'web', 'insights']) {
        expect(
          isBindFailure(
            '[correlia] listener bind failed: $listener port 35585 '
            'address_in_use',
          ),
          isTrue,
          reason: listener,
        );
      }
    });

    test('does not retry unrelated startup failures', () {
      for (final output in [
        '',
        'Migration failed: incompatible schema',
        'ingest bootstrap: invalid configuration',
        '[correlia] listener bind failed: api port 80 permission_denied',
        '[correlia] listener bind failed: web port 8082 other',
        '[correlia] listener bind refused: api address not loopback',
        // The operating system's and the framework's own strings are no
        // longer the evidence.
        'ERROR: Failed to bind socket, port 35585 may already be in use.',
        'SocketException: Failed to create server socket (OS Error: Address already in use, errno = 98), address = ::',
      ]) {
        expect(isBindFailure(output), isFalse, reason: output);
      }
    });
  });

  group('ownsListeningSocket', () {
    const header =
        ' sl local_address rem_address st tx_queue rx_queue tr tm->when retrnsmt uid timeout inode\n';
    const ipv4 =
        '0: 0100007F:8ADF 00000000:0000 0A 00000000:00000000 00:00000000 00000000 1000 0 12345 1';
    const ipv6 =
        '1: 00000000000000000000000000000000:8ADF 00000000000000000000000000000000:0000 0A 00000000:00000000 00:00000000 00000000 1000 0 67890 1';

    test('matches IPv4 and IPv6 listening inodes owned by the process', () {
      expect(
        ownsListeningSocket(35551, '$header$ipv4', header, {'socket:[12345]'}),
        isTrue,
      );
      expect(
        ownsListeningSocket(35551, header, '$header$ipv6', {'socket:[67890]'}),
        isTrue,
      );
    });

    test('rejects another owner, another port and a non-listening socket', () {
      expect(
        ownsListeningSocket(35551, '$header$ipv4', '', {'socket:[99999]'}),
        isFalse,
      );
      expect(
        ownsListeningSocket(35552, '$header$ipv4', '', {'socket:[12345]'}),
        isFalse,
      );
      expect(
        ownsListeningSocket(35551, ipv4.replaceFirst(' 0A ', ' 01 '), '', {
          'socket:[12345]',
        }),
        isFalse,
      );
    });

    test('ignores headers, empty and malformed entries', () {
      expect(
        ownsListeningSocket(35551, '$header\nbad entry\n', '', {
          'socket:[12345]',
        }),
        isFalse,
      );
    });
  });

  test('a vanished descriptor does not hide a live listener', () async {
    final scratch = Directory.systemTemp.createTempSync('correlia-proc-fd-');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(listener.close);
    final port = listener.port;
    final fd = File('${scratch.path}/unrelated').openSync(mode: FileMode.write);
    final List<FileSystemEntity> entries;
    try {
      entries = Directory('/proc/self/fd').listSync(followLinks: false);
    } finally {
      fd.closeSync();
    }

    final links = entries.whereType<Link>();
    final tcp = File('/proc/net/tcp').readAsStringSync();
    final tcp6 = File('/proc/net/tcp6').readAsStringSync();
    final live = readSocketDescriptors(links);
    expect(live.vanished, greaterThan(0));
    expect(ownsListeningSocket(port, tcp, tcp6, live.targets), isTrue);

    await listener.close();
    final closed = readSocketDescriptors(links);
    expect(ownsListeningSocket(port, tcp, tcp6, closed.targets), isFalse);
  });
}
