import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';

import '../correlation/correlation_document.dart';
import '../db/sql_tx.dart';
import '../correlation/correlation_evaluation.dart';
import '../incident/incident_input.dart';
import '../incident/incident_writer.dart';
import '../event/canonical_event.dart';
import '../event/cloud_event.dart';
import '../event/event_timestamp.dart';
import '../event/validation.dart';
import '../ingest/bootstrap.dart'
    show
        AlertmanagerSourceKind,
        GenericMapping,
        GenericPointer,
        GenericSourceKind,
        Icinga2SourceKind,
        maxDeliveriesPerOutput,
        SourceKind;
import '../ingest/icinga2/decoder.dart';
import '../ingest/source_decoder.dart';
import '../matcher/matcher_document.dart';
import '../matcher/matcher_evaluation.dart';
import '../matcher/matcher_regex_worker.dart';
import '../matcher/query_client.dart';
import '../output/incident_snapshot.dart';
import '../output/queue_intents.dart';
import '../runtime/process_options.dart';
import '../runtime/subsystem.dart';
import '../state/alert_state_service.dart';
import '../state/ordering_key.dart';
import '../state/transition.dart';
import '../state/write_pages.dart';
import 'row_decode.dart';

part 'query_lease.dart';
part 'incident_processing.dart';

/// Monotonic processing budget for a claimed raw row.
const pipelineRowDeadline = Duration(seconds: 10);

/// The most bytes one raw row's retained events and their copies may take.
///
/// The bound covers final payloads, including matcher-added routes,
/// diagnostics, replacements of staged quarantine payloads and incident copies.
const pipelineFanoutLimit = 16 * 1024 * 1024;

/// Evidence older than this relative to receipt is not applied.
const evidenceLatenessHorizon = Duration(days: 7);

/// The disposition of source evidence before observation deduplication.
enum EvidenceDisposition { ready, late, futureDated }

/// Applies the accepted future, skew and lateness policy without changing identity.
EvidenceDisposition classifyEvidence(EventTimestamp source, DateTime observed) {
  final observedMicros = observed.toUtc().microsecondsSinceEpoch;
  final sourceMicros = source.seconds * 1000000 + source.nanos ~/ 1000;
  final futureLimit = observedMicros + const Duration(hours: 24).inMicroseconds;
  if (sourceMicros > futureLimit ||
      (sourceMicros == futureLimit && source.nanos % 1000 != 0)) {
    return EvidenceDisposition.futureDated;
  }
  // The skew cap is later than observed time, so it cannot make evidence late.
  if (sourceMicros < observedMicros - evidenceLatenessHorizon.inMicroseconds) {
    return EvidenceDisposition.late;
  }
  return EvidenceDisposition.ready;
}

EventTimestamp _timestamp(DateTime value) =>
    EventTimestamp.parse(value.toUtc().toIso8601String());
DateTime _date(EventTimestamp value) => DateTime.fromMicrosecondsSinceEpoch(
  value.seconds * 1000000 + value.nanos ~/ 1000,
  isUtc: true,
);

/// Formats a warning without exposing sender-controlled names or values.
String formatUnknownFieldWarning(
  String source,
  List<String> names,
  int overflow,
) {
  final tags = names
      .map(
        (name) => sha256.convert(utf8.encode(name)).toString().substring(0, 12),
      )
      .join(',');
  return 'pipeline source=$source unknown_top_level_fields=${names.length + overflow} tags=$tags';
}

/// The documented field names of Alertmanager's payload and of the canonical
/// event, kept in a stored failure path of an Alertmanager source.
const _alertmanagerPathFields = {
  'body',
  'alerts',
  'version',
  'status',
  'receiver',
  'groupKey',
  'groupLabels',
  'routeLabels',
  'commonLabels',
  'commonAnnotations',
  'externalURL',
  'notification_reason',
  'truncatedAlerts',
  'labels',
  'annotations',
  'startsAt',
  'endsAt',
  'generatorURL',
  'fingerprint',
  'key',
  'identity_fields',
  'observation_key',
  'source_time',
  'reported_source_time',
};

/// The fields of the Icinga2 webhook document v1 and of the canonical event,
/// kept in a stored failure path of an Icinga2 source.
const _icinga2PathFields = {
  'body',
  'format',
  'object_type',
  'host',
  'service',
  'state',
  'state_type',
  'last_state_change',
  'output',
  'notification_type',
  'notification_author',
  'notification_comment',
  'notification_time',
  'labels',
  'annotations',
  'fingerprint',
  'key',
  'identity_fields',
  'observation_key',
  'source_time',
  'reported_source_time',
};

/// Renders a bounded validation path for storage. For generic sender errors,
/// [senderPath] only keeps array indexes and matching prefixes authored in
/// the pinned [mapping]. Canonical and legacy paths use a field allow-list.
String safeFailurePath(
  String path,
  SourceKind kind, {
  GenericMapping? mapping,
  List<EventPointerSegment>? senderPath,
}) {
  if (kind is GenericSourceKind && senderPath != null) {
    return boundedEventPointer(_safeGenericSegments(senderPath, mapping!));
  }
  final (fields, indexed) = switch (kind) {
    AlertmanagerSourceKind() => (
      _alertmanagerPathFields,
      RegExp(r'^alerts\[[0-9]{1,4}\]$'),
    ),
    Icinga2SourceKind() => (_icinga2PathFields, null),
    GenericSourceKind() => (const {'event', 'identity_fields'}, null),
  };
  final safe = path
      .split('.')
      .map(
        (part) => fields.contains(part) || (indexed?.hasMatch(part) ?? false)
            ? part
            : '*',
      )
      .join('.');
  return safe.length > 256 ? safe.substring(0, 256) : safe;
}

Iterable<EventPointerSegment> _safeGenericSegments(
  List<EventPointerSegment> path,
  GenericMapping mapping,
) sync* {
  final items = mapping.items?.segments;
  var inItems = items != null;
  var alertOffset = 0;
  final candidates = items == null
      ? mapping.alertPointers.toList()
      : <GenericPointer>[];
  for (var i = 0; i < path.length; i++) {
    final part = path[i];
    var authored = false;
    if (inItems) {
      if (i < items!.length) {
        authored = items[i] == part.token;
        if (!authored) inItems = false;
      } else {
        inItems = false;
        if (part.arrayIndex) {
          alertOffset = i + 1;
          candidates.addAll(mapping.alertPointers);
        }
      }
    } else if (candidates.isNotEmpty) {
      final depth = i - alertOffset;
      candidates.removeWhere(
        (p) => p.segments.length <= depth || p.segments[depth] != part.token,
      );
      authored = candidates.isNotEmpty;
    }
    yield (
      token: part.arrayIndex || authored ? part.token : '*',
      arrayIndex: part.arrayIndex,
    );
  }
}

final class _Raw {
  const _Raw(
    this.observed,
    this.id,
    this.source,
    this.pin,
    this.epoch,
    this.revision,
    this.legacyFailure,
    this.leased,
  );
  final DateTime observed;
  final String id;
  final String source;
  final String pin;
  final int epoch;
  final int revision;
  final bool legacyFailure;
  final bool leased;
  bool get replayed => epoch != 0;
  String get retryKey => '$id:$epoch';
}

final class _WideBusy implements Exception {
  const _WideBusy();
}

final class _OutputDeferral implements Exception {
  const _OutputDeferral(this.demands);

  final Map<String, ({int rows, int bytes})> demands;
}

// A statement can time out before PostgreSQL's lock timeout. A timeout
// while acquiring a lock is contention, not a failed processing attempt.
final class _PipelineLockWait implements Exception {
  const _PipelineLockWait([this.reason = 'lock_timeout']);
  final String reason;

  static Never throwFor(Object error, StackTrace stack) {
    if (error is TimeoutException ||
        (error is DatabaseQueryException && error.code == '57014')) {
      throw const _PipelineLockWait();
    }
    Error.throwWithStackTrace(error, stack);
  }
}

