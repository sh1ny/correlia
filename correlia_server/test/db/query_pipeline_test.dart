@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/matcher/query_client.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../support/postgres_lock_witness.dart';
import '../support/secret_fixture.dart';
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;
import 'ingest_config_test.dart' as fixture;
import 'pipeline_test.dart' as support;
import '../support/storage_budget.dart';

const _when = {'field': 'summary', 'op': 'exists'};
Map<String, Object?> _rule(
  String id,
  List<Object?> actions, {
  Object when = _when,
}) => {
  'id': id,
  'when': when,
  'actions': actions,
};
Map<String, Object?> _label(String key, String value) => {
  'type': 'set_label',
  'key': key,
  'value': value,
};
Map<String, Object?> _query(String expr, [String key = 'sample']) => {
  'type': 'query',
  'target': 'prom',
  'expr': expr,
  'key': key,
};
Map<String, Object?> _matcher(List<Object?> rules, {Uri? target}) => {
  'language': 'matcher',
  'version': 1,
  'rules': rules,
  if (target != null)
    'query_targets': {
      'prom': {'url': target.toString()},
    },
};
Object _alert(String name, {DateTime? at}) => payload.alert(
  startsAt: (at ?? support.now).toIso8601String(),
  labels: {'alertname': name},
);
String _sample(String value) => jsonEncode({
  'status': 'success',
  'data': {
    'resultType': 'scalar',
    'result': [0, value],
  },
});

final class _Endpoint {
  _Endpoint(this.server, this.client);
  final HttpServer server;
  final MatcherQueryClient client;
  final expressions = <String>[];
  Uri get url => Uri.parse('http://127.0.0.1:${server.port}/api/v1/query');

  static Future<_Endpoint> start(
    FutureOr<String> Function(String) respond,
  ) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = MatcherQueryClient(arm: (_, _) => () {});
    final endpoint = _Endpoint(server, client);
    addTearDown(() async {
      client.close();
      await server.close(force: true);
    });
    server.listen((request) async {
      final form = Uri.splitQueryString(
        await utf8.decoder.bind(request).join(),
      );
      final expr = form['query']!;
      endpoint.expressions.add(expr);
      final body = await respond(expr);
      try {
        request.response.write(body);
        await request.response.close();
      } on HttpException {
        // An expired attempt may have already closed its connection.
      } on SocketException {
        // An expired attempt may have already closed its connection.
      }
    });
    return endpoint;
  }
}

Future<Map<String, Object?>> _raw(Session session) async =>
    (await session.db.unsafeQuery(
      '''SELECT raw_id::text AS id, config_snapshot_id AS pin,
      status, lease_token, lease_until, attempt_count, attempt_revision, next_attempt_at, outcome_json
      FROM raw_inbox''',
    )).single.toColumnMap();

Future<List<CanonicalEvent>> _events(Session session) async => [
  for (final row in await session.db.unsafeQuery('SELECT payload FROM events'))
    CloudEvent.decode(row[0]! as Uint8List).event,
];

Matcher _emptyLeasePending(String pin) => allOf(
  containsPair('pin', pin),
  containsPair('status', 'pending'),
  containsPair('attempt_count', 0),
  containsPair('next_attempt_at', null),
  containsPair('outcome_json', null),
);

