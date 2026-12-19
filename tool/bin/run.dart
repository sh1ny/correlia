import 'dart:io';

import 'package:correlia_tool/correlia_tool.dart';

/// Starts the development server from the server package directory.
Future<void> main(List<String> args) async {
  exitCode = await withDevelopmentPlugins(
    Directory.current,
    Platform.environment,
    (path) async {
      final child = await Process.start(
        Platform.resolvedExecutable,
        ['run', 'bin/main.dart', ...args],
        mode: ProcessStartMode.inheritStdio,
        environment: {'CORRELIA_PLUGIN_DIR': path},
      );
      final signals = [
        for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint])
          signal.watch().listen(child.kill),
      ];
      try {
        return await child.exitCode;
      } finally {
        for (final signal in signals) {
          await signal.cancel();
        }
      }
    },
  );
}
