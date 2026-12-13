part of 'pipeline.dart';

const _queryEvaluationBudget = Duration(seconds: 5);

typedef _RawInputs = ({Uint8List bytes, DecodeInputs inputs, int? floorMicros});

typedef _PreparationFailure = ({String code, String? path});

sealed class _Preparation {
  const _Preparation();
}

final class _RejectedRaw extends _Preparation {
  const _RejectedRaw(this.failure);
  final _PreparationFailure failure;
}

final class _PreparedRaw extends _Preparation {
  const _PreparedRaw({
    required this.kind,
    required this.stream,
    required this.batch,
    required this.syncId,
    required this.items,
    required this.matcher,
    required this.correlation,
    required this.outputIds,
    required this.registry,
    required this.outputs,
    required this.incidentOutputs,
  });

  final SourceKind kind;
  final bool stream;
  final DecodedBatch batch;
  final String? syncId;
  final List<_Prepared> items;
  final MatcherDocument matcher;
  final CorrelationDocument correlation;
  final Set<String> outputIds;
  final Map<String, QueueDestination> registry;
  final List<QueueDestination> outputs;
  final List<QueueDestination> incidentOutputs;

  Iterable<({CanonicalEvent event, int position})> get candidates sync* {
    String? priorId;
    for (final item in items) {
      if (stream && item.disposition != EvidenceDisposition.ready) continue;
      final id = item.event.eventId;
      if (id == priorId) continue;
      priorId = id;
      yield (event: item.event, position: item.position);
    }
  }
}

