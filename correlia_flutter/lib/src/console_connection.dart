import 'dart:async';

import 'package:correlia_client/correlia_client.dart';

/// The connection state of one console list.
enum ConsolePhase {
  loading('Connecting'),
  live('Live'),
  offline('Offline'),
  reconnecting('Reconnecting'),
  catchingUp('Catching up'),
  delayed('Delayed'),
  error('Error'),
  denied('No access');

  const ConsolePhase(this.label);

  /// The status word in the console bar.
  final String label;

  /// Whether this connection state carries a warning triangle.
  bool get warns => switch (this) {
    offline || error || denied => true,
    _ => false,
  };
}

/// Whether a generated transport or endpoint refused local access.
bool consoleDenied(Object error) => switch (error) {
  ConsoleAccessDeniedException() ||
  ServerpodClientUnauthorized() ||
  ServerpodClientForbidden() ||
  AccessRefused(reason: AccessRefusedReason.forbidden) => true,
  _ => false,
};

/// Whether no response was received from the server.
bool consoleOffline(Object error) =>
    error is ServerpodClientNetworkException || error is TimeoutException;

/// The capped delay before the next connection attempt.
Duration consoleBackoff(int failures) =>
    Duration(seconds: const [1, 2, 4, 10][failures.clamp(0, 3)]);
