import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';

import 'package:postgres/postgres.dart' as pg;

import '../access/access_check.dart';
import '../access/access_pool.dart';
import '../access/access_pools.dart';
import '../access/key_watch.dart';
import '../access/pg_places.dart';
import '../access/sign_in_runtime.dart';
import '../db/sql_tx.dart';
import '../generated/protocol.dart';
import 'incident_writer.dart';

const _workLimit = Duration(seconds: 10);

/// A path of an incident action that reads its committed receipt or the
/// shared storage sample, in the order a call can take them.
enum OperatorReceiptPath {
  /// The first receipt lookup.
  lookup,

  /// The shared storage sample, after a lookup that missed.
  sample,

  /// The receipt lookup after a full sample.
  relookup,

  /// The receipt read after the request's insert met another's.
  insertConflict,
}

/// A test probe that runs as an incident action reaches a receipt path.
typedef OperatorReceiptProbe = Future<void> Function(OperatorReceiptPath path);

final class _Budget {
  _Budget(this.hangGuardForTest, this.elapsedForTest, [this.deadline]);

  final Duration? hangGuardForTest;
  Duration get limit => hangGuardForTest ?? _workLimit;
  int get querySeconds => hangGuardForTest?.inSeconds ?? 10;

  final Duration? Function()? elapsedForTest;

  /// The call's deadline, from its access step (D28); without one the
  /// budget starts with the repository's work.
  final CallDeadline? deadline;
  final Stopwatch _watch = Stopwatch()..start();
  Duration get remaining => switch ((deadline, elapsedForTest)) {
    (final call?, null) => call.remaining,
    _ => limit - (elapsedForTest?.call() ?? _watch.elapsed),
  };

  Duration check() {
    final left = remaining;
    if (left <= Duration.zero) {
      throw IncidentOperatorException(code: 'operator_deadline');
    }
    return left;
  }
}

/// Database work owned by one bounded attempt of an operator request.
final class OperatorTransaction {
  OperatorTransaction._(this.session, this.tx, this._budget, this._onPlace);

  final Session session;

  /// The transaction's statements.
  final SqlTx tx;
  final _Budget _budget;

  /// Whether [tx] runs on an operator place, whose batches install their
  /// own limits (D28).
  final bool _onPlace;
  final _finished = Completer<void>();

  /// Completes when the callback can no longer issue SQL.
  Future<void> get finished => _finished.future;

  void _check() {
    if (_finished.isCompleted) {
      throw IncidentOperatorException(code: 'operator_deadline');
    }
    _budget.check();
  }

  /// Refreshes the backend limits before each statement and checks cancellation.
  Future<void> beforeQuery() async {
    _check();
    if (_onPlace) return;
    final remaining = _budget.remaining.inMilliseconds;
    if (remaining < 2) {
      throw IncidentOperatorException(code: 'operator_deadline');
    }
    final fixtureMillis = _budget.hangGuardForTest?.inMilliseconds;
    final idle = fixtureMillis ?? (remaining ~/ 2).clamp(1, 1000);
    // Fail on PostgreSQL first, before a writer's five-second driver timeout.
    final statement = fixtureMillis ?? (remaining - idle).clamp(1, 4500);
    final lock = statement - 1 > 0 ? statement - 1 : 1;
    await tx.query(
      "SELECT set_config('statement_timeout', '${statement}ms', true), "
      "set_config('lock_timeout', '${lock}ms', true), "
      "set_config('idle_in_transaction_session_timeout', '${idle}ms', true)",
    );
    _check();
  }

  /// Runs one statement without extending the request's time budget.
  Future<List<SqlRow>> query(
    String sql, [
    Map<String, Object?> parameters = const {},
  ]) async {
    await beforeQuery();
    final rows = await tx.query(sql, parameters);
    _check();
    return [for (final row in rows) row as SqlRow];
  }
}

/// Executes one atomic incident action and keeps its exact committed reply.
final class IncidentOperatorRepository {
  IncidentOperatorRepository(
    this.session, {
    this.scope = ResourceScope.all,
    this.receiptProbeForTest,
    this.afterWriteForTest,
    this.elapsedForTest,
    this.limitForTest,
  });

  final Session session;

  /// The incidents the caller may see and act on (D9).
  final ResourceScope scope;

