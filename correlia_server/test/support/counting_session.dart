import 'package:serverpod/serverpod.dart';

/// Counts SQL calls on a single load worker without retaining query text.
final class CountingSession extends InternalSession {
  CountingSession(Session source)
    : super(server: source.server, enableLogging: false);

  int statements = 0;
  int limits = 0;

  @override
  void Function({
    required String query,
    required Duration duration,
    required int? numRowsAffected,
    required String? error,
    required StackTrace stackTrace,
  })
  get logQuery =>
      ({
        required query,
        required duration,
        required numRowsAffected,
        required error,
        required stackTrace,
      }) {
        if (query.contains("set_config('statement_timeout'") ||
            query.startsWith('SET LOCAL lock_timeout')) {
          limits++;
        } else {
          statements++;
        }
      };
}
