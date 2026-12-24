import 'dart:io';

import 'package:correlia_server/src/generated/serverpod.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:correlia_server/src/runtime/serverpod_adapter.dart';
import 'package:test/test.dart';

ServerConfig _server(int port) => ServerConfig(
  port: port,
  publicHost: '127.0.0.1',
  publicPort: port,
  publicScheme: 'http',
);

/// The addresses and ports a started server asks the operating system for.
///
/// Every bind is refused, so no socket opens and the start fails.
Future<List<(String, int)>> _binds(String mode, [String? setting]) async {
  final options =
      ProcessOptions.parse(
            ['--mode', mode],
            environment: {'CORRELIA_LISTEN_ADDRESS': ?setting},
          )
          as ProcessOptions;
  final binds = <(String, int)>[];
  await IOOverrides.runZoned(
    () async {
      final adapter = ServerpodAdapter(
        Serverpod(
          const [],
          config: ServerpodConfig(
            apiServer: _server(18080),
            webServer: _server(18082),
          ),
          authenticationHandler: (_, _) async => null,
        ),
        listenAddress: options.listenAddress,
        startInGuardedZone: false,
      );
      await expectLater(adapter.start(), throwsA(isA<ExitException>()));
    },
    serverSocketBind:
        (address, port, {backlog = 0, v6Only = false, shared = false}) {
          binds.add(((address as InternetAddress).address, port));
          throw const SocketException('refused by the test');
        },
  );
  return binds;
}

void main() {
  test(
    'both listeners use the selected address and keep their ports',
    () async {
      for (final (mode, setting, address) in [
        ('production', null, '127.0.0.1'),
        ('production', '127.0.0.1', '127.0.0.1'),
        ('production', '0.0.0.0', '0.0.0.0'),
        // Other run modes keep Serverpod's own address.
        ('development', null, '::'),
      ]) {
        expect(await _binds(mode, setting), [
          (address, 18080),
          (address, 18082),
        ], reason: '$mode with $setting');
      }
    },
  );
}
