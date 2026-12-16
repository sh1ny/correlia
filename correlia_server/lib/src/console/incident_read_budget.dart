import 'dart:async';

import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';

const _limit = Duration(seconds: 2);

IncidentConsoleException _readFailed() =>
    IncidentConsoleException(code: 'console_read_failed');

/// Admits at most two incident reads, without an application wait queue.
final class IncidentReadBudget {
  /// Uses a controllable deadline clock in PostgreSQL tests.
  IncidentReadBudget({this.elapsedForTest});

  /// Replaces the deadline clock and uses only generous backend hang guards.
  final Duration Function()? elapsedForTest;
  int _admitted = 0;

  /// Runs [read] in one read-only database view within the shared deadline.
  Future<T> run<T>(
    Session request,
    Future<T> Function(IncidentReadSql) read,
  ) async {
    if (_admitted == 2) {
      throw IncidentConsoleException(code: 'console_read_busy');
    }
    _admitted++;
    final watch = Stopwatch()..start();
    final elapsed = elapsedForTest ?? () => watch.elapsed;
    final failed = Completer<T>();
    var expired = false;
    final timer = elapsedForTest == null
        ? Timer(_limit, () {
            expired = true;
            failed.completeError(_readFailed());
          })
        : null;
    Duration remaining() {
      final left = _limit - elapsed();
      if (expired || left <= Duration.zero) throw _readFailed();
      return left;
    }

    Future<T> execute() async {
      try {
        final pod = request.serverpod;
        return await pod.withSession((session) {
          remaining();
          return session.db.transaction(
            (tx) async {
              remaining();
              final sql = IncidentReadSql._(
                session,
                tx,
                remaining,
                elapsedForTest != null,
              );
              await sql._limits(readOnly: true);
              final data = await read(sql);
              remaining();
              return data;
            },
            settings: const TransactionSettings(
              isolationLevel: IsolationLevel.repeatableRead,
            ),
          );
        }, enableLogging: false);
      } on DatabaseException {
        throw _readFailed();
      } on TimeoutException {
        throw _readFailed();
      } on FormatException {
        throw _readFailed();
      } finally {
        _admitted--;
      }
    }

    try {
      // A late admission does not get to issue a read. Keep its slot until
      // the driver settles so timeouts cannot build a queue in the pool.
      final data = await Future.any([execute(), failed.future]);
      remaining();
      return data;
    } finally {
      timer?.cancel();
    }
  }
}

/// Parameterized statements from one read-only incident transaction.
final class IncidentReadSql {
  IncidentReadSql._(this._session, this._tx, this._remaining, this._test);

  final Session _session;
  final Transaction _tx;
  final Duration Function() _remaining;
  final bool _test;

  int get _driverSeconds => _test ? 240 : 3;

  Future<void> _limits({bool readOnly = false}) async {
    final left = _remaining();
    final milliseconds = _test ? 240000 : left.inMilliseconds;
    if (milliseconds == 0) throw _readFailed();
    await _session.db.unsafeSimpleExecute(
      '${readOnly ? 'SET TRANSACTION READ ONLY; ' : ''}'
      "SET LOCAL statement_timeout='${milliseconds}ms'; "
      "SET LOCAL idle_in_transaction_session_timeout='${milliseconds}ms'",
      transaction: _tx,
      timeoutInSeconds: _driverSeconds,
    );
    _remaining();
  }

  /// Reads one bounded result without advancing the transaction's deadline.
  Future<List<DatabaseResultRow>> query(
    String query, [
    Map<String, Object?>? parameters,
  ]) async {
    await _limits();
    final rows = await _session.db.unsafeQuery(
      query,
      parameters: parameters == null ? null : QueryParameters.named(parameters),
      transaction: _tx,
      timeoutInSeconds: _driverSeconds,
    );
    _remaining();
    return rows;
  }
}