  /// A test probe at each receipt path, before its query.
  final OperatorReceiptProbe? receiptProbeForTest;

  /// A test barrier after all mutation work but before commit admission.
  final Future<void> Function(OperatorTransaction sql)? afterWriteForTest;

  /// The elapsed monotonic time for the test request, or null to use real time.
  final Duration? Function()? elapsedForTest;

  /// Replaces request and SQL limits for tests that release real lock waits.
  final Duration? limitForTest;

  /// Reserves [requestId] for [actor] and executes [apply] on a receipt miss.
  ///
  /// An incident of [inputs] outside the [scope] answers `not_found` before
  /// any receipt lookup or storage sample; a committed receipt whose result
  /// names an incident outside it answers `not_found` before it is replayed
  /// or compared.
  Future<IncidentActionResult> mutate(
    String actor,
    String requestId,
    List<Object?> normalized,
    Future<IncidentActionResult> Function(OperatorTransaction sql, DateTime now)
    apply, {
    required Iterable<int> inputs,
  }) async {
    if (!inputCovered(scope, inputs)) {
      throw IncidentOperatorException(code: 'not_found');
    }
    final budget = _Budget(
      limitForTest,
      elapsedForTest,
      CallDeadlines.of(session),
    );
    final digest = Uint8List.fromList(
      sha256.convert(utf8.encode(jsonEncode(normalized))).bytes,
    );
    final key = {'actor': actor, 'request': requestId};
    final match = {...key, 'hash': digest};
    for (var attempt = 0; ; attempt++) {
      try {
        if (attempt == 0) {
          // Commit a refreshed sample even on refusal. Never hold its locks
          // while reserving a request or locking incidents.
          final (recorded, full) = await _transaction(budget, (sql) async {
            final receipt = await _receipt(
              sql,
              match,
              OperatorReceiptPath.lookup,
            );
            if (receipt != null) return (receipt, false);
            await _reach(OperatorReceiptPath.sample);
            final full =
                (await sql.query(
                  'SELECT correlia_disk_pressure()',
                )).single[0] ==
                true;
            // Another replica may have committed the receipt during sampling.
            return (
              full
                  ? await _receipt(sql, match, OperatorReceiptPath.relookup)
                  : null,
              full,
            );
          });
          if (recorded != null) return recorded;
          if (full) throw IncidentOperatorException(code: 'storage_capacity');
        }
        return await _transaction(budget, (sql) async {
          final timing = (await sql.query(
            'SELECT clock_timestamp(),correlia_now()',
          )).single;
          final deadline = (timing[0] as DateTime).add(budget.check());
          final now = timing[1] as DateTime;
          final claimed = await sql.query(
            '''
            INSERT INTO incident_operator_requests(actor_ref,request_id,request_hash,created_at,deadline,writer_version)
            VALUES (@actor,@request::uuid,@hash,@now,@deadline,1)
            ON CONFLICT DO NOTHING RETURNING request_id
          ''',
            {...match, 'now': now, 'deadline': deadline},
          );
          if (claimed.isEmpty) {
            // READ COMMITTED gives this statement a new view after an in-flight
            // duplicate commits. Never evaluate current incident state on replay.
            return (await _receipt(
              sql,
              match,
              OperatorReceiptPath.insertConflict,
            ))!;
          }
          final result = await apply(sql, now);
          await sql.query(
            '''
            UPDATE incident_operator_requests SET result=@result::jsonb
            WHERE actor_ref=@actor AND request_id=@request::uuid
          ''',
            {...key, 'result': jsonEncode(result.toJson())},
          );
          await afterWriteForTest?.call(sql);
          return result;
        });
      } on IncidentWriteError catch (error) {
        if (error.code == 'lock_set_stale' && attempt < 2) continue;
        throw IncidentOperatorException(
          code: switch (error.code) {
            'lock_set_stale' => 'operator_busy',
            'not_found' ||
            'incident_closed' ||
            'already_closed' ||
            'stale_version' ||
            'incompatible_tenant' ||
            'incompatible_rule' ||
            'incident_not_open' ||
            'member_not_active' ||
            'last_active_member' ||
            'actor_required' => error.code,
            _ => 'operations_unavailable',
          },
        );
      } on DatabaseQueryException catch (error) {
        throw _databaseFailure(error.code);
      } on pg.ServerException catch (error) {
        throw _databaseFailure(error.code);
      } on IncidentOperatorException {
        rethrow;
      } on AccessBusy {
        throw IncidentOperatorException(code: 'operator_busy');
      } on DeadlineReached {
        throw IncidentOperatorException(code: 'operator_deadline');
      } catch (_) {
        if (budget.remaining <= Duration.zero) {
          throw IncidentOperatorException(code: 'operator_deadline');
        }
        // A failed commit reply can be ambiguous. Let the client retry the key.
        throw IncidentOperatorException(code: 'operations_unavailable');
      }
    }
  }