final class _Prepared {
  const _Prepared(
    this.event,
    this.disposition,
    this.payload,
    this.legacyLate,
    this.position,
  );
  final CanonicalEvent event;
  final EvidenceDisposition disposition;
  final Uint8List payload;
  final bool legacyLate;

  /// The event's position in its decoded batch.
  final int position;
}

typedef _Retained = ({
  _Prepared item,
  String disposition,
  DateTime observed,
  DateTime effective,
  String? stateOutcome,
  bool routes,
});

final class _ProcessingDeadlineExceeded implements Exception {
  const _ProcessingDeadlineExceeded();
}

final class _Deadline {
  _Deadline(this._testElapsed, {this.budget = pipelineRowDeadline})
    : _stopwatch = _testElapsed == null ? (Stopwatch()..start()) : null;

  final Duration budget;
  final Duration Function()? _testElapsed;
  final Stopwatch? _stopwatch;
  Duration elapsed() => _stopwatch?.elapsed ?? _testElapsed!();
  Duration get remaining => budget - elapsed();
  Duration waited = Duration.zero;
  Duration keyWait = Duration.zero;
  void addWait(Duration d) {
    final total = waited + d;
    final limit = elapsed();
    waited = total < limit ? total : limit;
  }

  bool incidentPossible = false;
  bool tookWideTurn = false;
  bool deferredWide = false;
  int regexHits = 0;
  int regexMisses = 0;
  Duration get optionalRemaining =>
      remaining - Duration(seconds: incidentPossible ? 8 : 2);

  void check() {
    if (remaining <= Duration.zero) {
      throw const _ProcessingDeadlineExceeded();
    }
  }

  int get remainingMillis {
    check();
    final left = remaining.inMilliseconds;
    return left < 5000 ? left.clamp(1, 5000) : 5000;
  }
}

/// Process-local counts recorded after a worker transaction commits.
final class PipelineCounters {
  int correlationRegexHits = 0;
  int correlationRegexMisses = 0;

  /// Durable retry records by fixed failure reason.
  final retryReasons = <String, int>{};

  /// Committed transient retries, which do not spend the internal budget.
  int transientRetries = 0;

  /// Committed internal attempts charged to the raw row.
  int internalAttempts = 0;
}

/// Owns the two durable claim phases for one database session.
final class PipelineRepository {
  /// Creates a repository with an injectable UTC clock and post-commit pin barrier.
  PipelineRepository(
    this.session, {
    DateTime Function()? clock,
    this.afterPin,
    this.afterClaim,
    this.afterKeyReservationForTest,
    this.afterGroupLocksForTest,
    this.groupLockHangGuardForTest,
    this.afterDiscoveryForTest,
    this.afterKeyProbeForTest,
    this.measuredGroupWaitForTest,
    this.jitter,
    this.elapsedForTest,
    this.afterOutputRefusalForTest,
    this.beforeOutputDeferralRetryForTest,
    this.beforeCapacityLockForTest,
    this.beforeOutboxCountLockForTest,
    this.beforeIntentWriteForTest,
    this.beforeEventWriteForTest,
    this.beforePendingCounterLockForTest,
    Map<String, int>? retryCounts,
    this.retryDelay,
    PipelineCounters? counters,
    this.stateSkewAllowance = skewAllowance,
    this.log,
    this.icinga2Decoder = decodeIcinga2Request,
    this.regexWorker,
    this.beforePinCommitForTest,
    this.beforeRecordErrorForTest,
    this.beforeSyncProgressLockForTest,
    this.fanoutLimitForTest,
    this.queryClient,
    this.leaseClockForTest,
    this.evaluationElapsedForTest,
    this.afterLeaseForTest,
    this.afterQueryInputsForTest,
    this.beforeLeaseLockForTest,
    this.beforeStagedPatchForTest,
  }) : clock = clock ?? DateTime.now,
       _turnClock = clock,
       _retryCounts = retryCounts ?? {},
       counters = counters ?? PipelineCounters();

  final Session session;
  final DateTime Function() clock;
  // Production workers share PostgreSQL time. Tests control both sides of
  // the gap with the same clock as scheduling and claim eligibility.
  final DateTime Function()? _turnClock;
  final Future<void> Function()? afterPin;

  /// Runs inside [processOne]'s transaction right after it claimed a row,
  /// before anything else; tests use it to hold that transaction open.
  final Future<void> Function()? afterClaim;

  /// Runs after inserting the key, before acquiring the alert.
  final Future<void> Function()? afterKeyReservationForTest;

  /// Test barrier after the ordered group locks and before the first alert lock.
  final Future<void> Function(Transaction)? afterGroupLocksForTest;

  /// Gives a fixture time to observe and release a held group lock.
  final Duration? groupLockHangGuardForTest;

  /// Lets an independent transaction change memberships before locking.
  final Future<void> Function(Transaction)? afterDiscoveryForTest;

  /// Runs after a timed-out key probe has rolled back.
  final Future<void> Function()? afterKeyProbeForTest;

  /// Supplies the duration of a witnessed bucket wait in deterministic tests.
  final Duration Function(Duration)? measuredGroupWaitForTest;

  /// A uniform sample from zero to one for retry scheduling.
  final double Function()? jitter;

  /// Test transaction elapsed time, independent of the worker receipt clock.
  final Duration Function()? elapsedForTest;

  /// Lets a fixture exhaust the remaining row deadline after a refusal.
  final void Function()? afterOutputRefusalForTest;

  /// Lets another worker process the row after a refusal rolls back.
  final Future<void> Function()? beforeOutputDeferralRetryForTest;

  /// Lets a fixture hold a capacity lock past the remaining SQL deadline.
  final Future<void> Function(Transaction)? beforeCapacityLockForTest;

  /// Lets a fixture expire the statement waiting for an outbox child count.
  final Future<void> Function(Transaction)? beforeOutboxCountLockForTest;

  /// Runs just before each outbox insert, after its locks are acquired.
  final Future<void> Function(Transaction)? beforeIntentWriteForTest;

  /// Lets a fixture expire a statement while the events parent is locked.
  final Future<void> Function(Transaction)? beforeEventWriteForTest;

  /// Lets a fixture expire the statement waiting for the pending counter.
  final Future<void> Function(Transaction)? beforePendingCounterLockForTest;
  final Map<String, int> _retryCounts;
  final Duration Function(int)? retryDelay;
  final PipelineCounters counters;
  final Duration stateSkewAllowance;

  /// The optional best-effort post-commit warning sink.
  final void Function(String)? log;

  /// The decoder of `icinga2` sources, the real one by default; `null` means
  /// that kind has no decoder.
  final KindDecoder? icinga2Decoder;

  /// The shared optional-regex worker, if the caller owns one.
  final MatcherRegexWorker? regexWorker;

  /// Fixture barrier after a pin is written but before its lock is released.
  final Future<void> Function(Transaction)? beforePinCommitForTest;

  /// Fixture barrier after the work rollback and before recording its error.
  final Future<void> Function()? beforeRecordErrorForTest;

  /// Observes the transaction immediately before updating sync progress.
  final Future<void> Function(Transaction)? beforeSyncProgressLockForTest;

  /// Fixture override for exact fanout boundary tests.
  final int? fanoutLimitForTest;

  /// The query client shared with the simulator in a running process.
  final MatcherQueryClient? queryClient;

  /// Controls lease time without changing the raw retry scheduling clock.
  final DateTime Function()? leaseClockForTest;

  /// Controls evaluation time independently of the fresh commit deadline.
  final Duration Function()? evaluationElapsedForTest;

  /// Observes the acquired lease outside any transaction.
  final Future<void> Function()? afterLeaseForTest;

  /// Identifies the completed input read transaction in test mode.
  final Future<void> Function(Transaction)? afterQueryInputsForTest;

  /// Observes the transaction about to acquire the raw lease fence.
  final Future<void> Function(Transaction)? beforeLeaseLockForTest;

  /// Advances a fixture's commit clock while it applies a staged patch.
  final void Function(String ruleId)? beforeStagedPatchForTest;