extension _QueryLease on PipelineRepository {
  Future<_Raw?> _claimRaw(
    Transaction tx,
    _Deadline deadline,
    bool gap,
  ) async {
    await _limits(tx, deadline);
    final pick = _pickReceipt(
      columns:
          'observed_at,raw_id,source_id,config_snapshot_id,processing_epoch,legacy_failure',
      eligible: '''config_snapshot_id IS NOT NULL
        AND (next_attempt_at IS NULL OR next_attempt_at<=@now)
        AND (lease_until IS NULL OR lease_until<=coalesce(@lease_now::timestamptz,statement_timestamp()))
        AND NOT EXISTS (
          SELECT FROM raw_inbox prior
          WHERE prior.status='pending' AND prior.wide_deferred
            AND prior.source_id=raw_inbox.source_id
            AND (prior.observed_at,prior.raw_id)<(raw_inbox.observed_at,raw_inbox.raw_id)
            AND (prior.lease_until IS NULL OR
              prior.lease_until>coalesce(@lease_now::timestamptz,statement_timestamp()))
        )''',
      order: 'coalesce(next_attempt_at,observed_at),observed_at,raw_id',
      gap: gap,
    );
    final rows = await session.db.unsafeQuery(
      '''WITH claimed AS MATERIALIZED ($pick)
SELECT observed_at,raw_id::text,source_id::text,config_snapshot_id,processing_epoch,
  nextval('pipeline_raw_attempt_revision'),legacy_failure,
  EXISTS (SELECT 1 FROM ingest_query_matcher_snapshot s WHERE s."snapshotId"=claimed.config_snapshot_id)
FROM claimed''',
      parameters: QueryParameters.named({
        'now': clock().toUtc(),
        'lease_now': leaseClockForTest?.call().toUtc(),
      }),
      transaction: tx,
      timeoutInSeconds: 5,
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return _Raw(
      row[0]! as DateTime,
      row[1]! as String,
      row[2]! as String,
      row[3]! as String,
      row[4]! as int,
      row[5]! as int,
      row[6]! as bool,
      row[7]! as bool,
    );
  }

  Future<void> _leaseRaw(Transaction tx, _Deadline deadline, _Raw raw) async {
    await _limits(tx, deadline);
    await session.db.unsafeExecute(
      '''UPDATE raw_inbox SET attempt_revision=@revision, lease_token=@revision,
  wide_deferred=wide_deferred AND lease_token IS NULL,
  lease_until=coalesce(@now::timestamptz,correlia_now())+interval '30 seconds'
WHERE observed_at=@observed AND raw_id=@id::uuid''',
      parameters: QueryParameters.named({
        'observed': raw.observed,
        'id': raw.id,
        'revision': raw.revision,
        'now': leaseClockForTest?.call().toUtc(),
      }),
      transaction: tx,
      timeoutInSeconds: 5,
    );
    deadline.check();
  }

  Future<int?> _fenceLease(Transaction tx, _Deadline deadline, _Raw raw) async {
    final rows = await _probe(
      tx,
      deadline,
      (probe) => session.db.unsafeQuery(
        '''SELECT status,config_snapshot_id,processing_epoch,attempt_revision,
  lease_token,lease_until,attempt_count
FROM raw_inbox WHERE observed_at=@observed AND raw_id=@id::uuid FOR UPDATE${probe ? ' NOWAIT' : ''}''',
        parameters: QueryParameters.named({
          'observed': raw.observed,
          'id': raw.id,
        }),
        transaction: tx,
        timeoutInSeconds: 5,
      ),
      before: beforeLeaseLockForTest,
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    if (row[0] != 'pending' ||
        row[1] != raw.pin ||
        row[2] != raw.epoch ||
        row[3] != raw.revision ||
        row[4] != raw.revision) {
      return null;
    }
    await _limits(tx, deadline);
    final now =
        leaseClockForTest?.call().toUtc() ??
        (await session.db.unsafeQuery(
              'SELECT correlia_now()',
              transaction: tx,
              timeoutInSeconds: 5,
            )).single[0]!
            as DateTime;
    deadline.check();
    return (row[5]! as DateTime).isAfter(now) ? row[6]! as int : null;
  }

  Future<_RawInputs?> _loadRaw(
    Transaction tx,
    _Deadline deadline,
    _Raw raw,
  ) async {
    await _limits(tx, deadline);
    final rows = await session.db.unsafeQuery(
      '''SELECT body,body_sha256 FROM raw_inbox WHERE observed_at=@observed AND raw_id=@id::uuid
  AND status='pending' AND config_snapshot_id=@pin AND processing_epoch=@epoch
  AND (NOT @leased::boolean OR (
    lease_token=@revision AND lease_until>coalesce(@lease_now::timestamptz,correlia_now())
  ))''',
      parameters: QueryParameters.named({
        'observed': raw.observed,
        'id': raw.id,
        'pin': raw.pin,
        'epoch': raw.epoch,
        'leased': raw.leased,
        'revision': raw.revision,
        'lease_now': raw.leased ? leaseClockForTest?.call().toUtc() : null,
      }),
      transaction: tx,
      timeoutInSeconds: 5,
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    final bytes = switch (row[0]) {
      Uint8List value => value,
      ByteData value => value.buffer.asUint8List(
        value.offsetInBytes,
        value.lengthInBytes,
      ),
      _ => throw StateError('Unexpected raw byte representation'),
    };
    final inputs = await readDecodeInputs(
      session,
      tx,
      RawKey(raw.observed, raw.id),
      raw.pin,
      sourceId: raw.source,
      digest: row[1]! as String,
      bytes: bytes,
      refreshDeadline: () => _limits(tx, deadline),
    );
    int? floorMicros;
    if (raw.replayed && raw.legacyFailure && inputs.kind is Icinga2SourceKind) {
      await _limits(tx, deadline);
      final floors = await session.db.unsafeQuery(
        '''SELECT effective_floor FROM pipeline_icinga2_replay_floor
WHERE singleton=1 AND isfinite(effective_floor)''',
        transaction: tx,
        timeoutInSeconds: 5,
      );
      floorMicros =
          (floors.singleOrNull?[0] as DateTime?)?.microsecondsSinceEpoch;
    }
    deadline.check();
    return (bytes: bytes, inputs: inputs, floorMicros: floorMicros);
  }

  _Preparation _prepareRaw(_Deadline deadline, _Raw raw, _RawInputs loaded) {
    final (:bytes, :inputs, :floorMicros) = loaded;
    if (inputs.rejection case final rejection?) {
      return _RejectedRaw((code: rejection.code, path: null));
    }
    final kind = inputs.kind!;
    if (kind is Icinga2SourceKind && icinga2Decoder == null) {
      return const _RejectedRaw((code: 'unsupported_kind', path: null));
    }
    final snapshot = inputs.snapshot;
    final outputIds = (inputs.source!['output_ids'] as List<Object?>)
        .cast<String>()
        .toSet();
    final outputRows = (snapshot['outputs'] as List<Object?>)
        .cast<Map<String, Object?>>();
    final matcher = snapshot.containsKey('matcher')
        ? MatcherDocument.fromSnapshot(snapshot['matcher'], {
            for (final output in outputRows) output['id'] as String,
          }, runMode: session.serverpod.runMode)
        : MatcherDocument.empty;
    if (matcher.hasQueries != raw.leased) {
      throw StateError('Processing pin does not match its query marker');
    }
    final subscribers =
        (snapshot['incident_output_ids'] as List<Object?>?)
            ?.cast<String>()
            .toSet() ??
        const <String>{};
    final registry = <String, QueueDestination>{
      for (final output in outputRows)
        if (outputIds.contains(output['id']) ||
            subscribers.contains(output['id']) ||
            matcher.outputIds.contains(output['id']))
          output['id'] as String: QueueDestination.fromSnapshot(output),
    };
    final stream = inputs.stream;
    final items = <_Prepared>[];
    final DecodedBatch batch;
    final String? syncId;
    try {
      deadline.check();
      final decoded = decodeRow(
        inputs,
        bytes,
        processedAt: _timestamp(clock()),
        icinga2Decoder: icinga2Decoder ?? decodeIcinga2Request,
      );
      batch = decoded.batch;
      syncId = decoded.syncId;
      for (final event in batch.events) {
        deadline.check();
        final source = event.sourceTime!;
        final receipt = stream ? _date(event.observedAt) : raw.observed;
        var disposition = classifyEvidence(source, receipt);
        // The replay floor can make evidence late but cannot lift quarantine.
        final legacyLate =
            floorMicros != null &&
            (source.seconds * 1000000 + source.nanos ~/ 1000 < floorMicros ||
                receipt.microsecondsSinceEpoch +
                        stateSkewAllowance.inMicroseconds <
                    floorMicros);
        if (legacyLate && disposition != EvidenceDisposition.futureDated) {
          disposition = EvidenceDisposition.late;
        }
        final data = CloudEvent(event: event).toJsonBytes();
        items.add(
          _Prepared(event, disposition, data, legacyLate, items.length),
        );
      }
    } on EventValidationError catch (error) {
      return _RejectedRaw((
        code: error.code,
        path: stream
            ? error.path
            : safeFailurePath(
                error.path,
                kind,
                mapping: inputs.mapping,
                senderPath: switch (error) {
                  EventPointerError(:final segments) => segments,
                  EventFieldError() => null,
                },
              ),
      ));
    }
    // List.sort is not stable; preserve the first occurrence of each ID.
    items.sort((a, b) {
      final byId = a.event.eventId.compareTo(b.event.eventId);
      return byId != 0 ? byId : a.position.compareTo(b.position);
    });
    deadline.check();
    return _PreparedRaw(
      kind: kind,
      stream: stream,
      batch: batch,
      syncId: syncId,
      items: items,
      matcher: matcher,
      correlation: snapshot.containsKey('correlation')
          ? CorrelationDocument.parse(
              snapshot['correlation'],
              fromSnapshot: true,
            )
          : CorrelationDocument.empty,
      outputIds: outputIds,
      registry: registry,
      outputs: [for (final id in outputIds) registry[id]!],
      incidentOutputs: [for (final id in subscribers) registry[id]!],
    );
  }
}