  Future<void> _reach(OperatorReceiptPath path) async {
    AccessTestHooks.trace?.call('operator receipt ${path.name}');
    await receiptProbeForTest?.call(path);
  }

  /// The committed receipt of [match], judged against [scope] before its
  /// result is replayed or its request hash compared.
  Future<IncidentActionResult?> _receipt(
    OperatorTransaction sql,
    Map<String, Object?> match,
    OperatorReceiptPath path,
  ) async {
    await _reach(path);
    final rows = await sql.query('''
      SELECT request_hash=@hash,result::text FROM incident_operator_requests
      WHERE actor_ref=@actor AND request_id=@request::uuid
    ''', match);
    if (rows.isEmpty) return null;
    final [matches, stored] = rows.single;
    final result = switch (stored) {
      final String json => IncidentActionResult.fromJson(
        jsonDecode(json) as Map<String, Object?>,
      ),
      _ => null,
    };
    // A receipt without a result names nothing the scope can be checked
    // against: only the scope all may compare it.
    final named = switch (result) {
      IncidentActionResult(:final incidentId, :final relatedIncidentId) => [
        int.parse(incidentId),
        if (relatedIncidentId != null) int.parse(relatedIncidentId),
      ],
      null => null,
    };
    final verdict = named == null && !scope.isAll
        ? ReceiptVerdict.notFound
        : judgeReceipt(
            scope,
            named: named ?? const [],
            hashMatches: matches == true,
          );
    return switch (verdict) {
      ReceiptVerdict.notFound => throw IncidentOperatorException(
        code: 'not_found',
      ),
      ReceiptVerdict.conflict => throw IncidentOperatorException(
        code: 'idempotency_conflict',
      ),
      ReceiptVerdict.replay => result,
    };
  }

  Future<T> _transaction<T>(
    _Budget budget,
    Future<T> Function(OperatorTransaction) work,
  ) async {
    final pools = SignInRuntime.poolsOf(session.serverpod);
    if (pools != null && budget.elapsedForTest == null) {
      return _onPlace(pools, budget, work);
    }
    var entered = false;
    final notAdmitted = Completer<T>();
    // Only the pool wait may time out outside the transaction. A late callback
    // must not issue SQL, and a live callback must await driver settlement.
    final admission = Timer(budget.check(), () {
      if (!entered) {
        notAdmitted.completeError(
          IncidentOperatorException(code: 'operator_deadline'),
        );
      }
    });
    try {
      final driver = session.db.transaction((tx) async {
        entered = true;
        final sql = OperatorTransaction._(
          session,
          ServerpodSqlTx(session, tx, timeoutInSeconds: budget.querySeconds),
          budget,
          false,
        );
        try {
          final remaining = budget.check();
          return await (() async {
            final value = await work(sql);
            await sql.beforeQuery();
            return value;
          })().timeout(
            remaining,
            onTimeout: () {
              throw IncidentOperatorException(code: 'operator_deadline');
            },
          );
        } finally {
          sql._finished.complete();
        }
      });
      return await Future.any([driver, notAdmitted.future]);
    } finally {
      admission.cancel();
    }
  }

  /// Runs [work] on an operator place of the console pool by the call's
  /// deadline (D28): the place's connection is discarded if the work has
  /// not settled by then, and a deadline after `COMMIT` was sent leaves the
  /// outcome unknown.
  Future<T> _onPlace<T>(
    AccessPools pools,
    _Budget budget,
    Future<T> Function(OperatorTransaction) work,
  ) async {
    final deadline =
        budget.deadline ?? CallDeadline(processNow, budget.remaining);
    OperatorTransaction? sql;
    final result = await pools.places(PlaceKind.operator).run(deadline, (
      tx,
    ) async {
      sql = OperatorTransaction._(session, tx, budget, true);
      try {
        return await work(sql!);
      } finally {
        sql!._finished.complete();
      }
    });
    switch (result) {
      case TxCommitted(:final value):
        return value;
      case TxRolledBack(:final error):
        throw error;
      case TxUnknown():
        // COMMIT was sent; the client retries the same request ID.
        throw IncidentOperatorException(code: 'operations_unavailable');
    }
  }

