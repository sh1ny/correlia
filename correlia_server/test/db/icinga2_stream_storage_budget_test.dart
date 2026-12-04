import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/ingest/icinga2/stream/database.dart';
import 'package:correlia_server/src/ingest/icinga2/stream/supervisor.dart';
import 'package:correlia_server/src/output/output_relay.dart';
import 'package:correlia_server/src/output/relay_deadline.dart';
import 'package:correlia_server/src/output/webhook_output.dart';
import 'package:correlia_server/src/pipeline/maintenance.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:test/test.dart';
import 'package:serverpod/serverpod.dart' show QueryParameters, Session;

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/icinga2_consumer_loopback.dart';
import '../support/icinga2_pipeline.dart';
import '../support/icinga2_stream_pipeline.dart';
import '../support/icinga2_test_db_changes.dart';
import '../support/secret_fixture.dart';
import '../support/storage_budget.dart';
import '../support/stream_reader_clock.dart';

/// Runs the real leased stream against shipped fixtures with one Dart/SQL clock.
///
/// Socket, commit and acknowledgement barriers gate clock advances. The test
/// timeout is a hang guard, not a deadline the test expects to hit.
void main() {
  withServerpod(
    'A draining Icinga2 stream and its retained budget',
    (builder, _) {
      test('one_clock_reaches_stream_sync_relay_and_retention', () async {
        final run = await _StreamRun.open(builder.build());
        await run.start();
        final observed = run.now();
        await run.send('drain');
        await run.changes.until(
          () async => await countRows(run.session, 'raw_inbox') == 1,
        );
        final raw = (await run.session.db.unsafeQuery(
          'SELECT observed_at,correlia_now() FROM raw_inbox',
        )).single;
        expect(raw.toList(), [observed, run.now()]);
        final ids = await run.drain();
        expect(ids, hasLength(1));
        expect(run.acknowledged, ids);
        final terminal = (await run.session.db.unsafeQuery('''
          SELECT status,terminal_at FROM outbox
        ''')).single;
        expect(terminal.toList(), ['delivered', run.now()]);
        await run.stop();
        await run.reclaim();
        expect(await countRows(run.session, 'outbox'), 1);
        await run.advance(const Duration(days: 1, seconds: 1));
        await run.reclaim();
        for (final table in ['outbox', 'events', 'raw_inbox']) {
          expect(await countRows(run.session, table), 0, reason: table);
        }
      }, timeout: const Timeout(Duration(minutes: 5)));

      test(
        'draining_stream_pauses_then_resumes_across_two_retention_boundaries',
        () async {
          final cap = _budget['disk_budget_bytes']! + pipelineFanoutLimit;
          final run = await _StreamRun.open(
            builder.build(),
            policy: {
              ..._budget,
              'disk_budget_bytes': cap,
              'pending_max_age_seconds': const Duration(days: 3).inSeconds,
            },
          );
          await run.start();
          final protected = await run.seedProtectedWork();
          Future<void> checkEnvelope() async {
            final charge = await reconcileStorage(run.session);
            expect(charge.retained + charge.reserved, lessThanOrEqualTo(cap));
          }

          await checkEnvelope();
          final accepted = <String>[];
          final first = run.now();
          await run.send('first');
          await run.waitForRaw(first);
          await checkEnvelope();
          accepted.addAll(await run.drain());
          await run.stop();
          await run.advance(const Duration(days: 1, seconds: 1));
          await run.start();
          await run.reclaim();
          expect(await countRows(run.session, 'outbox'), 0);
          expect(await run.protectedWork(), protected);
          await checkEnvelope();

          final middle = run.now();
          await run.send('middle', bodyPadding: 8 * 1024);
          await run.waitForRaw(middle);
          await checkEnvelope();
          accepted.addAll(await run.drain());
          await run.stop();
          await run.advance(
            middle
                .add(const Duration(days: 1))
                .subtract(const Duration(seconds: 1))
                .difference(run.now()),
          );
          await run.start();
          final candidate = run.now();
          final receipts = await run.receiptCount();
          await run.send('last', bodyPadding: 60 * 1024);
          await run.expectStoragePause(candidate, protectedRows: 2);
          await checkEnvelope();
          expect(await run.receiptCount(), receipts);
          expect(await countRows(run.session, 'outbox'), 1);
          await run.retryArmed();
          await run.advance(const Duration(seconds: 1));
          await run.retryArmed();
          await run.reclaim();
          expect(await countRows(run.session, 'outbox'), 1);
          await run.advance(const Duration(seconds: 1));
          await run.retryArmed();
          await run.reclaim();
          expect(await countRows(run.session, 'outbox'), 0);
          expect(await run.protectedWork(), protected);
          await checkEnvelope();
          await run.advance(const Duration(seconds: 1));
          await run.waitForRaw(candidate);
          await checkEnvelope();
          accepted.addAll(await run.drain());
          expect(accepted, hasLength(3));
          expect(accepted.toSet(), hasLength(3));
          expect(run.acknowledged, accepted);
          expect(await run.receiptCount(), receipts + 1);
        },
        timeout: const Timeout(Duration(minutes: 5)),
      );

      test(
        'storage_pause_without_excess_lag_keeps_lease_and_receipt',
        () async {
          final run = await _StreamRun.open(builder.build(), policy: _budget);
          await run.start();
          final earlier = run.now();
          await run.send('earlier', bodyPadding: 8 * 1024);
          await run.waitForRaw(earlier);
          final earlierIds = await run.drain();
          await run.stop();
          await run.advance(
            earlier
                .add(const Duration(days: 1))
                .subtract(const Duration(seconds: 1))
                .difference(run.now()),
          );
          await run.start();
          final lease = await run.leaseStatus();
          final candidate = run.now();
          final receipts = await run.receiptCount();
          await run.send('candidate', bodyPadding: 60 * 1024);
          await run.expectStoragePause(candidate);
          expect(await run.receiptCount(), receipts);
          await run.retryArmed();
          await run.advance(const Duration(seconds: 1));
          await run.retryArmed();
          await run.advance(const Duration(seconds: 1));
          await run.retryArmed();
          await run.reclaim();
          await run.advance(const Duration(seconds: 1));
          await run.waitForRaw(candidate);
          expect(await run.receiptCount(), receipts + 1);
          final candidateIds = await run.drain();
          expect(candidateIds, hasLength(1));
          expect(run.acknowledged, [...earlierIds, ...candidateIds]);
          expect(await run.leaseStatus(), lease);
        },
        timeout: const Timeout(Duration(minutes: 5)),
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}

const _budget = {
  'disk_budget_bytes': pipelineFanoutLimit + 64 * 1024,
  'disk_watermark_percent': 100,
};

final class _StreamRun {
  _StreamRun(this.session, this.peer, this.changes, this.snapshot);

  final Session session;
  final IcingaConsumerLoopback peer;
  final IcingaTestDbChanges changes;
  final String snapshot;
  final clock = StreamReaderClock();
  final acknowledged = <String>[];
  Icinga2StreamSupervisor? _supervisor;
  final _log = <String>[];
  int _starts = 0;
  int _admissionTimers = 0;
  var _timerArmed = Completer<void>();
  int _seenRetry = 1;

  DateTime now() => streamDbNow.add(clock.elapsed);
  Duration elapsed() => clock.elapsed;
  Duration Function() deadlineClock() {
    final start = elapsed();
    return () => elapsed() - start;
  }

  static Future<_StreamRun> open(
    Session session, {
    Map<String, Object?>? policy,
  }) async {
    await clearPipelineTables(session);
    await session.db.unsafeSimpleExecute('''
      TRUNCATE icinga2_stream_lease, icinga2_stream_status, icinga2_admitted_batch;
      CREATE TABLE fixture_clock (instant timestamptz NOT NULL);
      INSERT INTO fixture_clock VALUES ('${streamDbNow.toIso8601String()}');
      CREATE OR REPLACE FUNCTION correlia_now() RETURNS timestamptz
        LANGUAGE sql VOLATILE AS 'SELECT instant FROM fixture_clock';
      CREATE OR REPLACE FUNCTION correlia_measure_database() RETURNS bigint
        LANGUAGE sql VOLATILE RETURN 0::bigint;
      UPDATE pipeline_disk_sample SET sampled_at='-infinity';
    ''');
    addTearDown(
      () => session.db.unsafeSimpleExecute('''
      CREATE OR REPLACE FUNCTION correlia_now() RETURNS timestamptz
        LANGUAGE sql VOLATILE RETURN pg_catalog.clock_timestamp();
      CREATE OR REPLACE FUNCTION correlia_measure_database() RETURNS bigint
        LANGUAGE sql VOLATILE RETURN pg_database_size(current_database());
      DROP TABLE fixture_clock;
    '''),
    );
    final peer = await IcingaConsumerLoopback.start(strictSocketErrors: true);
    addTearDown(peer.close);
    final changes = await IcingaTestDbChanges.start(session.serverpod, [
      'icinga2_stream_status',
      'icinga2_sync_progress',
      'icinga2_admitted_batch',
      'raw_inbox',
    ]);
    addTearDown(changes.close);
    final receiver = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => receiver.close(force: true));
    final snapshot = await publishStreamDb(
      session,
      apiUrl: peer.url.toString(),
      outputUrl: 'http://127.0.0.1:${receiver.port}/events',
      clock: () => streamDbNow,
      pipelineOperations: {
        'raw_retention_days': 1,
        'event_retention_days': 1,
        'outbox_retention_days': 1,
        ...?policy,
      },
    );
    final run = _StreamRun(session, peer, changes, snapshot);
    receiver.listen((request) async {
      final body = await request.fold(
        BytesBuilder(copy: false),
        (b, chunk) => b..add(chunk),
      );
      run.acknowledged.add(CloudEvent.decode(body.takeBytes()).event.eventId);
      request.response.statusCode = HttpStatus.noContent;
      await request.response.close();
    });
    addTearDown(run.stop);
    return run;
  }

  Future<void> start() async {
    final endpoint = await StreamDatabaseEndpoint.resolve(session.serverpod);
    peer.services = [
      streamDbCheck(now(), state: 0, service: 'sync-only', sync: true),
    ];
    final number = ++_starts;
    final connected = Completer<void>();
    final failed = Completer<Never>();
    failed.future.ignore();
    Future<T> checked<T>(Future<T> until) =>
        peer.checked(Future.any<T>([until, failed.future]));
    final supervisor = _supervisor = Icinga2StreamSupervisor(
      holder: 'storage-budget-test',
      openDatabase: (_) => endpoint.open(),
      runMode: 'test',
      log: (line) {
        _log.add(line);
        if (line.endsWith(' connected') && !connected.isCompleted) {
          connected.complete();
        }
        if ((line.contains(' backoff ') ||
                line.endsWith(' database') ||
                line.contains(' supervisor ')) &&
            !failed.isCompleted) {
          failed.completeError(StateError(_log.join('\n')));
        }
      },
      receiptClockForTest: now,
      supervisorClockForTest: elapsed,
      readerClockForTest: elapsed,
      readerScheduleForTest: clock.schedule,
      leaseScheduleForTest: clock.schedule,
      revisionScheduleForTest: clock.schedule,
      syncScheduleForTest: clock.schedule,
      headerScheduleForTest: clock.schedule,
      backoffScheduleForTest: clock.schedule,
      loadTargets: () async => [
        StreamTarget(
          sourceId: icinga2DbSourceId,
          snapshotId: snapshot,
          namespace: icinga2DbSourceId,
          password: utf8.encode('valid-fixture-password'),
          ca: peer.ca,
          options: IcingaStreamOptions(
            url: peer.url,
            username: 'correlia',
            passwordRef: 'password',
            caRef: 'ca',
            syncInterval: const Duration(hours: 1),
            stateTypePolicy: StreamStateTypePolicy.softAndHard,
            maxPendingRows: 100,
          ),
        ),
      ],
    );
    supervisor.start();
    await checked(peer.waitForSubscriptions(number));
    await checked(peer.waitForObjectResponses(number));
    await checked(connected.future);
    final admitted = (await session.db.unsafeQuery('''
      SELECT rows_admitted,read_end_at FROM icinga2_sync_progress
      WHERE started_at=correlia_now()
    ''')).single;
    expect(admitted.toList(), [1, now()]);
    expect(await drain(), isEmpty);
    final sync = (await session.db.unsafeQuery('''
      SELECT phase,ended_at FROM icinga2_sync_progress
      WHERE started_at=correlia_now()
    ''')).single;
    expect(sync.toList(), ['complete', now()]);
  }

  Future<void> stop() async {
    final supervisor = _supervisor;
    if (supervisor == null) return;
    _supervisor = null;
    peer.expectSubscriptionDisconnects();
    await supervisor.stop();
    await peer.waitForDisconnects(peer.subscriptionsReady);
    final stillHeld = await session.db.unsafeQuery('''
      SELECT 1 FROM icinga2_stream_lease WHERE "expiresAt">correlia_now()
    ''');
    expect(stillHeld, isEmpty, reason: _log.join('\n'));
  }

  Future<void> advance(Duration by) async {
    await session.db.unsafeQuery(
      'UPDATE fixture_clock SET instant=@instant',
      parameters: QueryParameters.named({'instant': now().add(by)}),
    );
    clock.advance(by);
  }

  Future<void> send(String service, {int bodyPadding = 0}) async {
    _admissionTimers = 0;
    _seenRetry = 1;
    clock.onSchedule = (delay) {
      if (delay != const Duration(seconds: 1)) return;
      _admissionTimers++;
      final old = _timerArmed;
      _timerArmed = Completer<void>();
      old.complete();
    };
    final event = streamDbCheck(now(), service: service);
    if (bodyPadding > 0) {
      (event['check_result']! as Map<String, Object?>)['output'] =
          'x' * bodyPadding;
    }
    await peer.send(event);
    while (_admissionTimers == 0) {
      await peer.checked(_timerArmed.future);
    }
    await advance(const Duration(seconds: 1));
  }

  Future<void> retryArmed() async {
    while (_admissionTimers <= _seenRetry) {
      await peer.checked(_timerArmed.future);
    }
    _seenRetry++;
  }

  Future<bool> hasRaw(DateTime observed) async => (await session.db.unsafeQuery(
    'SELECT 1 FROM raw_inbox WHERE observed_at=@at',
    parameters: QueryParameters.named({'at': observed}),
  )).isNotEmpty;

  Future<void> waitForRaw(DateTime observed) =>
      changes.until(() => hasRaw(observed));

  Future<int> receiptCount() => countRows(session, 'icinga2_admitted_batch');

  Future<void> expectStoragePause(
    DateTime observed, {
    int protectedRows = 0,
  }) async {
    Future<bool> paused() async => (await session.db.unsafeQuery('''
      SELECT 1 FROM icinga2_stream_status
      WHERE state='paused' AND "lastErrorClass"='storage'
    ''')).isNotEmpty;
    await changes.until(() async => await paused() || await hasRaw(observed));
    expect(
      await hasRaw(observed),
      isFalse,
      reason: 'over-budget raw row committed',
    );
    expect(await paused(), isTrue);
    expect(
      await session.db.unsafeQuery('''
      SELECT status FROM raw_inbox WHERE status IN ('pending','failed')
    '''),
      hasLength(protectedRows),
    );
  }

  Future<List<List<Object?>>> seedProtectedWork() async {
    await session.db.seedStorageSimpleExecute('''
      INSERT INTO raw_inbox(observed_at,raw_id,source_id,body,body_sha256,content_type,status,next_attempt_at)
      VALUES
        (correlia_now()-interval '1 second', 'a0000000-0000-4000-8000-000000000001', '$icinga2DbSourceId',
          'waiting'::bytea,'waiting','application/json','pending',correlia_now()+interval '3 days'),
        (correlia_now()-interval '1 second', 'a0000000-0000-4000-8000-000000000002', '$icinga2DbSourceId',
          'failed'::bytea,'failed','application/json','failed',NULL);
      SELECT correlia_record_raw_failure(observed_at,raw_id,source_id,'$snapshot',
        'invalid_json',NULL,correlia_now()) FROM raw_inbox WHERE status='failed';
    ''');
    return protectedWork();
  }

  Future<List<List<Object?>>> protectedWork() async => [
    for (final row in await session.db.unsafeQuery('''
      SELECT r.status,r.body,r.next_attempt_at,f.occurrence_id,f.failed_at
      FROM raw_inbox r LEFT JOIN pipeline_dead_letter f
        ON (r.observed_at,r.raw_id)=(f.work_at,f.work_id)
      WHERE r.status IN ('pending','failed') ORDER BY r.status
    '''))
      row.toList(),
  ];

  Future<List<Object?>> leaseStatus() async => (await session.db.unsafeQuery('''
    SELECT generation,"connectionId","lastGapSeq"
    FROM icinga2_stream_lease JOIN icinga2_stream_status USING ("sourceId")
  ''')).single.toList();

  Future<List<String>> drain() async {
    while (true) {
      final worker = PipelineRepository(
        session,
        clock: now,
        elapsedForTest: deadlineClock(),
      );
      final pinned = await worker.pinOne();
      final processed = await worker.processOne();
      if (!pinned && !processed) break;
    }
    final ids = <String>[];
    final repository = OutputRelayRepository(
      session,
      testSecretResolver(session).resolve,
    );
    final output = WebhookOutput(
      runMode: 'test',
      deadline: const Duration(minutes: 5),
    );
    try {
      while (true) {
        final batch = await repository.claim(
          icinga2DbOutputIds.first,
          deadline: RelayDeadline(elapsed: deadlineClock()),
        );
        if (batch == null) break;
        final claim = batch.claims.single;
        final outcome = await output.send(claim.intent!, claim.key!);
        expect(outcome, isA<DeliveryAcknowledged>());
        expect(await repository.completeBatch(batch, [outcome]), isTrue);
        ids.add(claim.eventId);
      }
    } finally {
      output.close();
    }
    return ids;
  }

  Future<void> reclaim() async {
    final maintenance = MaintenanceRepository(session);
    for (final lane in ['expiry', 'outbox', 'events', 'raw']) {
      await maintenance.sweep(lane);
    }
  }
}
