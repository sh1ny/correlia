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

/// Why both lists stop for good.
enum ConsoleStop {
  /// The server says that this session is over.
  ended,

  /// The server does not answer this console, whoever is signed in.
  refused,

  /// The page now belongs to another session, or to nobody.
  replaced,
}

/// The reason in [error] to stop both lists, or `null` if they may continue.
ConsoleStop? consoleStop(Object error) => switch (error) {
  ServerpodClientUnauthorized() => ConsoleStop.ended,
  _ when _starting(error) => null,
  ConsoleAccessDeniedException() ||
  ServerpodClientForbidden() => ConsoleStop.refused,
  _ => null,
};

/// Whether the server gave no answer, or said that it is not ready to.
bool consoleOffline(Object error) =>
    error is ServerpodClientNetworkException ||
    error is TimeoutException ||
    _starting(error);

/// Whether the server answered before its startup was complete.
bool _starting(Object error) =>
    error is ConsoleAccessDeniedException && error.message == 'server_starting';

/// The capped delay before the next connection attempt.
Duration consoleBackoff(int failures) =>
    Duration(seconds: const [1, 2, 4, 10][failures.clamp(0, 3)]);
