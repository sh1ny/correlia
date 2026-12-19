import 'dart:async';
import 'dart:io';

import 'package:correlia_server/src/access/loopback_bind.dart';
import 'package:test/test.dart';

/// A non-loopback address of this host in [type], or a documentation
/// address when the host has none; a probe reaches neither listener.
Future<InternetAddress> _foreign(InternetAddressType type) async {
  for (final interface in await NetworkInterface.list(type: type)) {
    for (final address in interface.addresses) {
      if (!address.isLoopback && !address.isLinkLocal) return address;
    }
  }
  return type == InternetAddressType.IPv4
      ? InternetAddress('192.0.2.1')
      : InternetAddress('2001:db8::1');
}

/// A port that was free on loopback a moment ago.
Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

/// Whether a TCP connection to [address]:[port] completes.
Future<bool> _connects(InternetAddress address, int port) async {
  try {
    final socket = await Socket.connect(
      address,
      port,
      timeout: const Duration(milliseconds: 300),
    );
    socket.destroy();
    return true;
  } on SocketException {
    return false;
  }
}

void main() {
  test('MA9 another machine cannot connect', () async {
    final foreign = await _foreign(InternetAddressType.IPv4);
    final lines = <String>[];
    final guard = LoopbackBindGuard(
      ports: const {
        ListenerKind.api: 0,
        ListenerKind.web: 0,
        ListenerKind.insights: 0,
      },
      log: lines.add,
    );
    final servers = await guard.run(
      () async => [
        // The framework binds every listener on the IPv6 wildcard.
        for (var i = 0; i < 3; i++)
          await HttpServer.bind(InternetAddress.anyIPv6, 0),
      ],
    );
    try {
      expect(guard.bound.keys, [
        ListenerKind.insights,
        ListenerKind.api,
        ListenerKind.web,
      ]);
      for (final server in servers) {
        server.listen((request) async {
          request.response.statusCode = 204;
          await request.response.close();
        });
        expect(server.address.address, '127.0.0.1');
        expect(await _connects(foreign, server.port), isFalse);
        final client = HttpClient();
        try {
          final request = await client.get('127.0.0.1', server.port, '/');
          expect((await request.close()).statusCode, 204);
        } finally {
          client.close(force: true);
        }
      }
      expect(guard.notLoopback(), isEmpty);
      expect(lines, isEmpty);
    } finally {
      for (final server in servers) {
        await server.close(force: true);
      }
    }
  });

  test('MA9b a listener configured for another address', () async {
    for (final type in [InternetAddressType.IPv4, InternetAddressType.IPv6]) {
      final foreign = await _foreign(type);
      for (final listener in ListenerKind.values) {
        final label = '${listener.name} on ${type.name}';
        final port = await _freePort();
        final lines = <String>[];
        final guard = LoopbackBindGuard(
          ports: {for (final kind in ListenerKind.values) kind: 0}
            ..[listener] = port,
          addresses: {listener: foreign},
          log: lines.add,
        );

        // The probe runs from before the start until after it failed.
        var probing = true;
        var connected = false;
        final probe = () async {
          while (probing) {
            connected = connected || await _connects(foreign, port);
            await Future<void>.delayed(Duration.zero);
          }
          connected = connected || await _connects(foreign, port);
        }();

        final started = guard.run(() async {
          final servers = <HttpServer>[];
          try {
            for (final _ in ListenerKind.values) {
              servers.add(await HttpServer.bind(InternetAddress.anyIPv6, port));
            }
          } finally {
            for (final server in servers) {
              await server.close(force: true);
            }
          }
        });
        await expectLater(
          started,
          throwsA(
            isA<ListenerNotLoopback>().having(
              (e) => e.listener,
              'listener',
              listener,
            ),
          ),
          reason: label,
        );
        probing = false;
        await probe;
        expect(connected, isFalse, reason: label);
        expect(lines, [
          'listener bind refused: ${listener.name} address not loopback',
        ], reason: label);
        expect(guard.bound, isNot(contains(listener)), reason: label);
      }
    }
  });

  test('a bind on a taken port logs the fixed bind line', () async {
    // Held on the dual-stack wildcard, so the operating system, not the
    // VM's own duplicate check, refuses the loopback bind.
    final held = await ServerSocket.bind(InternetAddress.anyIPv6, 0);
    try {
      final lines = <String>[];
      final guard = LoopbackBindGuard(
        ports: {ListenerKind.api: held.port},
        log: lines.add,
      );
      await expectLater(
        guard.run(() => HttpServer.bind(InternetAddress.anyIPv6, held.port)),
        throwsA(isA<SocketException>()),
      );
      expect(lines, [
        'listener bind failed: api port ${held.port} address_in_use',
      ]);
    } finally {
      await held.close();
    }
  });
}