  Future<bool> _markProcessor(Transaction tx) async {
    final rows = await session.db.unsafeQuery(
      '''SELECT set_config('correlia.processor_version','2',true),
         correlia_wide_gap(resume_at,coalesce(@now::timestamptz,statement_timestamp()))
         FROM pipeline_wide_turn''',
      parameters: QueryParameters.named({'now': _turnClock?.call().toUtc()}),
      transaction: tx,
      timeoutInSeconds: 5,
    );
    return rows.single[1]! as bool;
  }

  Future<void> _limits(Transaction tx, _Deadline deadline) async {
    await _setLimits(tx, deadline.remainingMillis);
    deadline.check();
  }

  Future<void> _setLimits(
    Transaction tx,
    int remainingMillis,
  ) => session.db.unsafeQuery(
    "SELECT set_config('statement_timeout', @timeout, true), set_config('lock_timeout', @lock, true)",
    parameters: QueryParameters.named({
      'timeout': '${remainingMillis}ms',
      'lock': '${(remainingMillis - 1).clamp(1, 4999)}ms',
    }),
    transaction: tx,
    timeoutInSeconds: 5,
  );

  Future<void> _writeIntents(
    Transaction tx,
    _Deadline deadline,
    _Raw raw,
    List<QueueIntent> intents,
    Iterable<String> destinations,
    DateTime created,
  ) async {
    var appliedMillis = 0;
    Future<void>? refresh() {
      final remaining = deadline.remainingMillis;
      // Before the last five seconds the statement cap is unchanged.
      if (remaining == appliedMillis) return null;
      appliedMillis = remaining;
      return _setLimits(tx, remaining);
    }

    // Relay finalization holds the relation before releasing capacity.
    await _lockRelation(tx, deadline, 'outbox');
    final caps = await _probe(
      tx,
      deadline,
      (probe) => lockOutputCapacity(
        session,
        _intentSql(session, tx),
        destinations,
        nowait: probe,
      ),
      before: beforeCapacityLockForTest,
    );
    final demands = <String, ({int rows, int bytes})>{};
    final fitting = <String>{};
    for (final intent in intents) {
      final id = intent.destination.id;
      final old = demands[id] ?? (rows: 0, bytes: 0);
      if (caps[id]!.fits(1, intent.payload.length)) fitting.add(id);
      demands[id] = (
        rows: old.rows + 1,
        bytes: old.bytes + intent.payload.length,
      );
    }
    final blocked = <String, ({int rows, int bytes})>{
      for (final MapEntry(key: id, value: demand) in demands.entries)
        if (caps[id]!.blocking && !caps[id]!.fits(demand.rows, demand.bytes))
          id: demand,
    };
    if (blocked.isNotEmpty) throw _OutputDeferral(blocked);

    await _probe(
      tx,
      deadline,
      (probe) => lockOutputCommitments(
        session,
        _intentSql(session, tx),
        raw.pin,
        destinations,
        nowait: probe,
      ),
    );
    if (fitting.isNotEmpty) {
      await _probe(
        tx,
        deadline,
        (_) => session.db.unsafeQuery(
          'SELECT correlia_lock_outbox_insert(@created,CAST(@outputs AS jsonb))',
          parameters: QueryParameters.named({
            'created': created,
            'outputs': jsonEncode(fitting.toList()),
          }),
          transaction: tx,
          timeoutInSeconds: 5,
        ),
        short: true,
        before: beforeOutboxCountLockForTest,
      );
    }
    final ignored = <String, int>{};
    var kept = 0;
    for (final intent in intents) {
      final id = intent.destination.id;
      if (caps[id]!.take(intent.payload.length)) {
        intents[kept++] = intent;
      } else {
        ignored[id] = (ignored[id] ?? 0) + 1;
      }
    }
    intents.length = kept;
    if (kept != 0) {
      await beforeIntentWriteForTest?.call(tx);
      if (refresh() case final setting?) await setting;
      await insertQueueIntents(
        session,
        _intentSql(session, tx),
        raw.pin,
        created,
        intents,
      );
    }
    for (final id in demands.keys) {
      final cap = caps[id]!;
      final discarded = ignored[id];
      if (discarded != null || cap.rows == 0 || cap.bytes == 0) {
        if (refresh() case final setting?) await setting;
        await recordOutputOverflow(
          session,
          _intentSql(session, tx),
          id,
          created,
          reason: discarded == null ? 'saturated' : 'discard_new',
          discarded: discarded ?? 0,
        );
      }
    }
  }

  Future<void> _lockRelation(
    Transaction tx,
    _Deadline deadline,
    String table, {
    Future<void> Function(Transaction)? before,
  }) async {
    await _probe(
      tx,
      deadline,
      (probe) => session.db.unsafeExecute(
        "LOCK TABLE ONLY $table IN ROW EXCLUSIVE MODE${probe ? ' NOWAIT' : ''}",
        transaction: tx,
        timeoutInSeconds: 5,
      ),
      before: before,
    );
  }

  // Sync progress must be updated first: pull admission uses that same order.
  Future<void> _lockPendingCounter(Transaction tx, _Deadline deadline) async {
    await _lockRelation(tx, deadline, 'raw_inbox');
    await _probe(
      tx,
      deadline,
      (probe) => session.db.unsafeQuery(
        'SELECT 1 FROM pipeline_pending WHERE singleton=1 FOR UPDATE${probe ? ' NOWAIT' : ''}',
        transaction: tx,
        timeoutInSeconds: 5,
      ),
      before: beforePendingCounterLockForTest,
    );
  }

  Future<void> _lockSyncProgress(
    Transaction tx,
    _Deadline deadline, {
    String? sync,
    String? raw,
  }) async {
    await _probe(
      tx,
      deadline,
      (probe) => session.db.unsafeQuery(
        '''SELECT 1 FROM icinga2_sync_progress WHERE sync_id=coalesce(@sync::uuid,
          (SELECT sync_id FROM icinga2_raw_origin WHERE raw_id=@raw::uuid AND origin='sync'))
        FOR UPDATE${probe ? ' NOWAIT' : ''}''',
        parameters: QueryParameters.named({'sync': sync, 'raw': raw}),
        transaction: tx,
        timeoutInSeconds: 5,
      ),
      before: beforeSyncProgressLockForTest,
    );
  }

  Future<void> _lockRawPin(Transaction tx, _Deadline deadline, _Raw raw) async {
    await _probe(
      tx,
      deadline,
      (_) => session.db.unsafeQuery(
        'SELECT correlia_lock_raw_pin(@pin,@source::uuid)',
        parameters: QueryParameters.named({
          'pin': raw.pin,
          'source': raw.source,
        }),
        transaction: tx,
        timeoutInSeconds: 5,
      ),
      short: true,
      before: beforeCapacityLockForTest,
    );
  }

  // Rank sources by their first eligible receipt only during the gap.
  // Claim eligibility separately fences a wide deferral. It cannot stop
  // a clear already in flight, and other retries can still be overtaken.
  String _pickReceipt({
    required String columns,
    required String eligible,
    required String order,
    required bool gap,
  }) {
    final where = "status='pending' AND $eligible";
    final heads = gap
        ? '''JOIN (
      SELECT DISTINCT ON (source_id) source_id,octet_length(body) AS head_bytes
      FROM raw_inbox WHERE $where ORDER BY source_id,$order
    ) heads USING (source_id)'''
        : '';
    return '''SELECT $columns FROM raw_inbox $heads
      WHERE $where ORDER BY ${gap ? 'head_bytes,' : ''}$order
      FOR UPDATE OF raw_inbox SKIP LOCKED LIMIT 1''';
  }

