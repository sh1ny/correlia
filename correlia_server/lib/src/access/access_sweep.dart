/// The access sweep (D20): expires sessions past their deadline, deletes
/// sessions ended more than 30 days ago and code rows that expired more
/// than a day ago, in batches.
library;

import 'dart:async';

import 'key_check.dart';
import 'key_watch.dart';
import 'session_store.dart';

/// The advisory lock that lets one sweep batch at a time do cleanup.
const accessSweepLockKey = 1129271940;

/// The most rows of each kind one batch expires or deletes.
const accessSweepBatch = 1000;

/// How long an ended session is kept.
const endedSessionKept = Duration(days: 30);

/// How long an expired code row is kept.
const expiredCodeKept = Duration(days: 1);

/// How often an api or all process sweeps.
const accessSweepInterval = Duration(minutes: 15);

/// How a sweep run ended.
sealed class SweepOutcome {
  const SweepOutcome(this.expired, this.deleted);

  /// Sessions this run ended as expired.
  final int expired;

  /// Sessions and code rows this run deleted.
  final int deleted;
}

/// Every batch committed and no eligible row was left.
final class SweepFinished extends SweepOutcome {
  /// A finished run.
  const SweepFinished(super.expired, super.deleted);
}

/// A batch lost the try-lock to another process's batch; this run stopped.
final class SweepYielded extends SweepOutcome {
  /// A run that gave way.
  const SweepYielded(super.expired, super.deleted);
}

/// A batch failed or its outcome is unknown; this run stopped and the
/// next one finds what is still eligible.
final class SweepStopped extends SweepOutcome {
  /// A run that stopped on [reason].
  const SweepStopped(super.expired, super.deleted, this.reason);

  /// The failure's class.
  final String reason;
}

/// The sweep of one process.
final class AccessSweep {
  /// A sweep whose batches each run in their own transaction of
  /// [transact]; [log] hears failed batches by class only.
  AccessSweep({
    required this.transact,
    required this.log,
    this.probe,
    this.batch = accessSweepBatch,
  });

  /// Runs one transaction; each batch is one.
  final Transact transact;

  /// Writes one log line.
  final void Function(String line) log;

  /// The test hook of the session writes.
  final SessionProbe? probe;

  /// The most rows of each kind a batch handles.
  final int batch;

  /// Runs batches until no eligible row is left, another process holds the
  /// sweep lock, or a batch fails.
  Future<SweepOutcome> run() async {
    var expired = 0;
    var deleted = 0;
    while (true) {
      final result = await transact<_Batch?>(_batch);
      switch (result) {
        case TxCommitted(value: null):
          return SweepYielded(expired, deleted);
        case TxCommitted(value: final done?):
          expired += done.expired;
          deleted += done.deleted;
          await probe?.call(SessionStep.sweepBatchCommitted);
          if (!done.full) return SweepFinished(expired, deleted);
        case TxRolledBack(:final error):
          log('Access sweep batch not committed: ${error.runtimeType}');
          return SweepStopped(expired, deleted, '${error.runtimeType}');
        case TxUnknown(:final error):
          log('Access sweep batch outcome unknown: ${error.runtimeType}');
          return SweepStopped(expired, deleted, '${error.runtimeType}');
      }
    }
  }