void main() {
  final cluster = LockWitnessCluster();
  tearDownAll(cluster.close);
  withServerpod(
    'leased query processing',
    (builder, _) {
      late Session session;
      late IngestConfigRepository repo;
      late DateTime leaseNow;
      late int revision;

      setUp(() async {
        session = builder.build();
        await initializeIngestSchema(session);
        await session.db.unsafeSimpleExecute(
          '''TRUNCATE ingest_config_snapshot, ingest_source,
        secret_record, events, outbox, raw_inbox, observation_keys, alerts, activity, matcher_failure
        RESTART IDENTITY CASCADE''',
        );
        repo = IngestConfigRepository(session, secretStore: testSecretStore);
        leaseNow = support.now;
        revision = 0;
      });

      Future<IngestBootstrap> publish(
        List<Object?> rules, {
        Uri? target,
        int? outputLimit,
      }) async => repo.publishConfig(
        {
          'format_version': 2,
          'revision': ++revision,
          'expected_active_snapshot': (await repo
              .activeSnapshot())?['snapshotId'],
          'sources': [
            {
              'id': fixture.sourceId,
              'kind': 'alertmanager',
              'enabled': true,
              'credentials': [
                {'type': 'bearer', 'ref': 'token'},
              ],
              'output_ids': [fixture.outputId],
            },
          ],
          'outputs': [
            {
              'id': fixture.outputId,
              'kind': 'webhook',
              'url': 'http://127.0.0.1:9099/events',
              'signing_key_ref': 'key',
            },
          ],
          if (rules.isNotEmpty || target != null)
            'matcher': _matcher(rules, target: target),
          if (outputLimit != null)
            'pipeline_operations': {
              'output_budgets': {
                fixture.outputId: {
                  'max_rows': outputLimit,
                  'overflow_policy': 'block_ingest',
                },
              },
            },
        },
        {'token': fixture.token(1), 'key': fixture.token(2)},
        runMode: 'test',
      );

      PipelineRepository worker(
        _Endpoint endpoint, {
        Duration Function()? evaluationElapsed,
        Duration Function()? commitElapsed,
        Future<void> Function()? afterLease,
        Future<void> Function(Transaction)? afterQueryInputs,
        Future<void> Function(Transaction)? beforeLeaseLock,
        Duration Function(int)? retryDelay,
        void Function()? onRefusal,
        Future<void> Function()? beforeRetryDeferral,
        void Function(String)? beforePatch,
        Session? workerSession,
        int? cap,
      }) => PipelineRepository(
        workerSession ?? builder.build(),
        queryClient: endpoint.client,
        clock: () => support.now,
        leaseClockForTest: () => leaseNow,
        elapsedForTest: commitElapsed ?? () => Duration.zero,
        evaluationElapsedForTest: evaluationElapsed ?? () => Duration.zero,
        afterLeaseForTest: afterLease,
        afterQueryInputsForTest: afterQueryInputs,
        beforeLeaseLockForTest: beforeLeaseLock,
        retryDelay: retryDelay,
        fanoutLimitForTest: cap,
        afterOutputRefusalForTest: onRefusal,
        beforeOutputDeferralRetryForTest: beforeRetryDeferral,
        beforeStagedPatchForTest: beforePatch,
      );

      Future<void> seedAndPin(
        PipelineRepository owner,
        List<Object?> alerts,
      ) async {
        await support.seed(session, alerts);
        expect(await owner.pinOne(), isTrue);
      }

      test('active_query_releases_the_processing_transaction', () async {
        final locked = Completer<void>();
        final hold = ContentionGate();
        final endpoint = await _Endpoint.start((expr) async {
          if (expr == 'up{alert="slow"}') {
            locked.complete();
            await hold.future;
          }
          return _sample('7');
        });
        final snap = await publish([
          _rule('query', [_query('up{alert="{{labels.alertname}}"}')]),
        ], target: endpoint.url);
        late ({int pid, DateTime started}) readTransaction;
        final workerSession = builder.build();
        final first = worker(
          endpoint,
          workerSession: workerSession,
          afterQueryInputs: (tx) async {
            final actor = (await workerSession.db.unsafeQuery(
              'SELECT pid, xact_start FROM pg_stat_activity WHERE pid=pg_backend_pid()',
              transaction: tx,
            )).single;
            readTransaction = (
              pid: actor[0]! as int,
              started: actor[1]! as DateTime,
            );
          },
        );
        await seedAndPin(first, [_alert('slow')]);
        final task = hold.run(first.processOne);
        try {
          await Future.any([
            locked.future,
            task.then<void>((_) => throw StateError('Query did not start')),
          ]);
          final before = await _raw(session);
          expect(before, _emptyLeasePending(snap.snapshotId));
          expect(
            before['lease_until'],
            leaseNow.add(const Duration(seconds: 30)),
          );
          // A pooled backend may already be reused by this probe. Check the
          // original transaction identity, not whether the backend is busy.
          final reading = await session.db.unsafeQuery(
            '''SELECT 1 FROM pg_stat_activity
               WHERE datname=current_database() AND pid=@pid AND xact_start=@started''',
            parameters: QueryParameters.named({
              'pid': readTransaction.pid,
              'started': readTransaction.started,
            }),
          );
          expect(
            reading,
            isEmpty,
            reason: 'query started before its read transaction ended',
          );
          final probe = await session.db.transaction(
            (tx) => session.db.unsafeQuery(
              "SELECT 1 FROM raw_inbox WHERE raw_id=@id::uuid FOR UPDATE NOWAIT",
              parameters: QueryParameters.named({'id': before['id']}),
              transaction: tx,
            ),
          );
          expect(probe, hasLength(1));
          expect(await _events(session), isEmpty);
          expect(await support.count(session, 'outbox'), 0);
          final second = worker(endpoint);
          await seedAndPin(second, [_alert('fast')]);
          expect(await second.processOne(), isTrue);
          expect((await _events(session)).single.labels['alertname'], 'fast');
        } finally {
          await hold.join();
        }
        expect(await task, isTrue);
        expect(await support.count(session, 'outbox'), 2);
      });

      test('takeover_fences_commit_error_and_deferral', () async {
        final endpoint = await _Endpoint.start((_) => _sample('3'));
        for (final path in ['commit', 'error', 'deferral']) {
          final snap = await publish(
            [
              _rule('query', [_query('up')]),
            ],
            target: endpoint.url,
            outputLimit: path == 'deferral' ? 1000 : null,
          );
          if (path == 'deferral') {
            final filler = worker(endpoint);
            await seedAndPin(filler, [_alert('fill')]);
            expect(await filler.processOne(), isTrue);
            await session.db.seedStorageExecute(
              "DELETE FROM raw_inbox WHERE status='done'",
            );
            // Fill the remaining lane with real outbox rows while preserving
            // the production minimum for a blocking destination.
            await session.db.seedStorageExecute('''
              INSERT INTO outbox(created_at,delivery_id,event_observed_at,event_id,
                event_disposition,output_id,config_snapshot_id,target_url,
                signing_key_ref,signing_key_commitment,payload)
              SELECT created_at,gen_random_uuid(),event_observed_at,event_id,
                event_disposition,output_id,config_snapshot_id,target_url,
                signing_key_ref,signing_key_commitment,payload
              FROM outbox CROSS JOIN generate_series(1,999)
            ''');
          }
          final held = Completer<void>();
          final gate = ContentionGate();
          Duration elapsed = Duration.zero;
          final first = worker(
            endpoint,
            commitElapsed: () => elapsed,
            beforeLeaseLock: path != 'commit'
                ? null
                : (_) async {
                    held.complete();
                    await gate.future;
                  },
            afterLease: path != 'error'
                ? null
                : () async {
                    held.complete();
                    await gate.future;
                    throw StateError('fixture processing failure');
                  },
            onRefusal: path != 'deferral'
                ? null
                : () => elapsed = pipelineRowDeadline,
            beforeRetryDeferral: path != 'deferral'
                ? null
                : () async {
                    elapsed = Duration.zero;
                    held.complete();
                    await gate.future;
                  },
          );
          await seedAndPin(first, [_alert(path)]);
          final old = gate.run(first.processOne);
          final replacementGate = ContentionGate();
          try {
            await Future.any([
              held.future,
              old.then<void>(
                (_) => throw StateError('Owner did not reach the barrier'),
              ),
            ]);
            final before = await _raw(session);
            expect(before['pin'], snap.snapshotId);
            await publish([]);
            if (path == 'deferral') {
              await session.db.seedStorageExecute('DELETE FROM outbox');
            }
            leaseNow = leaseNow.add(const Duration(seconds: 30));
            final replaced = Completer<void>();
            final replacement = worker(
              endpoint,
              afterLease: () async {
                replaced.complete();
                await replacementGate.future;
              },
            );
            final newer = replacementGate.run(replacement.processOne);
            await Future.any([
              replaced.future,
              newer.then<void>(
                (_) => throw StateError('Replacement did not lease the row'),
              ),
            ]);
            final pending = await _raw(session);
            expect(pending, _emptyLeasePending(snap.snapshotId));
            expect(
              pending['lease_token'],
              greaterThan(before['lease_token']! as int),
            );

            const tables = [
              'events',
              'outbox',
              'observation_keys',
              'alerts',
              'pipeline_failures',
              'matcher_failure',
              'pipeline_output_demand',
            ];
            Future<List<int>> sizes() async => [
              for (final table in tables) await support.count(session, table),
            ];
            final effects = await sizes();
            await gate.join();
            expect(await old, isTrue);
            expect(await _raw(session), pending);
            expect(await sizes(), effects);

            await replacementGate.join();
            expect(await newer, isTrue);
            final successful = await _raw(session);
            expect(
              successful,
              allOf(
                containsPair('pin', snap.snapshotId),
                containsPair('status', 'done'),
                containsPair('lease_token', null),
                containsPair('attempt_count', 0),
                containsPair('next_attempt_at', null),
              ),
            );
            expect(successful['attempt_revision'], pending['lease_token']);
            expect(await support.count(session, 'pipeline_output_demand'), 0);
            expect(
              (await _events(session))
                  .where((event) => event.labels['alertname'] == path)
                  .single
                  .labels['sample'],
              '3',
            );
            await session.db.seedStorageExecute('DELETE FROM raw_inbox');
            await session.db.seedStorageExecute('DELETE FROM outbox');
          } finally {
            await replacementGate.join();
            await gate.join();
          }
        }
      });

      test('post_lock_lease_expiry_fences_a_waiting_writer', () async {
        final endpoint = await _Endpoint.start((_) => _sample('4'));
        final snap = await publish([
          _rule('query', [_query('up')]),
        ], target: endpoint.url);
        final leased = Completer<void>();
        final waiting = Completer<LockActor>();
        final beginCommit = Completer<void>();
        addTearDown(() {
          if (!beginCommit.isCompleted) beginCommit.complete();
        });
        final witness = await PostgresLockWitness.start(session);
        final sessionForFirst = builder.build();
        addTearDown(witness.close);
        final gate = ContentionGate();
        final first = worker(
          endpoint,
          workerSession: sessionForFirst,
          afterLease: () async {
            leased.complete();
            await beginCommit.future;
          },
          beforeLeaseLock: (tx) async {
            waiting.complete(
              await pooledLockActor(
                sessionForFirst,
                tx,
                waiter: SqlTimeouts.pipelineWork,
              ),
            );
          },
        );
        await seedAndPin(first, [_alert('stale')]);
        final old = first.processOne();
        try {
          await Future.any([
            leased.future,
            old.then<void>((_) => throw StateError('Lease was not committed')),
          ]);
          final holder = builder.build();
          final locking = Completer<LockActor>();
          final acquire = gate.run(
            () => holder.db.transaction((tx) async {
              await holder.db.unsafeQuery(
                'SELECT 1 FROM raw_inbox FOR UPDATE',
                transaction: tx,
              );
              locking.complete(await pooledLockActor(holder, tx));
              await gate.future;
            }),
          );
          final blocker = await Future.any([
            locking.future,
            acquire.then<LockActor>(
              (_) => throw StateError('Raw lock missing'),
            ),
          ]);
          beginCommit.complete();
          final waiter = await Future.any([
            waiting.future,
            old.then<LockActor>((_) => throw StateError('Writer did not wait')),
          ]);
          await witness.blockedBy(
            waiter,
            blocker,
            old,
            statement: 'FROM raw_inbox WHERE observed_at=',
            advisory: false,
          );
          leaseNow = leaseNow.add(const Duration(seconds: 30));
        } finally {
          if (!beginCommit.isCompleted) beginCommit.complete();
          await gate.join();
        }
        expect(await old, isTrue);
        expect(await _raw(session), _emptyLeasePending(snap.snapshotId));
        expect(await _events(session), isEmpty);
        expect(await support.count(session, 'outbox'), 0);
        expect(await worker(endpoint).processOne(), isTrue);
        expect((await _events(session)).single.labels['sample'], '4');
      });

      test('rolled_back_query_attempt_keeps_its_original_pin', () async {
        final endpoint = await _Endpoint.start((_) => _sample('5'));
        final snap = await publish([
          _rule('query', [_query('up')]),
          _rule('failed', [_query('up{instance="{{labels.missing}}"}')]),
        ], target: endpoint.url);
        // Sequence updates survive rollback, unlike the rows the trigger sees.
        addTearDown(
          () => session.db.unsafeSimpleExecute('''
          DROP TRIGGER IF EXISTS test_query_commit_failure ON raw_inbox;
          DROP FUNCTION IF EXISTS test_query_commit_failure();
          DROP SEQUENCE IF EXISTS test_query_commit_witness;
        '''),
        );
        await session.db.unsafeSimpleExecute(r'''
          CREATE SEQUENCE test_query_commit_witness;
          CREATE FUNCTION test_query_commit_failure() RETURNS trigger
          LANGUAGE plpgsql AS $$
          BEGIN
            IF (SELECT count(*) FROM outbox) = 1 AND EXISTS (
              SELECT FROM matcher_failure
              WHERE rule_id='failed' AND failure_count=1
            ) THEN
              PERFORM nextval('test_query_commit_witness');
            END IF;
            RAISE EXCEPTION 'test rollback at raw completion';
          END;
          $$;
          CREATE TRIGGER test_query_commit_failure
            BEFORE UPDATE OF status ON raw_inbox
            FOR EACH ROW WHEN (NEW.status='done')
            EXECUTE FUNCTION test_query_commit_failure()
        ''');
        final broken = worker(endpoint, retryDelay: (_) => Duration.zero);
        await seedAndPin(broken, [_alert('rollback')]);
        expect(await broken.processOne(), isTrue);
        expect(
          (await session.db.unsafeQuery(
            'SELECT is_called FROM test_query_commit_witness',
          )).single[0],
          isTrue,
          reason: 'The commit must have inserted the intent and matcher count',
        );
        expect(
          await _raw(session),
          allOf(
            containsPair('pin', snap.snapshotId),
            containsPair('status', 'pending'),
            containsPair('lease_token', null),
            containsPair('attempt_count', 1),
            containsPair('outcome_json', null),
          ),
        );
        expect(await _events(session), isEmpty);
        expect(await support.count(session, 'outbox'), 0);
        expect(await support.count(session, 'observation_keys'), 0);
        expect(await support.count(session, 'matcher_failure'), 0);
        expect(await support.count(session, 'alerts'), 0);

        await session.db.unsafeExecute(
          'DROP TRIGGER test_query_commit_failure ON raw_inbox',
        );
        await publish([]);
        expect(await worker(endpoint).processOne(), isTrue);
        expect(
          await _raw(session),
          allOf(
            containsPair('pin', snap.snapshotId),
            containsPair('status', 'done'),
            containsPair('attempt_count', 1),
          ),
        );
        final event = (await _events(session)).single;
        expect(event.labels['sample'], '5');
        expect(
          event.pipeline.enrichmentErrors.single.code,
          'query_input_missing',
        );
        expect(await support.count(session, 'outbox'), 1);
        expect(await support.count(session, 'observation_keys'), 1);
        expect(
          (await session.db.unsafeQuery(
            'SELECT rule_id, failure_count FROM matcher_failure',
          )).single.toList(),
          ['failed', 1],
        );
        expect(endpoint.expressions, ['up', 'up']);
      });

      test('stopping_a_worker_with_an_expired_query_keeps_its_pin', () async {
        final arrived = Completer<void>();
        final response = Completer<void>();
        var requests = 0;
        final endpoint = await _Endpoint.start((_) async {
          final request = ++requests;
          if (request == 1) {
            arrived.complete();
            await response.future;
          }
          return _sample('$request');
        });
        final original = await publish([
          _rule('query', [_query('up')]),
        ], target: endpoint.url);
        final successor = worker(endpoint);
        await seedAndPin(successor, [_alert('interrupted')]);
        final running = PipelineSubsystem(
          openSession: () =>
              session.serverpod.createSession(enableLogging: false),
          repositoryForTest: (session) =>
              worker(endpoint, workerSession: session),
        );
        addTearDown(() async {
          if (!response.isCompleted) response.complete();
          await running.stop();
        });
        await running.start();
        await arrived.future;
        var stopped = false;
        final shutdown = running.stop().then((_) => stopped = true);
        final leased = await _raw(session);
        expect(leased, _emptyLeasePending(original.snapshotId));
        expect(leased['lease_token'], isA<int>());
        expect(stopped, isFalse);

        // A suspended attempt can outlive its SQL lease even when its query
        // still has local time left. Shutdown must not let it finish the row.
        leaseNow = leaseNow.add(const Duration(seconds: 30));
        response.complete();
        await shutdown;
        expect(await _raw(session), leased);
        expect(await _events(session), isEmpty);
        expect(await support.count(session, 'outbox'), 0);
        expect(await support.count(session, 'observation_keys'), 0);
        expect(await support.count(session, 'matcher_failure'), 0);

        await publish([]);
        expect(await successor.processOne(), isTrue);
        final done = await _raw(session);
        expect(done['status'], 'done');
        expect(done['pin'], original.snapshotId);
        expect(done['lease_token'], isNull);
        expect((await _events(session)).single.labels['sample'], '2');
        expect(await support.count(session, 'outbox'), 1);
        expect(endpoint.expressions, ['up', 'up']);
      });

      test('an_expired_lease_cannot_start_a_query', () async {
        final endpoint = await _Endpoint.start((_) => _sample('9'));
        final snap = await publish([
          _rule('query', [_query('up')]),
        ], target: endpoint.url);
        final paused = worker(
          endpoint,
          afterLease: () async {
            leaseNow = leaseNow.add(const Duration(seconds: 30));
          },
        );
        await seedAndPin(paused, [_alert('expired')]);
        expect(await paused.processOne(), isTrue);
        expect(endpoint.expressions, isEmpty);
        expect(await _raw(session), _emptyLeasePending(snap.snapshotId));
        expect(await _events(session), isEmpty);
        expect(await support.count(session, 'outbox'), 0);

        expect(await worker(endpoint).processOne(), isTrue);
        expect(endpoint.expressions, ['up']);
        expect((await _raw(session))['pin'], snap.snapshotId);
        expect((await _events(session)).single.labels['sample'], '9');
      });

      test('missing_query_input_prevents_all_requests_from_the_rule', () async {
        final endpoint = await _Endpoint.start((_) => _sample('9'));
        await publish([
          _rule('blocked', [
            _label('discard', 'yes'),
            _query('up'),
            _query('up{instance="{{labels.missing}}"}'),
          ]),
          _rule('next', [_label('keep', 'yes')]),
        ], target: endpoint.url);
        final owner = worker(endpoint);
        await seedAndPin(owner, [_alert('missing')]);
        expect(await owner.processOne(), isTrue);

        expect(endpoint.expressions, isEmpty);
        final event = (await _events(session)).single;
        expect(event.labels['discard'], isNull);
        expect(event.labels['sample'], isNull);
        expect(event.labels['keep'], 'yes');
        expect(
          event.pipeline.enrichmentErrors.single.code,
          'query_input_missing',
        );
        expect(await support.count(session, 'outbox'), 1);
      });

      test(
        'evaluation_cutoff_discards_only_incomplete_optional_work',
        () async {
          Duration elapsed = Duration.zero;
          final endpoint = await _Endpoint.start((expr) {
            if (expr == 'second') elapsed = const Duration(seconds: 5);
            return _sample('6');
          });
          await publish([
            _rule('early', [_query('first', 'first')]),
            _rule('interrupted', [_label('discard', 'yes'), _query('second')]),
            _rule('unstarted', [_label('late', 'no')]),
          ], target: endpoint.url);
          final owner = worker(endpoint, evaluationElapsed: () => elapsed);
          await seedAndPin(owner, [_alert('cutoff')]);
          expect(await owner.processOne(), isTrue);
          final event = (await _events(session)).single;
          expect(event.labels['first'], '6');
          expect(event.labels['discard'], isNull);
          expect(event.labels['late'], isNull);
          final raw = await _raw(session);
          expect(raw['attempt_count'], 0);
          expect(
            jsonDecode(raw['outcome_json']! as String),
            containsPair('matcher_unattempted', 1),
          );
          expect(await support.count(session, 'outbox'), 1);
          expect(
            (await session.db.unsafeQuery(
              'SELECT rule_id, failure_count FROM matcher_failure',
            )).single.toList(),
            ['interrupted', 1],
          );
        },
      );

      test(
        'commit_admission_cutoff_keeps_accepted_and_baseline_effects',
        () async {
          Duration elapsed = Duration.zero;
          final endpoint = await _Endpoint.start((_) => _sample('8'));
          await publish([
            _rule('early', [_label('keep', 'yes')]),
            _rule('crosses', [_query('up')]),
            _rule('late', [_label('late', 'no')]),
          ], target: endpoint.url);
          final owner = worker(
            endpoint,
            commitElapsed: () => elapsed,
            beforePatch: (rule) {
              if (rule == 'crosses') elapsed = const Duration(seconds: 8);
            },
          );
          await seedAndPin(owner, [_alert('reserve')]);
          expect(await owner.processOne(), isTrue);
          final event = (await _events(session)).single;
          expect(event.labels['keep'], 'yes');
          expect(event.labels['sample'], isNull);
          expect(event.labels['late'], isNull);
          final raw = await _raw(session);
          expect(raw['attempt_count'], 0);
          expect(
            jsonDecode(raw['outcome_json']! as String),
            containsPair('matcher_unattempted', 1),
          );
          expect(
            (await session.db.unsafeQuery(
              'SELECT rule_id, failure_count FROM matcher_failure',
            )).single.toList(),
            ['crosses', 1],
          );
          expect(await support.count(session, 'outbox'), 1);
        },
      );

      test('observation_and_quarantine_losers_spend_no_fanout', () async {
        final arrived = Completer<void>();
        var losingRequests = 0;
        final gate = ContentionGate();
        final endpoint = await _Endpoint.start((expr) async {
          if (expr.contains('duplicate') || expr.contains('quarantine')) {
            if (++losingRequests == 2) arrived.complete();
            await gate.future;
          }
          return expr.contains('quarantine') ? 'invalid' : _sample('9');
        });
        final duplicate = _alert('duplicate');
        final quarantine = _alert(
          'quarantine',
          at: support.now.add(const Duration(days: 2)),
        );
        await publish([]);
        final reference = worker(endpoint);
        await seedAndPin(reference, [_alert('baseline')]);
        expect(await reference.processOne(), isTrue);
        final baselineBytes =
            (await session.db.unsafeQuery(
                  'SELECT octet_length(payload) FROM events',
                )).single[0]!
                as int;
        await session.db.seedStorageExecute('DELETE FROM raw_inbox');
        await publish([
          _rule('context', [_query('up{alert="{{labels.alertname}}"}')]),
        ], target: endpoint.url);
        final loser = worker(endpoint, cap: baselineBytes * 2 + 400);
        await seedAndPin(loser, [duplicate, quarantine, _alert('retained')]);
        final work = gate.run(loser.processOne);
        try {
          await Future.any([
            arrived.future,
            work.then<void>(
              (_) => throw StateError('Speculative requests did not arrive'),
            ),
          ]);
          await publish([]);
          final winner = worker(endpoint);
          await seedAndPin(winner, [duplicate, quarantine]);
          expect(await winner.processOne(), isTrue);
        } finally {
          await gate.join();
        }
        expect(await work, isTrue);
        final events = await _events(session);
        expect(events, hasLength(4));
        expect(
          endpoint.expressions,
          unorderedEquals([
            'up{alert="duplicate"}',
            'up{alert="quarantine"}',
            'up{alert="retained"}',
          ]),
        );
        expect(
          events
              .where((event) => event.labels['alertname'] != 'retained')
              .every((event) => !event.labels.containsKey('sample')),
          isTrue,
        );
        expect(
          events
              .where((event) => event.labels['alertname'] == 'retained')
              .single
              .labels['sample'],
          '9',
        );
        expect(await support.count(session, 'matcher_failure'), 0);
        expect(await support.count(session, 'outbox'), 3);
      });

      test('oversized_patch_does_not_charge_the_following_patch', () async {
        final endpoint = await _Endpoint.start((_) => _sample('10'));
        await publish([]);
        final baseline = worker(endpoint);
        await seedAndPin(baseline, [_alert('before')]);
        expect(await baseline.processOne(), isTrue);
        final bytes =
            (await session.db.unsafeQuery(
                  'SELECT octet_length(payload) FROM events',
                )).single[0]!
                as int;
        await publish([
          _rule('large', [_label('large', 'x' * 256)]),
          _rule('small', [_query('up')]),
        ], target: endpoint.url);
        final owner = worker(endpoint, cap: bytes * 2 + 400);
        await seedAndPin(owner, [_alert('target')]);
        expect(await owner.processOne(), isTrue);
        final event = (await _events(
          session,
        )).where((event) => event.labels['alertname'] == 'target').single;
        expect(event.labels['large'], isNull);
        expect(event.labels['sample'], '10');
        expect(
          event.pipeline.enrichmentErrors.map(
            (error) => (error.code, error.message),
          ),
          [('batch_bound', 'large')],
        );
        expect(
          (await session.db.unsafeQuery(
            'SELECT rule_id, failure_count FROM matcher_failure',
          )).single.toList(),
          ['large', 1],
        );
        final bytesPair = (await session.db.unsafeQuery(
          '''SELECT e.payload,o.payload FROM events e
        JOIN outbox o ON o.event_id=e.event_id WHERE e.event_id=@id::uuid''',
          parameters: QueryParameters.named({'id': event.eventId}),
        )).single;
        expect(bytesPair[0], bytesPair[1]);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: false,
    configOverride: cluster.override,
    testGroupTagsOverride: ['db'],
  );
}