  /// Commits one unpinned row's active snapshot before decoding or returning.
  Future<bool> pinOne() async {
    final deadline = _Deadline(elapsedForTest);
    final pinned = await session.db.transaction((tx) async {
      final gap = await _markProcessor(tx);
      await _limits(tx, deadline);
      final rows = await session.db.unsafeQuery(
        _pickReceipt(
          columns: 'observed_at,raw_id::text',
          eligible: 'config_snapshot_id IS NULL',
          order: 'observed_at,raw_id',
          gap: gap,
        ),
        transaction: tx,
        timeoutInSeconds: 5,
      );
      if (rows.isEmpty) return false;
      await _limits(tx, deadline);
      final active = await session.db.unsafeQuery(
        'SELECT "snapshotId" FROM ingest_active_config WHERE singleton=1 FOR SHARE',
        transaction: tx,
        timeoutInSeconds: 5,
      );
      if (active.isEmpty) return false;
      await _limits(tx, deadline);
      await session.db.unsafeExecute(
        '''UPDATE raw_inbox SET config_snapshot_id=@pin
WHERE observed_at=@observed AND raw_id=CAST(@id AS uuid)''',
        parameters: QueryParameters.named({
          'pin': active.single[0] as String,
          'observed': rows.single[0] as DateTime,
          'id': rows.single[1] as String,
        }),
        transaction: tx,
        timeoutInSeconds: 5,
      );
      await beforePinCommitForTest?.call(tx);
      deadline.check();
      return true;
    });
    if (pinned && afterPin != null) await afterPin!();
    return pinned;
  }

  /// Processes one pinned eligible row, or returns false when none is eligible.
  Future<bool> processOne() async {
    _Raw? claimed;
    _OutputDeferral? outputDeferral;
    DecodedBatch? completedBatch;
    final claimDeadline = _Deadline(elapsedForTest);
    var processing = claimDeadline;
    MatcherRegexWorker? ownedRegex;
    MatcherRegexWorker regex() =>
        regexWorker ?? (ownedRegex ??= MatcherRegexWorker());
    void refused(_OutputDeferral value) => outputDeferral = value;
    try {
      final processed = await session.db.transaction((tx) async {
        final gap = await _markProcessor(tx);
        final raw = await _claimRaw(tx, claimDeadline, gap);
        if (raw == null) return false;
        if (raw.leased) {
          await _leaseRaw(tx, claimDeadline, raw);
          claimed = raw;
          return true;
        }
        claimed = raw;
        final loaded = await _loadRaw(tx, claimDeadline, raw);
        if (loaded == null) throw StateError('Locked raw row disappeared');
        await afterClaim?.call();
        completedBatch = await _commitRaw(
          tx,
          claimDeadline,
          raw,
          _prepareRaw(claimDeadline, raw, loaded),
          null,
          regex,
          refused,
        );
        await _settleStorage(tx, claimDeadline);
        return true;
      });
      if (claimed case final raw? when raw.leased) {
        final evaluation = _Deadline(
          evaluationElapsedForTest,
          budget: _queryEvaluationBudget,
        );
        await afterLeaseForTest?.call();
        final inputs = await session.db.transaction(
          (tx) async {
            await session.db.unsafeSimpleExecute(
              'SET TRANSACTION READ ONLY',
              transaction: tx,
            );
            final inputs = await _loadRaw(tx, evaluation, raw);
            if (session.serverpod.runMode == 'test') {
              await afterQueryInputsForTest?.call(tx);
            }
            return inputs;
          },
          settings: const TransactionSettings(
            isolationLevel: IsolationLevel.repeatableRead,
          ),
        );
        if (inputs == null) return true;
        final preparation = _prepareRaw(evaluation, raw, inputs);
        MatcherStaging? staging;
        if (preparation case final _PreparedRaw ready) {
          Duration remaining() => evaluation.remaining;
          staging = MatcherStaging(
            ready.matcher,
            regex().newRow(remaining),
            queryClient?.startPhase(
              clock(),
              elapsed: evaluation.elapsed,
              evaluationRemaining: remaining,
            ),
            remaining,
          );
          await staging.evaluate(ready.candidates);
        }
        final commit = _Deadline(elapsedForTest);
        processing = commit;
        await session.db.transaction((tx) async {
          await _markProcessor(tx);
          if (await _fenceLease(tx, commit, raw) == null) return;
          completedBatch = await _commitRaw(
            tx,
            commit,
            raw,
            preparation,
            staging,
            regex,
            refused,
          );
          await _settleStorage(tx, commit);
        });
      }
      if (processing.deferredWide) {
        counters.transientRetries++;
        counters.retryReasons.update(
          'wide_busy',
          (n) => n + 1,
          ifAbsent: () => 1,
        );
        return true;
      }
      if (claimed != null) _retryCounts.remove(claimed!.retryKey);
      final batch = completedBatch;
      if (batch != null) {
        counters.correlationRegexHits += processing.regexHits;
        counters.correlationRegexMisses += processing.regexMisses;
      }
      if (batch != null &&
          (batch.unknownTopLevelFields.isNotEmpty ||
              batch.unknownTopLevelOverflow != 0)) {
        try {
          log?.call(
            formatUnknownFieldWarning(
              claimed!.source,
              batch.unknownTopLevelFields,
              batch.unknownTopLevelOverflow,
            ),
          );
        } catch (_) {
          // The done row is the durable flag; logging cannot retry committed work.
        }
      }
      return processed;
    } catch (error) {
      final raw = claimed;
      if (raw == null) rethrow;
      if (outputDeferral case final refusal?) {
        // Recheck output demand only if this attempt can still write.
        await beforeOutputDeferralRetryForTest?.call();
        final retryDeadline = _Deadline(elapsedForTest);
        await session.db.transaction((tx) async {
          await _markProcessor(tx);
          if (await _deferOutput(tx, retryDeadline, raw, refusal) &&
              processing.tookWideTurn) {
            await _yieldWide(tx, retryDeadline);
          }
        });
        return true;
      }
      await beforeRecordErrorForTest?.call();
      await _recordError(raw, error, processing);
      return true;
    } finally {
      ownedRegex?.close();
    }
  }

