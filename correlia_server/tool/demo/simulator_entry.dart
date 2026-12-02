import 'dart:io';

import 'package:correlia_client/correlia_client.dart';

import '../simulate.dart' show runSimulator;
import 'owned_http.dart';

/// Runs the public simulator implementation for one verified demo server.
Future<void> main(List<String> arguments) async {
  if (arguments case [final pid, final started, final api, ...final args]) {
    final owner = LinuxProcess(int.parse(pid), int.parse(started));
    final transport = OwnedHttpClient(owner, {Uri.parse(api)});
    try {
      await runSimulator(
        args,
        connect: (server) => Client(server, httpClientOverride: transport),
      );
    } finally {
      transport.close();
    }
    return;
  }
  stderr.writeln('The demo simulator requires an owned Serverpod attempt.');
  exitCode = 64;
}
