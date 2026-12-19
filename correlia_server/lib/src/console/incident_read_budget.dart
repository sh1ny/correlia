import 'dart:async';

import 'package:serverpod/serverpod.dart';

import '../access/access_pool.dart';
import '../access/access_pools.dart';
import '../access/key_check.dart';
import '../access/key_watch.dart';
import '../access/sign_in_runtime.dart';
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
    final pools = SignInRuntime.poolsOf(request.serverpod);
    if (pools != null && elapsedForTest == null) {
      _admitted++;
      try {
        return await _onPlace(pools, request, read);
      } finally {
        _admitted--;
      }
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
              final sql = _ServerpodReadSql(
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

  /// Runs [read] on an incident-read place of the console pool, by the
  /// call's deadline counted from its access step (D28); the place's
  /// connection is discarded if the read has not settled by then.
  Future<T> _onPlace<T>(
    AccessPools pools,
    Session request,
    Future<T> Function(IncidentReadSql) read,
  ) async {
    final deadline =
        CallDeadlines.of(request) ?? CallDeadline(processNow, _limit);
    final result = await pools.places(PlaceKind.incidentRead).run(deadline, (
      tx,
    ) async {
      await tx.query(
        'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY',
      );
      if (AccessTestHooks.consoleReadStall case final stall?) {
        await tx.query('SELECT pg_sleep(@s)', {
          's': stall.inMilliseconds / 1000,
        });
      }
      return read(_PlaceReadSql(tx));
    });
    switch (result) {
      case TxCommitted(:final value):
        return value;
      case TxRolledBack(error: final IncidentConsoleException error) ||
          TxUnknown(error: final IncidentConsoleException error):
        throw error;
      case TxRolledBack() || TxUnknown():
        throw _readFailed();
    }
  }
}

/// Parameterized statements from one read-only incident transaction.
abstract interface class IncidentReadSql {
  /// Reads one bounded result.
  Future<List<SqlRow>> query(String query, [Map<String, Object?>? parameters]);
}

final class _PlaceReadSql implements IncidentReadSql {
  _PlaceReadSql(this._tx);

  final SqlTx _tx;

  @override
  Future<List<SqlRow>> query(
    String query, [
    Map<String, Object?>? parameters,
  ]) async => [
    for (final row in await _tx.query(query, parameters ?? const {}))
      row as SqlRow,
  ];
}

/// The statements of a read through Serverpod's pool, as tests that build
/// the endpoints directly use it.
final class _ServerpodReadSql implements IncidentReadSql {
  _ServerpodReadSql(this._session, this._tx, this._remaining, this._test);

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
  @override
  Future<List<SqlRow>> query(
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
    return [
      for (final row in rows)
        SqlRow.withColumns(row.toList(), row.toColumnMap()),
    ];
  }
}