  Future<DecodedBatch?> _commitRaw(
    Transaction tx,
    _Deadline deadline,
    _Raw raw,
    _Preparation preparation,
    MatcherStaging? staging,
    MatcherRegexWorker Function() regex,
    void Function(_OutputDeferral) refused,
  ) async {
    switch (preparation) {
      case _RejectedRaw(:final failure):
        await _fail(tx, deadline, raw, failure.code, failure.path);
        return null;
      case _PreparedRaw(
        :final kind,
        :final stream,
        :final batch,
        :final syncId,
        items: final prepared,
        :final matcher,
        :final correlation,
        :final outputIds,
        :final registry,
        :final outputs,
        :final incidentOutputs,
      ):
        var committed = 0,
            duplicates = 0,
            quarantines = 0,
            duplicateQuarantine = 0,
            late = 0,
            unrouted = 0,
            applied = 0,
            stale = 0,
            clamped = 0;
        var confirmed = 0, repaired = 0, tombstoned = 0, diverged = 0;
        final reconcile = syncId != null;
        var aggregate = 0;
        MatcherBatch? matcherBatch;
        final seen = <String>{};
        final savepoint = await tx.createSavepoint();
        final effects = <_Prepared>[];
        final stateInputs = <StateInput>[];
        final totals = IncidentChangeResult();
        final now = clock().toUtc();
        try {
          final keys = await _reserveKeys(tx, deadline, raw, prepared, stream);
          for (final item in prepared) {
            deadline.check();
            final event = item.event;
            final eligibility = switch (item.disposition) {
              EvidenceDisposition.ready => StreamEligibility.ready,
              EvidenceDisposition.late => StreamEligibility.late,
              EvidenceDisposition.futureDated => StreamEligibility.futureDated,
            };
            if (item.legacyLate ||
                (stream && eligibility == StreamEligibility.late)) {
              late++;
            }
            if (stream && eligibility != StreamEligibility.ready) {
              if (eligibility == StreamEligibility.futureDated) quarantines++;
              if (reconcile) {
                stateInputs.add(
                  StateInput(
                    event,
                    duplicate: false,
                    reconcile: true,
                    eligibility: eligibility,
                  ),
                );
              }
              continue;
            }
            if (!seen.add(event.eventId)) {
              if (item.disposition == EvidenceDisposition.futureDated) {
                duplicateQuarantine++;
              } else {
                duplicates++;
                if (reconcile) {
                  stateInputs.add(
                    StateInput(event, duplicate: true, reconcile: true),
                  );
                }
              }
              continue;
            }
            if (item.disposition != EvidenceDisposition.futureDated &&
                !keys.won.contains(event.eventId)) {
              duplicates++;
              if (keys.ready.contains(event.eventId)) {
                stateInputs.add(
                  StateInput(event, duplicate: true, reconcile: reconcile),
                );
              }
              continue;
            }
            stateInputs.add(
              StateInput(
                event,
                duplicate: false,
                reconcile: reconcile,
                eligibility: eligibility,
              ),
            );
            effects.add(item);
          }

          if (effects.isNotEmpty) {
            await _lockRelation(
              tx,
              deadline,
              'events',
              before: beforeEventWriteForTest,
            );
          }
          final service = AlertStateService(
            session,
            skewAllowance: stateSkewAllowance,
            beforeQuery: () => _limits(tx, deadline),
            acquire: (operation) =>
                _probe(tx, deadline, operation, short: true),
          );
          final ordered = service.order(stateInputs);
          final forecast = await service.forecast(tx, ordered);
          deadline.incidentPossible = _incidentPossible(forecast, correlation);
          Future<bool> insertQuarantine(
            _Retained retained,
            Uint8List bytes,
          ) async {
            final event = retained.item.event;
            await _limits(tx, deadline);
            final rows = await session.db.unsafeQuery(
              '''INSERT INTO events
(observed_at,event_id,disposition,raw_observed_at,raw_id,source_id,config_snapshot_id,source_time,payload,state_outcome,effective_source_time)
VALUES (@observed,CAST(@event AS uuid),@disposition,@rawObserved,CAST(@raw AS uuid),CAST(@source AS uuid),@pin,@sourceTime,@payload,@stateOutcome,@effective)
ON CONFLICT (observed_at,event_id,disposition) DO NOTHING RETURNING event_id''',
              parameters: QueryParameters.named({
                'observed': retained.observed,
                'rawObserved': raw.observed,
                'event': event.eventId,
                'disposition': retained.disposition,
                'raw': raw.id,
                'source': raw.source,
                'pin': raw.pin,
                'sourceTime': _date(event.sourceTime!),
                'payload': bytes,
                'stateOutcome': retained.stateOutcome,
                'effective': retained.effective,
              }),
              transaction: tx,
              timeoutInSeconds: 5,
            );
            return rows.isNotEmpty;
          }

          final retained = <_Retained>[];
          final releaseKeys = <String>[];
          var overBound = false;
          for (final item in effects) {
            deadline.check();
            final event = item.event;
            final effective = OrderingKey.fromSource(
              sourceTime: event.sourceTime!,
              observedAt: event.observedAt,
              eventId: event.eventId,
              skewAllowance: stateSkewAllowance,
            ).effectiveAt;
            final isClamped =
                compareTimestamps(event.sourceTime!, effective) > 0;
            final decision = forecast.outcomes[event];
            if (reconcile && decision != null && !decision.keepsEvent) {
              if (isClamped) clamped++;
              releaseKeys.add(event.eventId);
              continue;
            }
            final effect = (
              item: item,
              disposition: switch (item.disposition) {
                EvidenceDisposition.ready => 'ready',
                EvidenceDisposition.late => 'late',
                EvidenceDisposition.futureDated => 'future_dated',
              },
              observed: stream ? _date(event.observedAt) : raw.observed,
              effective: _date(effective),
              stateOutcome: switch (decision?.outcome) {
                StreamOutcome.applied || StreamOutcome.repaired => 'applied',
                StreamOutcome.stale => 'stale',
                _ => null,
              },
              routes:
                  item.disposition == EvidenceDisposition.ready &&
                  !(stream && decision?.outcome == StreamOutcome.stale),
            );
            if (item.disposition == EvidenceDisposition.futureDated) {
              if (!await insertQuarantine(effect, item.payload)) {
                duplicateQuarantine++;
                continue;
              }
              quarantines++;
            }
            if (isClamped) clamped++;
            aggregate +=
                item.payload.length *
                (1 + (effect.routes ? outputs.length : 0));
            if (aggregate > (fanoutLimitForTest ?? pipelineFanoutLimit)) {
              overBound = true;
              break;
            }
            retained.add(effect);
          }

          if (!overBound && matcher.rules.isNotEmpty && retained.isNotEmpty) {
            final elapsed = deadline.elapsed();
            if (deadline.incidentPossible &&
                elapsed >= const Duration(seconds: 2) &&
                elapsed - deadline.keyWait < const Duration(seconds: 2)) {
              throw const _PipelineLockWait('key_cutoff');
            }
            final available =
                (fanoutLimitForTest ?? pipelineFanoutLimit) - aggregate;
            Duration remaining() => deadline.optionalRemaining;
            matcherBatch = staging == null
                ? MatcherBatch(
                    matcher,
                    regex().newRow(remaining),
                    remaining,
                    availableBytes: available,
                  )
                : MatcherBatch.staged(
                    staging,
                    remaining,
                    availableBytes: available,
                    beforePatchForTest: beforeStagedPatchForTest,
                  );
          }
          final intents = <QueueIntent>[];
          final writes = <_EventWrite>[];
          final selection = _Selection();
          for (final effect in retained) {
            if (overBound) break;
            deadline.check();
            final (
              :item,
              :observed,
              :disposition,
              :routes,
              effective: _,
              stateOutcome: _,
            ) = effect;
            final event = item.event;
            final enriched = matcherBatch == null
                ? null
                : await matcherBatch.enrich(
                    event,
                    item.payload,
                    outputIds,
                    routes,
                    stagedPosition: item.position,
                  );
            final payload = enriched?.payload ?? item.payload;
            final addedRoutes = enriched?.routes ?? const <String>{};
            if (item.disposition == EvidenceDisposition.futureDated) {
              if (!identical(payload, item.payload)) {
                await _limits(tx, deadline);
                await session.db.unsafeExecute(
                  'UPDATE events SET payload=@payload WHERE observed_at=@observed AND event_id=@id::uuid AND disposition=@disposition',
                  parameters: QueryParameters.named({
                    'payload': payload,
                    'observed': observed,
                    'id': event.eventId,
                    'disposition': disposition,
                  }),
                  transaction: tx,
                );
              }
              continue;
            }
            writes.add((effect: effect, payload: payload));
            if (forecast.outcomes[event] case final d?
                when reachesIncidentWriter(d.outcome)) {
              await selection.select(
                deadline,
                raw.pin,
                correlation,
                event,
                enriched?.event ?? event,
                regex,
              );
            }
            if (item.disposition == EvidenceDisposition.late) {
              if (!item.legacyLate) late++;
              continue;
            }
            committed++;
            if (!routes) continue;
            if (outputs.isEmpty && addedRoutes.isEmpty) {
              unrouted++;
            }
            if (outputs.isEmpty && addedRoutes.isEmpty) continue;
            final destinations = addedRoutes.isEmpty
                ? outputs
                : [...outputs, for (final id in addedRoutes) registry[id]!];
            final origin = CanonicalIntentOrigin(
              observed,
              event.eventId,
              disposition,
            );
            for (final output in destinations) {
              intents.add((
                origin: origin,
                messageId: null,
                destination: output,
                payload: payload,
              ));
            }
          }
          deadline.regexHits = selection.regex?.hits ?? 0;
          deadline.regexMisses = selection.regex?.misses ?? 0;
          // The writer's statements share this transaction.
          final sql = ServerpodSqlTx(
            session,
            tx,
            timeoutInSeconds:
                (session.serverpod.runMode == 'test'
                    ? groupLockHangGuardForTest?.inSeconds
                    : null) ??
                5,
          );
          final writer = IncidentWriter(
            session,
            beforeQuery: () => _limits(tx, deadline),
            onWait: (d) =>
                deadline.addWait(measuredGroupWaitForTest?.call(d) ?? d),
            acquire: (operation) => _probe(tx, deadline, operation),
            lockHangGuardForTest: session.serverpod.runMode == 'test'
                ? groupLockHangGuardForTest
                : null,
          );
          if (!overBound && selection.failure == null) {
            final groups = await writer.groupsFor(
              sql,
              selection.discovery(forecast),
            );
            if (session.serverpod.runMode == 'test') {
              await afterDiscoveryForTest?.call(tx);
            }
            try {
              await writer.lockGroups(
                sql,
                groups,
                beforeWide: () async {
                  await _limits(tx, deadline);
                  final turn = await session.db.unsafeQuery(
                    '''SELECT singleton FROM pipeline_wide_turn
                  WHERE NOT correlia_wide_gap(resume_at,coalesce(@now::timestamptz,statement_timestamp()))
                  FOR UPDATE SKIP LOCKED''',
                    parameters: QueryParameters.named({
                      'now': _turnClock?.call().toUtc(),
                    }),
                    transaction: tx,
                    timeoutInSeconds: 5,
                  );
                  if (turn.isEmpty) throw const _WideBusy();
                  deadline.tookWideTurn = true;
                },
              );
            } catch (error, stack) {
              _PipelineLockWait.throwFor(error, stack);
            }
            if (session.serverpod.runMode == 'test') {
              await afterGroupLocksForTest?.call(tx);
            }
          }
          final locked = await service.locked(tx, ordered, now);
          _validatePlan(forecast, locked, correlation, stream);
          deadline.check();
          if (overBound) throw const EventFieldError('alerts', 'batch_bound');
          if (selection.failure case final code?) {
            throw MatcherRegexUnavailable(code);
          }
          for (final decision in locked.outcomes.values) {
            if (decision.diverged) diverged++;
            switch (decision.outcome) {
              case StreamOutcome.applied:
                applied++;
              case StreamOutcome.stale:
                stale++;
              case StreamOutcome.confirmed:
                confirmed++;
              case StreamOutcome.repaired:
                repaired++;
              case StreamOutcome.tombstoned:
                tombstoned++;
              default:
                break;
            }
          }
          final changes = selection.changes(locked, raw.id);
          if (changes.isNotEmpty) await writer.prepare(sql, changes);
          await service.write(tx, locked, raw.id, now);
          if (releaseKeys.isNotEmpty) {
            await _limits(tx, deadline);
            await session.db.unsafeExecute(
              'DELETE FROM observation_keys WHERE "eventId"=ANY(@ids::uuid[])',
              parameters: QueryParameters.named({'ids': releaseKeys}),
              transaction: tx,
              timeoutInSeconds: 5,
            );
          }
          await _writeEvents(tx, deadline, raw, writes);
          if (changes.isNotEmpty) {
            final emit = incidentOutputs.isEmpty
                ? null
                : _incidentEmitter(
                    deadline,
                    incidentOutputs,
                    writes,
                    intents,
                    matcherBatch?.remainingBytes ??
                        (fanoutLimitForTest ?? pipelineFanoutLimit) - aggregate,
                  );
            for (final r in await writer.applyBatch(
              sql,
              changes,
              now: now,
              onEffect: emit,
            )) {
              totals.opened += r.opened;
              totals.joined += r.joined;
              totals.rejoined += r.rejoined;
              totals.reopened += r.reopened;
              totals.shrunk += r.shrunk;
              totals.resolved += r.resolved;
              totals.crossed += r.crossed;
            }
          }
          if (intents.isEmpty) {
            // Pin release still takes output locks before the sync-progress
            // and pending-count fences.
            await _lockRawPin(tx, deadline, raw);
          } else {
            await _writeIntents(tx, deadline, raw, intents, registry.keys, now);
          }
        } on _WideBusy {
          // Keep the pre-savepoint raw lock. Publishing the hold in a later
          // transaction would leave a window for another claim on this row.
          await savepoint.rollback();
          await _limits(tx, deadline);
          final delay = retryDelay?.call(1) ?? _jitteredDelay(1);
          await session.db.unsafeExecute(
            '''UPDATE raw_inbox SET wide_deferred=true,next_attempt_at=@next,
               attempt_revision=@revision,lease_token=NULL,lease_until=NULL
               WHERE observed_at=@observed AND raw_id=@id::uuid''',
            parameters: QueryParameters.named({
              'observed': raw.observed,
              'id': raw.id,
              'revision': raw.revision,
              'next': clock().toUtc().add(delay),
            }),
            transaction: tx,
            timeoutInSeconds: 5,
          );
          deadline.deferredWide = true;
          return null;
        } on _OutputDeferral catch (error) {
          refused(error);
          await savepoint.rollback();
          afterOutputRefusalForTest?.call();
          await _deferOutput(tx, deadline, raw, error, alreadyLocked: true);
          return null;
        } on EventValidationError catch (error) {
          await savepoint.rollback();
          await _fail(
            tx,
            deadline,
            raw,
            error.code,
            kind is GenericSourceKind
                ? null
                : stream
                ? error.path
                : safeFailurePath(error.path, kind),
          );
          return null;
        }
        await savepoint.release();
        if (matcherBatch case final match? when match.failures.isNotEmpty) {
          await _limits(tx, deadline);
          await session.db.unsafeQuery(
            'SELECT correlia_record_matcher_batch(@pin, @failures::jsonb, @raw::uuid, @occurred)',
            parameters: QueryParameters.named({
              'pin': raw.pin,
              'failures': jsonEncode(match.failures),
              'raw': raw.id,
              'occurred': clock().toUtc(),
            }),
            transaction: tx,
          );
        }
        if (syncId != null && !raw.replayed) {
          final counts = {
            'applied': applied,
            'confirmed': confirmed,
            'repaired': repaired,
            'tombstoned': tombstoned,
            'duplicate_observation': duplicates,
            'late': late,
            'future_dated': quarantines,
            'stale': stale,
            'soft_info': batch.softInfo,
            'clamped': clamped,
            'diverged': diverged,
          };
          await _lockSyncProgress(tx, deadline, sync: syncId);
          await _limits(tx, deadline);
          final updated = await session.db.unsafeExecute(
            '''UPDATE icinga2_sync_progress AS p
              SET rows_done=rows_done+1, counts=p.counts || (
                SELECT jsonb_object_agg(k, coalesce((p.counts->>k)::bigint,0) + v::bigint)
                FROM jsonb_each_text(CAST(@counts AS jsonb)) AS e(k,v))
              WHERE sync_id=CAST(@sync AS uuid)''',
            parameters: QueryParameters.named({
              'sync': syncId,
              'counts': jsonEncode(counts),
            }),
            transaction: tx,
          );
          if (updated != 1) throw StateError('Missing Icinga sync progress');
          await _finalizeSync(tx, deadline, syncId);
        }
        if (reconcile) {
          // Reconcile is a stream row. Ineligible items increment counters
          // without storing an event; only a committed ready event keeps raw.
          if (committed == 0) {
            if (raw.replayed) {
              await _limits(tx, deadline);
              await session.db.unsafeExecute(
                '''
                INSERT INTO activity (occurred_at,entity_kind,entity_id,entity_version,
                  change_kind,actor_kind,cause_raw_id)
                VALUES (@now,'pipeline_failure',0,@count,'replayed_reconcile_no_event','system',@raw::uuid)
              ''',
                parameters: QueryParameters.named({
                  'now': clock().toUtc(),
                  'raw': raw.id,
                  'count': batch.events.length + batch.softInfo,
                }),
                transaction: tx,
                timeoutInSeconds: 5,
              );
            }
            await _limits(tx, deadline);
            await session.db.unsafeExecute(
              'DELETE FROM icinga2_raw_origin WHERE raw_id=CAST(@raw AS uuid)',
              parameters: QueryParameters.named({'raw': raw.id}),
              transaction: tx,
            );
            await _lockPendingCounter(tx, deadline);
            await _limits(tx, deadline);
            await session.db.unsafeExecute(
              'DELETE FROM raw_inbox WHERE observed_at=@observed AND raw_id=CAST(@raw AS uuid)',
              parameters: QueryParameters.named({
                'raw': raw.id,
                'observed': raw.observed,
              }),
              transaction: tx,
            );
            deadline.check();
            return null;
          }
        }
        await _lockPendingCounter(tx, deadline);
        await _limits(tx, deadline);
        await session.db.unsafeExecute(
          '''UPDATE raw_inbox SET status='done',wide_deferred=false,next_attempt_at=NULL,outcome_json=@outcome,
            lease_token=NULL,lease_until=NULL WHERE observed_at=@observed AND raw_id=CAST(@raw AS uuid)''',
          parameters: QueryParameters.named({
            'observed': raw.observed,
            'raw': raw.id,
            'outcome': jsonEncode({
              'upstream_omitted': batch.upstreamOmissions,
              'unknown_top_level_fields': batch.unknownTopLevelFields,
              'unknown_top_level_overflow': batch.unknownTopLevelOverflow,
              if (kind is GenericSourceKind)
                'unmapped_fields': batch.unmappedFields,
              'committed': committed,
              'unrouted': unrouted,
              'duplicate_observation': duplicates,
              'future_dated': quarantines,
              'duplicate_quarantine': duplicateQuarantine,
              'late': late,
              'applied': applied,
              'stale': stale,
              'clamped': clamped,
              'incident_opened': totals.opened,
              'incident_joined': totals.joined,
              'incident_rejoined': totals.rejoined,
              'incident_reopened': totals.reopened,
              'incident_shrunk': totals.shrunk,
              'incident_resolved': totals.resolved,
              'incident_crossed': totals.crossed,
              if (matcherBatch case final match? when match.unattempted != 0)
                'matcher_unattempted': match.unattempted,
              if (stream) 'soft_info': batch.softInfo,
              if (stream) 'confirmed': confirmed,
              if (stream) 'repaired': repaired,
              if (stream) 'tombstoned': tombstoned,
            }),
          }),
          transaction: tx,
          timeoutInSeconds: 5,
        );
        deadline.check();
        return batch;
    }
  }

