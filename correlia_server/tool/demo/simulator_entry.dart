import 'dart:io';

import 'package:correlia_client/correlia_client.dart';

import '../simulate.dart' show runSimulator;
import 'owned_http.dart';
import 'private_server.dart' show demoSessionVariable;

/// Runs the public simulator implementation for one verified demo server, in
/// the session of the demo that started it.
Future<void> main(List<String> arguments) async {
  if (arguments case [final pid, final started, final api, ...final args]) {
    final owner = LinuxProcess(int.parse(pid), int.parse(started));
    final transport = OwnedHttpClient(owner, {Uri.parse(api)});
    try {
      await runSimulator(
        args,
        connect: (server) =>
            Client(server, httpClientOverride: transport)
              ..authKeyProvider = const _RunSession(),
      );
    } finally {
      transport.close();
    }
    return;
  }
  stderr.writeln('The demo simulator requires an owned Serverpod attempt.');
  exitCode = 64;
}

final class _RunSession implements ClientAuthKeyProvider {
  const _RunSession();

  @override
  Future<String?> get authHeaderValue async =>
      Platform.environment[demoSessionVariable];
}
