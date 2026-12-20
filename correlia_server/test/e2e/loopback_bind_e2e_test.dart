@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../support/access_process.dart';
import '../support/incident_operator_process.dart';

const _timeout = Timeout(Duration(minutes: 6));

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
  test(
    'MA9 another machine cannot connect to an api, all or worker process',
    () => withOperatorProcess((p) async {
      final foreign = [
        await _foreign(InternetAddressType.IPv4),
        await _foreign(InternetAddressType.IPv6),
      ];
      for (final role in ['api', 'all', 'worker']) {
        final child = await p.startAccess(role: role, mode: 'development');
        expect(child.output, contains('Run mode: development'), reason: role);
        final listeners = {
          'api': child.apiPort,
          'web': child.webPort,
          'insights': child.insightsPort,
        };
        for (final MapEntry(key: name, value: port) in listeners.entries) {
          final label = '$role $name';
          final bound = await listeningAddresses(port);
          expect(bound, isNotEmpty, reason: label);
          expect(bound.difference(loopbackHex), isEmpty, reason: label);
          for (final address in foreign) {
            expect(
              await _connects(address, port),
              isFalse,
              reason: '$label through ${address.address}',
            );
          }
          expect(
            await _connects(InternetAddress.loopbackIPv4, port),
            isTrue,
            reason: '$label on 127.0.0.1',
          );
        }
        // One process at a time serves this database's console (D29).
        expect(await child.closeStdin(), anyOf(0, 143), reason: child.output);
      }
    }),
    timeout: _timeout,
  );

  test(
    'MA9b a listener configured for another address stops the start',
    () => withOperatorProcess((p) async {
      for (final type in [InternetAddressType.IPv4, InternetAddressType.IPv6]) {
        final foreign = await _foreign(type);
        for (final (listener, block) in [
          ('api', 'apiServer'),
          ('web', 'webServer'),
          ('insights', 'insightsServer'),
        ]) {
          final label = '$listener on ${type.name}';
          final child = await p.startAccess(
            wait: false,
            overrides: {
              'CORRELIA_TEST_LISTEN_ADDRESSES': jsonEncode({
                block: foreign.address,
              }),
            },
          );
          final port = switch (listener) {
            'api' => child.apiPort,
            'web' => child.webPort,
            _ => child.insightsPort,
          };

          // The child binds only after its database is up; the probe runs
          // from now until the child has exited.
          var connected = false;
          var probing = true;
          final probe = () async {
            while (probing) {
              connected = connected || await _connects(foreign, port);
              await Future<void>.delayed(Duration.zero);
            }
            connected = connected || await _connects(foreign, port);
          }();
          // A process whose listeners came up starts its subsystems; the
          // test fails at once instead of waiting on a process held unready.
          final ready = child
              .waitForOutput(
                RegExp(r'\[correlia\] (Started |Ready to serve)'),
                timeout: null,
              )
              .then<int?>((_) => null, onError: (Object _) => -1);
          final code = await Future.any([child.exitCode, ready]);
          probing = false;
          await probe;

          expect(code, 1, reason: '$label\n${child.output}');
          await child.exitCode;
          expect(
            child.output,
            contains('listener bind refused: $listener address not loopback'),
            reason: label,
          );
          expect(
            child.output,
            isNot(contains(RegExp(r'\[correlia\] (Started |Ready to serve)'))),
            reason: label,
          );
          expect(connected, isFalse, reason: label);
        }
      }
    }),
    timeout: _timeout,
  );
}