  Future<bool> _deferOutput(
    Transaction tx,
    _Deadline deadline,
    _Raw raw,
    _OutputDeferral refusal, {
    bool alreadyLocked = false,
  }) async {
    if (raw.leased &&
        !alreadyLocked &&
        await _fenceLease(tx, deadline, raw) == null) {
      return false;
    }
    await _limits(tx, deadline);
    // A newer claim may have scheduled a different outcome after our rollback.
    // Fence both replay and newer committed outcomes before touching demands.
    final scheduled = await session.db.unsafeExecute(
      '''
      UPDATE raw_inbox SET wide_deferred=false,next_attempt_at=greatest(next_attempt_at,@next::timestamptz),
        attempt_revision=@revision,lease_token=NULL,lease_until=NULL
      WHERE observed_at=@observed AND raw_id=@id::uuid AND status='pending'
        AND config_snapshot_id=@pin AND processing_epoch=@epoch
        AND ${raw.leased ? 'lease_token=@revision AND attempt_revision=@revision' : 'lease_token IS NULL AND attempt_revision<@revision'}
      ''',
      parameters: QueryParameters.named({
        'next': clock().toUtc().add(const Duration(seconds: 1)),
        'observed': raw.observed,
        'id': raw.id,
        'pin': raw.pin,
        'epoch': raw.epoch,
        'revision': raw.revision,
      }),
      transaction: tx,
      timeoutInSeconds: 5,
    );
    if (scheduled == 0) return false;
    await _limits(tx, deadline);
    await session.db.unsafeQuery(
      'SELECT correlia_set_raw_output_demands(@observed,@id::uuid,@demands::jsonb,@now)',
      parameters: QueryParameters.named({
        'observed': raw.observed,
        'id': raw.id,
        'demands': jsonEncode({
          for (final MapEntry(key: id, value: demand)
              in refusal.demands.entries)
            id: [demand.rows, demand.bytes],
        }),
        'now': clock().toUtc(),
      }),
      transaction: tx,
      timeoutInSeconds: 5,
    );
    return true;
  }

