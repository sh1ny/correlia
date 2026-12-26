import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import '../people/people.dart';
import '../people/team_access.dart';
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
    this.access = const TeamAccess(),
    this.afterWriteForTest,
    this.elapsedForTest,
    this.limitForTest,
  });

  final Session session;

  /// The rules that decide which incidents the caller may use.
  final TeamAccess access;

  /// A test barrier after all mutation work but before commit admission.
  final Future<void> Function(OperatorTransaction sql)? afterWriteForTest;

  /// The elapsed monotonic time for the test request, or null to use real time.
  final Duration? Function()? elapsedForTest;

  /// Replaces request and SQL limits for tests that release real lock waits.
  final Duration? limitForTest;

  /// Refuses a call whose input is malformed.
  ///
  /// A caller without operator rights anywhere learns nothing about the input.
  Future<Never> refuseInput() async {
    await _guarded(
      () async => _admitted(
        await session.db.unsafeQuery(
          '${access.decision} SELECT actor,refusal FROM decision',
          parameters: QueryParameters.named(
            TeamAccess.parameters(session, const []),
          ),
          timeoutInSeconds: 5,
        ),
      ),
    );
    throw IncidentOperatorException(code: 'invalid_input');
  }

  /// Reserves [requestId] for the caller and executes [apply] on a receipt
  /// miss.
  ///
  /// Before anything else, the first statement checks the caller's rights on
  /// all [incidents] the call names. They are not checked again, so a change of
  /// roles counts from the next call.
  Future<IncidentActionResult> mutate(
    List<int> incidents,
    String requestId,
    List<Object?> normalized,
    Future<IncidentActionResult> Function(
      OperatorTransaction sql,
      String actor,
      DateTime now,
    )
    apply,
  ) async {
    final budget = _Budget(limitForTest, elapsedForTest);
    final digest = Uint8List.fromList(
      sha256.convert(utf8.encode(jsonEncode(normalized))).bytes,
    );
    late final String actor;
    late final key = {'actor': actor, 'request': requestId};
    late final match = {...key, 'hash': digest};
    for (var attempt = 0; ; attempt++) {
      try {
        if (attempt == 0) {
          // Commit a refreshed sample even on refusal. Never hold its locks
          // while reserving a request or locking incidents.
          final (recorded, full) = await _transaction(budget, (sql) async {
            actor = _admitted(
              await sql.query(
                '${access.decision} SELECT actor,refusal FROM decision',
                TeamAccess.parameters(session, incidents),
              ),
            );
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
          final result = await apply(sql, actor, now);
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
      } on NotAuthorizedException {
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

  /// Returns a page of private notes, which one statement reads only for a
  /// caller who may act on the incident.
  Future<IncidentOperatorNotesPage> listNotes(int id, int after, int limit) =>
      _guarded(() async {
        final rows = await session.db.unsafeQuery(
          '''
          ${access.decision}
          SELECT d.actor,d.refusal,
            n.note_version,n.actor_ref,n.created_at,n.body
          FROM decision d LEFT JOIN LATERAL (
            SELECT note_version,actor_ref,created_at,body FROM incident_notes
            WHERE d.refusal IS NULL AND incident_id=@first
              AND note_version>@after
            ORDER BY note_version LIMIT @take
          ) n ON true ORDER BY n.note_version
          ''',
          parameters: QueryParameters.named({
            ...TeamAccess.parameters(session, [id]),
            'after': after,
            'take': limit + 1,
          }),
          timeoutInSeconds: 5,
        );
        _admitted(rows);
        final notes = <IncidentOperatorNote>[
          for (final row in rows.take(limit))
            if (row[2] case final int version)
              IncidentOperatorNote(
                incidentId: '$id',
                version: '$version',
                actor: row[3] as String,
                createdAt: row[4] as DateTime,
                body: row[5] as String,
              ),
        ];
        return IncidentOperatorNotesPage(
          notes: notes,
          nextVersion: rows.length > limit ? notes.last.version : null,
        );
      });

  /// Runs one [read] and hides what a failure says about the database.
  Future<T> _guarded<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on DatabaseQueryException catch (error) {
      throw _databaseFailure(error);
    } on IncidentOperatorException {
      rethrow;
    } on NotAuthorizedException {
      rethrow;
    } catch (_) {
      throw IncidentOperatorException(code: 'operations_unavailable');
    }
  }
}

/// The name records give the caller, from rows that start with the actor and
/// the refusal of a [TeamAccess.decision].
String _admitted(List<DatabaseResultRow> rows) {
  if (rows.isEmpty) throw People.notSignedIn;
  if (rows.first[1] case final String refusal) {
    throw IncidentOperatorException(code: refusal);
  }
  return rows.first[0] as String;
}

IncidentOperatorException _databaseFailure(DatabaseQueryException error) =>
    IncidentOperatorException(
      code: switch (error.code) {
        '55P03' || '40P01' || '40001' => 'operator_busy',
        '57014' || '25P03' => 'operator_deadline',
        _ => 'operations_unavailable',
      },
    );
