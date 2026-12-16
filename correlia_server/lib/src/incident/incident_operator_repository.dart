import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import 'incident_writer.dart';

const _workLimit = Duration(seconds: 10);

final class _Budget {
  _Budget(this.hangGuardForTest, this.elapsedForTest);

  final Duration? hangGuardForTest;
  Duration get limit => hangGuardForTest ?? _workLimit;
  int get querySeconds => hangGuardForTest?.inSeconds ?? 10;

  final Duration? Function()? elapsedForTest;
  final Stopwatch _watch = Stopwatch()..start();
  Duration get remaining => limit - (elapsedForTest?.call() ?? _watch.elapsed);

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
  OperatorTransaction._(this.session, this.transaction, this._budget);

  final Session session;
  final Transaction transaction;
  final _Budget _budget;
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
    final remaining = _budget.remaining.inMilliseconds;
    if (remaining < 2) {
      throw IncidentOperatorException(code: 'operator_deadline');
    }
    final fixtureMillis = _budget.hangGuardForTest?.inMilliseconds;
    final idle = fixtureMillis ?? (remaining ~/ 2).clamp(1, 1000);
    // Fail on PostgreSQL first, before a writer's five-second driver timeout.
    final statement = fixtureMillis ?? (remaining - idle).clamp(1, 4500);
    final lock = statement - 1 > 0 ? statement - 1 : 1;
    await session.db.unsafeSimpleExecute(
      "SET LOCAL statement_timeout='${statement}ms'; "
      "SET LOCAL lock_timeout='${lock}ms'; "
      "SET LOCAL idle_in_transaction_session_timeout='${idle}ms'",
      transaction: transaction,
      timeoutInSeconds: _budget.querySeconds,
    );
    _check();
  }

  /// Runs one statement without extending the request's time budget.
  Future<List<DatabaseResultRow>> query(
    String sql, [
    Map<String, Object?> parameters = const {},
  ]) async {
    await beforeQuery();
    final rows = await session.db.unsafeQuery(
      sql,
      parameters: QueryParameters.named(parameters),
      transaction: transaction,
      timeoutInSeconds: _budget.querySeconds,
    );
    _check();
    return rows;
  }
}

/// Executes one atomic incident action and keeps its exact committed reply.
final class IncidentOperatorRepository {
  IncidentOperatorRepository(
    this.session, {
    this.afterWriteForTest,
    this.elapsedForTest,
    this.limitForTest,
  });

  final Session session;

  /// A test barrier after all mutation work but before commit admission.
  final Future<void> Function(OperatorTransaction sql)? afterWriteForTest;

  /// The elapsed monotonic time for the test request, or null to use real time.
  final Duration? Function()? elapsedForTest;

  /// Replaces request and SQL limits for tests that release real lock waits.
  final Duration? limitForTest;

  /// Reserves [requestId] for [actor] and executes [apply] on a receipt miss.
  Future<IncidentActionResult> mutate(
    String actor,
    String requestId,
    List<Object?> normalized,
    Future<IncidentActionResult> Function(OperatorTransaction sql, DateTime now)
    apply,
  ) async {
    final budget = _Budget(limitForTest, elapsedForTest);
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
            final receipt = await _receipt(sql, match);
            if (receipt != null) return (receipt, false);
            final full =
                (await sql.query(
                  'SELECT correlia_disk_pressure()',
                )).single[0] ==
                true;
            // Another replica may have committed the receipt during sampling.
            return (full ? await _receipt(sql, match) : null, full);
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
            return (await _receipt(sql, match))!;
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
        throw _databaseFailure(error);
      } on IncidentOperatorException {
        rethrow;
      } catch (_) {
        if (budget.remaining <= Duration.zero) {
          throw IncidentOperatorException(code: 'operator_deadline');
        }
        // A failed commit reply can be ambiguous. Let the client retry the key.
        throw IncidentOperatorException(code: 'operations_unavailable');
      }
    }
  }

  Future<IncidentActionResult?> _receipt(
    OperatorTransaction sql,
    Map<String, Object?> match,
  ) async {
    final rows = await sql.query('''
      SELECT request_hash=@hash,result::text FROM incident_operator_requests
      WHERE actor_ref=@actor AND request_id=@request::uuid
    ''', match);
    if (rows.isEmpty) return null;
    final receipt = rows.single;
    if (receipt[0] != true) {
      throw IncidentOperatorException(code: 'idempotency_conflict');
    }
    return IncidentActionResult.fromJson(
      jsonDecode(receipt[1] as String) as Map<String, Object?>,
    );
  }

  Future<T> _transaction<T>(
    _Budget budget,
    Future<T> Function(OperatorTransaction) work,
  ) async {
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
        final sql = OperatorTransaction._(session, tx, budget);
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

  /// Returns a page of private notes and distinguishes an empty incident page
  /// from an unknown incident without a separate lookup.
  Future<IncidentOperatorNotesPage> listNotes(
    int id,
    int after,
    int limit,
  ) async {
    try {
      final rows = await session.db.unsafeQuery(
        '''
        SELECT n.note_version,n.actor_ref,n.created_at,n.body
        FROM incidents i LEFT JOIN LATERAL (
          SELECT note_version,actor_ref,created_at,body FROM incident_notes
          WHERE incident_id=i.id AND note_version>@after
          ORDER BY note_version LIMIT @take
        ) n ON true WHERE i.id=@id ORDER BY n.note_version
      ''',
        parameters: QueryParameters.named({
          'id': id,
          'after': after,
          'take': limit + 1,
        }),
        timeoutInSeconds: 5,
      );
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
      throw _databaseFailure(error);
    } on IncidentOperatorException {
      rethrow;
    } catch (_) {
      throw IncidentOperatorException(code: 'operations_unavailable');
    }
  }
}

IncidentOperatorException _databaseFailure(DatabaseQueryException error) =>
    IncidentOperatorException(
      code: switch (error.code) {
        '55P03' || '40P01' || '40001' => 'operator_busy',
        '57014' || '25P03' => 'operator_deadline',
        _ => 'operations_unavailable',
      },
    );