  // A rollback can release the turn while we still need the queue counters.
  // Never wait on its new holder here: it can need those same counters.
  Future<void> _yieldWide(Transaction tx, _Deadline deadline) async {
    await _limits(tx, deadline);
    await session.db.unsafeExecute(
      '''UPDATE pipeline_wide_turn SET
         resume_at=coalesce(@now::timestamptz,clock_timestamp())+interval '1 second'
         WHERE singleton=(SELECT singleton FROM pipeline_wide_turn FOR UPDATE SKIP LOCKED)''',
      parameters: QueryParameters.named({'now': _turnClock?.call().toUtc()}),
      transaction: tx,
      timeoutInSeconds: 5,
    );
    deadline.check();
  }

  Future<void> _settleStorage(Transaction tx, _Deadline deadline) async {
    await _limits(tx, deadline);
    await session.db.unsafeQuery(
      "SELECT correlia_storage_settle('process')",
      transaction: tx,
      timeoutInSeconds: 5,
    );
    if (deadline.tookWideTurn) await _yieldWide(tx, deadline);
    deadline.check();
  }

  Future<void> _fail(
    Transaction tx,
    _Deadline deadline,
    _Raw raw,
    String code,
    String? path,
  ) async {
    await _lockRawPin(tx, deadline, raw);
    await _limits(tx, deadline);
    await session.db.unsafeQuery(
      '''WITH sampled AS MATERIALIZED (SELECT correlia_now() AS failed_at),
failure AS (
  INSERT INTO pipeline_failures
    ("rawObservedAt","rawId","configSnapshotId","errorClass","fieldPath","createdAt")
  SELECT @observed::timestamptz AT TIME ZONE 'UTC',@raw::uuid,@pin,@code,@path,
    sampled.failed_at AT TIME ZONE 'UTC' FROM sampled RETURNING id
) SELECT correlia_record_raw_failure(@observed,@raw::uuid,@source::uuid,@pin,@code,@path,sampled.failed_at)
FROM failure CROSS JOIN sampled''',
      parameters: QueryParameters.named({
        'observed': raw.observed,
        'raw': raw.id,
        'source': raw.source,
        'pin': raw.pin,
        'code': code,
        'path': path,
      }),
      transaction: tx,
      timeoutInSeconds: 5,
    );
    if (!raw.replayed) await _lockSyncProgress(tx, deadline, raw: raw.id);
    await _limits(tx, deadline);
    final failedSync = await session.db.unsafeQuery(
      '''WITH admission AS MATERIALIZED (
          SELECT origin,sync_id FROM icinga2_raw_origin WHERE raw_id=CAST(@raw AS uuid)
        ), failed_sync AS (
          UPDATE icinga2_sync_progress AS p SET rows_failed=rows_failed+1
          FROM admission a WHERE a.origin='sync' AND p.sync_id=a.sync_id AND NOT @replayed
          RETURNING p.sync_id::text AS sync_id
        ), request_sync AS (
          INSERT INTO icinga2_stream_resync ("sourceId","requestSeq")
          SELECT CAST(@source AS uuid),1 FROM admission WHERE origin='stream'
          ON CONFLICT ("sourceId") DO UPDATE SET "requestSeq"=icinga2_stream_resync."requestSeq"+1
        ) SELECT sync_id FROM failed_sync''',
      parameters: QueryParameters.named({
        'raw': raw.id,
        'source': raw.source,
        'replayed': raw.replayed,
      }),
      transaction: tx,
    );
    if (failedSync.isNotEmpty) {
      await _finalizeSync(tx, deadline, failedSync.single[0]! as String);
    }
    await _lockPendingCounter(tx, deadline);
    await _limits(tx, deadline);
    await session.db.unsafeExecute(
      '''UPDATE raw_inbox SET status='failed',wide_deferred=false,next_attempt_at=NULL,
        lease_token=NULL,lease_until=NULL WHERE observed_at=@observed AND raw_id=CAST(@raw AS uuid)''',
      parameters: QueryParameters.named({
        'observed': raw.observed,
        'raw': raw.id,
      }),
      transaction: tx,
      timeoutInSeconds: 5,
    );
    deadline.check();
  }

  Future<void> _finalizeSync(
    Transaction tx,
    _Deadline deadline,
    String syncId,
  ) async {
    await _limits(tx, deadline);
    await session.db.unsafeQuery(
      'SELECT icinga2_finalize_sync(CAST(@sync AS uuid), false)',
      parameters: QueryParameters.named({'sync': syncId}),
      transaction: tx,
    );
  }

