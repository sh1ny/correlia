import 'dart:io';

import 'package:serverpod/serverpod.dart' show DiagnosticEventHandler;

import 'role_runtime.dart';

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

  /// Records evidence for the returned or failed Serverpod shutdown.
  Future<void> afterShutdown(Object? shutdownError);
}