  /// Returns a page of private notes and distinguishes an empty incident page
  /// from an unknown incident without a separate lookup.
  Future<IncidentOperatorNotesPage> listNotes(
    int id,
    int after,
    int limit,
  ) async {
    // Notes belong to their incident: any scope but all finds none (D9).
    if (readsAsEmpty(scope)) {
      throw IncidentOperatorException(code: 'not_found');
    }
    const notesSql = '''
        SELECT n.note_version,n.actor_ref,n.created_at,n.body
        FROM incidents i LEFT JOIN LATERAL (
          SELECT note_version,actor_ref,created_at,body FROM incident_notes
          WHERE incident_id=i.id AND note_version>@after
          ORDER BY note_version LIMIT @take
        ) n ON true WHERE i.id=@id ORDER BY n.note_version
      ''';
    final parameters = {'id': id, 'after': after, 'take': limit + 1};
    try {
      final List<List<Object?>> rows;
      final pools = SignInRuntime.poolsOf(session.serverpod);
      if (pools == null) {
        rows = await session.db.unsafeQuery(
          notesSql,
          parameters: QueryParameters.named(parameters),
          timeoutInSeconds: _notesLimit.inSeconds,
        );
      } else {
        rows = await _notesOnPlace(pools, notesSql, parameters);
      }
      if (rows.isEmpty) throw IncidentOperatorException(code: 'not_found');
      final notes = <IncidentOperatorNote>[
        for (final row in rows.take(limit))
          if (row[0] case final int version)
            IncidentOperatorNote(
              incidentId: '$id',
              version: '$version',
              actor: row[1] as String,
              createdAt: row[2] as DateTime,
              body: row[3] as String,
            ),
      ];
      return IncidentOperatorNotesPage(
        notes: notes,
        nextVersion: rows.length > limit ? notes.last.version : null,
      );
    } on DatabaseQueryException catch (error) {
      throw _databaseFailure(error.code);
    } on IncidentOperatorException {
      rethrow;
    } catch (_) {
      throw IncidentOperatorException(code: 'operations_unavailable');
    }
  }

  /// The notes query on an operator place (D28): its own five-second
  /// limit, capped by what is left of the call's deadline.
  Future<List<List<Object?>>> _notesOnPlace(
    AccessPools pools,
    String sql,
    Map<String, Object?> parameters,
  ) async {
    final call = CallDeadlines.of(session);
    final ceiling = switch (call?.remaining) {
      final left? when left < _notesLimit => left,
      _ => _notesLimit,
    };
    AccessTestHooks.trace?.call('notes ceiling=${ceiling.inMilliseconds}ms');
    final stall = AccessTestHooks.notesStall;
    final result = await pools.places(PlaceKind.operator).run(
      CallDeadline(processNow, ceiling),
      (tx) async {
        if (stall != null) {
          // Test hook: the notes query's server-side work grows.
          await tx.query('SELECT pg_sleep(@s)', {
            's': stall.inMilliseconds / 1000,
          });
        }
        return tx.query(sql, parameters);
      },
    );
    switch (result) {
      case TxCommitted(:final value):
        return value;
      case TxRolledBack(error: pg.ServerException(:final code)):
        throw _databaseFailure(code);
      case TxRolledBack(:final error) when notAdmitted(error):
        throw IncidentOperatorException(code: 'operator_busy');
      case TxRolledBack():
        throw IncidentOperatorException(code: 'operator_deadline');
      case TxUnknown():
        throw IncidentOperatorException(code: 'operations_unavailable');
    }
  }
}

/// The notes query's own limit (D28 keeps it, capped by the deadline).
const _notesLimit = Duration(seconds: 5);

IncidentOperatorException _databaseFailure(String? code) =>
    IncidentOperatorException(
      code: switch (code) {
        '55P03' || '40P01' || '40001' => 'operator_busy',
        '57014' || '25P03' => 'operator_deadline',
        _ => 'operations_unavailable',
      },
    );