  static final _random = Random();

  Duration _jitteredDelay(int seconds) => Duration(
    microseconds: (seconds * 500000 * (1 + (jitter ?? _random.nextDouble)()))
        .round(),
  );

  Future<void> _recordError(
    _Raw raw,
    Object error,
    _Deadline processing,
  ) async {
    final waited = processing.waited;
    final retry = switch (error) {
      _PipelineLockWait(:final reason) => reason,
      _PlanChanged() => 'plan_changed',
      IncidentWriteError(retryable: true) => 'lock_set_stale',
      DatabaseQueryException(code: '53200') => 'shared_memory',
      DatabaseQueryException(code: '40001') => 'serialization',
      DatabaseQueryException(code: '40P01') => 'deadlock',
      DatabaseQueryException(code: '55P03') => 'lock_timeout',
      SocketException() || DatabaseQueryException(code: null) => 'connection',
      DatabaseQueryException(:final code) when code!.startsWith('08') =>
        'connection',
      _ProcessingDeadlineExceeded() ||
      TimeoutException() ||
      DatabaseQueryException(
        code: '57014',
      ) when waited >= const Duration(seconds: 1) => 'wait_deadline',
      _ => null,
    };
    final transient = retry != null;
    final reason =
        retry ??
        switch (error) {
          _ProcessingDeadlineExceeded() ||
          TimeoutException() ||
          DatabaseQueryException(code: '57014') => 'processing_deadline',
          MatcherRegexUnavailable(:final code) => code,
          _ => 'internal',
        };
    final deadline = _Deadline(elapsedForTest);
    final recorded = await session.db.transaction((tx) async {
      await _markProcessor(tx);
      final int? previous;
      if (raw.leased) {
        previous = await _fenceLease(tx, deadline, raw);
      } else {
        await _limits(tx, deadline);
        final rows = await session.db.unsafeQuery(
          '''SELECT attempt_count FROM raw_inbox WHERE observed_at=@observed
AND raw_id=CAST(@raw AS uuid) AND status='pending' AND config_snapshot_id=@pin
AND processing_epoch=@epoch AND attempt_revision<@revision
AND lease_token IS NULL FOR UPDATE''',
          parameters: QueryParameters.named({
            'observed': raw.observed,
            'raw': raw.id,
            'pin': raw.pin,
            'epoch': raw.epoch,
            'revision': raw.revision,
          }),
          transaction: tx,
          timeoutInSeconds: 5,
        );
        previous = rows.singleOrNull?[0] as int?;
      }
      if (previous == null) {
        _retryCounts.remove(raw.retryKey);
        return false;
      }
      final attempts = previous + (transient ? 0 : 1);
      if (attempts >= 5) {
        await _limits(tx, deadline);
        await session.db.unsafeExecute(
          'UPDATE raw_inbox SET attempt_count=@attempts WHERE observed_at=@observed AND raw_id=CAST(@raw AS uuid)',
          parameters: QueryParameters.named({
            'attempts': attempts,
            'observed': raw.observed,
            'raw': raw.id,
          }),
          transaction: tx,
          timeoutInSeconds: 5,
        );
        await _fail(tx, deadline, raw, 'processing_exhausted', null);
        await _settleStorage(tx, deadline);
        _retryCounts.remove(raw.retryKey);
      } else {
        // Only scheduling hints live here; the durable next-attempt time and
        // internal-error budget remain authoritative across eviction/restart.
        final key = raw.retryKey;
        if (!_retryCounts.containsKey(key) && _retryCounts.length >= 64) {
          _retryCounts.remove(_retryCounts.keys.first);
        }
        final failures = (_retryCounts[key] ?? 0) + 1;
        _retryCounts[key] = failures;
        final seconds = (1 << (failures - 1).clamp(0, 5)).clamp(1, 30);
        final delay =
            retryDelay?.call(failures) ??
            (transient ? _jitteredDelay(seconds) : Duration(seconds: seconds));
        await _limits(tx, deadline);
        await session.db.unsafeExecute(
          '''UPDATE raw_inbox SET wide_deferred=false,attempt_count=@attempts,next_attempt_at=@next,
  attempt_revision=@revision,lease_token=NULL,lease_until=NULL
WHERE observed_at=@observed AND raw_id=CAST(@raw AS uuid)''',
          parameters: QueryParameters.named({
            'attempts': attempts,
            'next': clock().toUtc().add(delay),
            'observed': raw.observed,
            'raw': raw.id,
            'revision': raw.revision,
          }),
          transaction: tx,
          timeoutInSeconds: 5,
        );
      }
      if (processing.tookWideTurn) await _yieldWide(tx, deadline);
      deadline.check();
      return true;
    });
    if (recorded) {
      counters.retryReasons.update(reason, (n) => n + 1, ifAbsent: () => 1);
      if (reason == 'shared_memory') {
        try {
          log?.call('pipeline: PostgreSQL 53200, retrying pinned row');
        } catch (_) {
          // A log sink failure cannot undo the scheduled retry.
        }
      }
      if (transient) {
        counters.transientRetries++;
      } else {
        counters.internalAttempts++;
      }
    }
  }
}

/// Runs bounded inbox acquisitions in worker and all roles.
final class PipelineSubsystem extends Subsystem {
  /// Creates a worker using fresh sessions and an optional post-pin barrier.
  PipelineSubsystem({
    required this.openSession,
    this.clock,
    this.afterPin,
    this.backoff,
    this.retryDelay,
    this.log,
    this.queryClient,
    this.repositoryForTest,
  });
  final Future<Session> Function() openSession;
  final DateTime Function()? clock;
  final Future<void> Function()? afterPin;
  final Future<void> Function(Duration)? backoff;
  final Duration Function(int)? retryDelay;

  /// The optional best-effort post-commit warning sink.
  final void Function(String)? log;

  /// The process-level instant-query client, shared with the simulator.
  final MatcherQueryClient? queryClient;

  /// Supplies a repository with controlled clocks during test runs only.
  final PipelineRepository Function(Session)? repositoryForTest;
  Completer<void>? _stopping;
  Future<void>? _run;
  final _retryCounts = <String, int>{};
  final _regex = MatcherRegexWorker();
  final counters = PipelineCounters();

  @override
  String get name => 'pipeline';
  @override
  Set<ProcessRole> get roles => const {ProcessRole.worker, ProcessRole.all};

  @override
  Future<void> start() async {
    _stopping = Completer<void>();
    _run = _loop();
  }

  Future<void> _loop() async {
    while (!_stopping!.isCompleted) {
      var didWork = false;
      try {
        final session = await openSession();
        try {
          final factory = session.serverpod.runMode == 'test'
              ? repositoryForTest
              : null;
          final repository =
              factory?.call(session) ??
              PipelineRepository(
                session,
                clock: clock,
                afterPin: afterPin,
                retryCounts: _retryCounts,
                counters: counters,
                retryDelay: retryDelay,
                log: log,
                regexWorker: _regex,
                queryClient: queryClient,
              );
          didWork = await repository.pinOne();
          if (!_stopping!.isCompleted) {
            didWork = await repository.processOne() || didWork;
          }
        } finally {
          await session.close();
        }
      } catch (_) {
        if (!_stopping!.isCompleted) await _pause(const Duration(seconds: 1));
      }
      if (!didWork && !_stopping!.isCompleted) {
        await _pause(const Duration(milliseconds: 250));
      }
    }
  }

  Future<void> _pause(Duration duration) async {
    await Future.any([
      backoff?.call(duration) ?? Future<void>.delayed(duration),
      _stopping!.future,
    ]);
  }

  /// Stops at once before start, or waits for the existing run to finish.
  @override
  Future<void> stop() async {
    final stopping = _stopping;
    if (stopping == null) return;
    if (!stopping.isCompleted) stopping.complete();
    await _run;
    _regex.close();
  }
}

/// [tx] for the output-queue statements, each limited to 5 seconds.
SqlTx _intentSql(Session session, Transaction tx) =>
    ServerpodSqlTx(session, tx, timeoutInSeconds: 5);
