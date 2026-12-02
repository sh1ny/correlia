import 'dart:io';

import 'package:serverpod/serverpod.dart' show DiagnosticEventHandler;

import 'role_runtime.dart';

/// The complete stdin command that requests intentional demo shutdown at EOF.
const demoStopCommand = 'stop\n';

/// The private development demo's Serverpod directory and lifecycle evidence.
///
/// Ordinary `bin/main.dart` does not provide this hook. The entry point owns
/// shutdown and calls these hooks from its single shutdown path.
abstract interface class DemoLifecycle {
  /// Selects the explicit directory with the demo's private configuration.
  Directory get serverDirectory;

  /// Observes typed private startup diagnostics from Serverpod.
  DiagnosticEventHandler get diagnostics;

  /// Observes [start] and may witness resources before Serverpod shuts down.
  Future<void> beforeShutdown(StartResult start);

  /// Records shutdown evidence, including whether the lease requested it.
  Future<void> afterShutdown(
    Object? shutdownError, {
    required bool intentional,
  });
}