  /// One batch, or null when another batch holds the sweep lock.
  Future<_Batch?> _batch(SqlTx tx) async {
    final won = await tx.query(
      'SELECT pg_try_advisory_xact_lock($accessSweepLockKey)',
      const <String, Object?>{},
    );
    if (won.single[0] != true) {
      await probe?.call(SessionStep.sweepLockLost);
      return null;
    }
    await probe?.call(SessionStep.sweepLockWon);
    final candidates = await tx.query(
      '''
      WITH $clockSampleSql
      SELECT s.id, s."personId" FROM person_session s, t
      WHERE s."endedAt" IS NULL AND (
        s."lastUsedAt" <= t.now - make_interval(hours => 12)
        OR s."createdAt" <= t.now - make_interval(days => 7))
      ORDER BY s.id LIMIT @n
      ''',
      {'n': batch},
    );
    final ids = [for (final row in candidates) row[0]! as int];
    final people = {for (final row in candidates) row[1]! as int}.toList();
    var expired = 0;
    if (ids.isNotEmpty) {
      await probe?.call(SessionStep.sweepCandidatesRead);
      // People first, then their sessions, skipping whatever is busy (D18);
      // then one clock sample in the update, which re-checks every deadline
      // at its own statement (D11).
      final lockedPeople = await tx.query(
        '''
        SELECT id FROM person WHERE id = ANY(@people)
        ORDER BY id FOR UPDATE SKIP LOCKED
        ''',
        {'people': people},
      );
      final lockedSessions = await tx.query(
        '''
        SELECT id FROM person_session
        WHERE id = ANY(@ids) AND "personId" = ANY(@people)
          AND "endedAt" IS NULL
        ORDER BY id FOR UPDATE SKIP LOCKED
        ''',
        {
          'ids': ids,
          'people': [for (final row in lockedPeople) row[0]! as int],
        },
      );
      final locked = [for (final row in lockedSessions) row[0]! as int];
      if (locked.isNotEmpty) {
        final ended = await tx.query(
          '''
          WITH $clockSampleSql,
          ended AS (
            UPDATE person_session s
            SET "endedAt" = $sessionDeadlineSql, "endReason" = 'expired'
            FROM t
            WHERE s.id = ANY(@ids) AND s."endedAt" IS NULL
              AND $sessionDeadlineSql <= t.now
            RETURNING s.id, s."personId", s."endedAt"),
          events AS (
            INSERT INTO access_event ("occurredAt", kind, "actorRef",
              "subjectPersonId", "subjectSessionId", "eventCount", detail)
            SELECT "endedAt", '$sessionEndedEventKind', '$serverActor',
              "personId", id, 1, 'expired'
            FROM ended)
          SELECT count(*) FROM ended
          ''',
          {'ids': locked},
        );
        expired = ended.single[0]! as int;
      }
    }
    final sessions = await tx.query(
      '''
      WITH $clockSampleSql,
      gone AS (
        DELETE FROM person_session d USING t
        WHERE d.id IN (
          SELECT s.id FROM person_session s, t
          WHERE s."endedAt" < t.now - make_interval(days => @days)
          ORDER BY s."endedAt" LIMIT @n)
          -- Rechecked on the row it deletes: a row another transaction
          -- changed while this one waited for it is judged as it is now.
          AND d."endedAt" < t.now - make_interval(days => @days)
        RETURNING 1)
      SELECT count(*) FROM gone
      ''',
      {'days': endedSessionKept.inDays, 'n': batch},
    );
    final codes = await tx.query(
      '''
      WITH $clockSampleSql,
      gone AS (
        DELETE FROM sign_in_code d USING t
        WHERE d.id IN (
          SELECT c.id FROM sign_in_code c, t
          WHERE c."expiresAt" < t.now - make_interval(days => @days)
          ORDER BY c."expiresAt" LIMIT @n)
          -- Rechecked on the row it deletes: a request that replaced the
          -- code while this one waited keeps the row id, not the expiry.
          AND d."expiresAt" < t.now - make_interval(days => @days)
        RETURNING 1)
      SELECT count(*) FROM gone
      ''',
      {'days': expiredCodeKept.inDays, 'n': batch},
    );
    final deletedSessions = sessions.single[0]! as int;
    final deletedCodes = codes.single[0]! as int;
    return _Batch(
      expired: expired,
      deleted: deletedSessions + deletedCodes,
      // A full batch that ended nothing found only busy or refreshed rows:
      // the next sweep takes them, so this one does not spin on them.
      full:
          (ids.length == batch && expired > 0) ||
          deletedSessions == batch ||
          deletedCodes == batch,
    );
  }
}

final class _Batch {
  const _Batch({
    required this.expired,
    required this.deleted,
    required this.full,
  });

  final int expired;
  final int deleted;
  final bool full;
}

/// Runs [sweep] every [interval], skipping a tick while a run is still
/// going, until [stop].
final class AccessSweepSchedule {
  /// A schedule of [sweep].
  AccessSweepSchedule(this.sweep, {this.interval = accessSweepInterval});

  /// The sweep it runs.
  final AccessSweep sweep;

  /// The time between ticks.
  final Duration interval;

  Timer? _timer;
  Future<void>? _running;

  /// Starts the ticks; the first runs one [interval] from now.
  void start() {
    _timer ??= Timer.periodic(interval, (_) => tick());
  }

  /// Runs one sweep unless one is running; returns whether it started.
  bool tick() {
    if (_running != null) return false;
    _running = sweep
        .run()
        .then<void>(
          (_) {},
          onError: (Object error) {
            sweep.log('Access sweep failed: ${error.runtimeType}');
          },
        )
        .whenComplete(() => _running = null);
    return true;
  }

  /// Stops the ticks and waits for a running sweep.
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    await _running;
  }
}
