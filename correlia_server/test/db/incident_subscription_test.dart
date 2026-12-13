@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';

import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/postgres_lock_witness.dart';
import '../support/secret_fixture.dart';
import '../unit/correlation/fixture.dart';
import 'ingest_config_test.dart' as fixture;
import 'pipeline_routing_test.dart' show secondOutput;
import 'pipeline_test.dart' as raw;

const _hook = fixture.outputId;
const _nats = secondOutput;
const _web = {
  'id': _hook,
  'kind': 'webhook',
  'url': 'https://example.test/incident',
  'signing_key_ref': 'key',
};
Fields _plugin({String name = 'output-nats', Fields? config}) => {
  'id': _nats,
  'kind': 'plugin',
  'plugin': name,
  'sha256': 'a' * 64,
  'config': config ?? {'server': 'nats://127.0.0.1:4222', 'stream': 'CORRELIA'},
  'secret_refs': {'token': 'nats-token'},
};
Fields _config(
  int revision, {
  String? previous,
  Object? ids,
  List<Fields>? outputs,
  bool routed = false,
  int? slots,
}) => {
  'format_version': 2,
  'revision': revision,
  'expected_active_snapshot': previous,
  'sources': [
    {
      'id': fixture.sourceId,
      'kind': 'alertmanager',
      'enabled': true,
      'credentials': [
        {'ref': 'token', 'type': 'bearer'},
      ],
      'output_ids': [if (routed) _hook],
    },
  ],
  'outputs': outputs ?? [_web, _plugin()],
  'correlation': correlationSection([incidentRule('r', count: 1)]),
  'incident_output_ids': ?ids,
  if (slots != null)
    'pipeline_operations': {
      'output_budgets': {
        _hook: {'max_rows': slots, 'overflow_policy': 'block_ingest'},
      },
    },
};
Matcher _reject(String code) =>
    throwsA(isA<BootstrapError>().having((e) => e.code, 'code', code));
void main() {
  final cluster = LockWitnessCluster();
  tearDownAll(cluster.close);
  withServerpod(
    'incident destinations',
    (builder, _) {
      late IncidentPipeline p;
      late IngestConfigRepository repo;
      setUp(() async {
        p = IncidentPipeline(builder.build());
        await IncidentHarness.reset(p.session);
        repo = IngestConfigRepository(p.session, secretStore: testSecretStore);
      });
      Future<IngestBootstrap> publish(Fields input, {int key = 2}) =>
          repo.publishConfig(
            input,
            {
              'token': fixture.token(1),
              'key': fixture.token(key),
              'nats-token': fixture.token(3),
            },
            runMode: 'test',
            clock: p.clock,
          );
      Future<void> lane(int pending, int live, {bool active = true}) async {
        final row = (await p.rows(
          "SELECT active,pinned_rows,incident_pinned_rows,live_rows FROM pipeline_output_capacity WHERE output_id='$_hook'",
        )).single;
        expect(row, {
          'active': active,
          'pinned_rows': pending,
          'incident_pinned_rows': pending,
          'live_rows': live,
        });
        if (pending + live > 0) {
          expect(
            await p.rows(
              "SELECT pinned_count,live_count FROM pipeline_output_commitment WHERE reference='key'",
            ),
            [
              {'pinned_count': pending, 'live_count': live},
            ],
          );
        }
      }

      test('Empty or absent subscription', () async {
        final original = await publish(_config(1, routed: true));
        final restart = await publish(_config(1, ids: [], routed: true));
        expect(restart.snapshotId, original.snapshotId);
        expect(
          jsonDecode(restart.withoutImport().publicJson),
          jsonDecode(original.publicJson),
        );
        expect(
          await repo.snapshot(original.snapshotId),
          isNot(contains('incident_output_ids')),
        );
        await p.commit([problem('a', 0)]);
        await p.ledger(['opened', 'threshold_crossed']);
        expect(await p.scalar('SELECT output_id::text FROM outbox'), _hook);
      });
      test('Explicit opt-in', () async {
        final first = await publish(_config(1, ids: [_nats, _hook]));
        final same = await publish(_config(1, ids: [_hook, _nats]));
        expect(same.snapshotId, first.snapshotId);
        expect((await repo.snapshot(first.snapshotId))['incident_output_ids'], [
          _hook,
          _nats,
        ]);
        await p.seed([problem('a', 0)]);
        await lane(1, 0);
        final second = await publish(_config(2, previous: first.snapshotId));
        PluginIngestOutput plugin(IngestBootstrap b) =>
            b.outputs.whereType<PluginIngestOutput>().single;
        expect(plugin(first).config['incident_subjects'], true);
        expect(plugin(second).config, isNot(contains('incident_subjects')));
        expect(
          plugin(first).definitionDigest,
          isNot(plugin(second).definitionDigest),
        );
        expect(await p.worker().processOne(), isTrue);
        await p.commit([problem('b', 1)], at: 1);
        expect(
          await p.rows(
            'SELECT output_id::text,config_snapshot_id,count(*) AS n FROM outbox GROUP BY 1,2 ORDER BY 1',
          ),
          [
            for (final id in [_hook, _nats])
              {'output_id': id, 'config_snapshot_id': first.snapshotId, 'n': 2},
          ],
        );
        expect(
          await p.scalar(
            "SELECT count(*) FROM outbox WHERE message_id IS NULL",
          ),
          0,
        );
        await p.ledger([
          'opened',
          'threshold_crossed',
          'member_joined',
        ], copies: 4);
      });
      test('Invalid or stale publication', () async {
        final first = await publish(_config(1));
        final secret = await p.scalar(
          "SELECT commitment FROM secret_record WHERE reference='key'",
        );
        await p.seed([problem('a', 0)]);
        for (final (input, error) in [
          (_config(2, ids: [_hook, _hook]), 'duplicate'),
          (_config(2, ids: ['bad']), 'uuid'),
          (_config(2, ids: [fixture.sourceId]), 'missing_output'),
          (
            _config(
              2,
              ids: [_nats],
              outputs: [_plugin(name: 'custom')],
            ),
            'unsupported_output',
          ),
          (
            _config(2, ids: [_hook])..remove('expected_active_snapshot'),
            'required',
          ),
          (_config(2, ids: [_hook], previous: 'b' * 64), 'snapshot_mismatch'),
          for (final name in ['incident_subjects', 'INCIDENT_SUBJECTS'])
            (
              _config(
                2,
                outputs: [
                  _plugin(config: {name: false}),
                ],
              ),
              'reserved',
            ),
          (
            _config(
              2,
              ids: [_nats],
              outputs: [
                _plugin(config: {'value': 'x' * 16370}),
              ],
            ),
            'bound',
          ),
        ]) {
          await expectLater(publish(input), _reject(error), reason: error);
          expect(
            (await repo.activeSnapshot())!['snapshotId'],
            first.snapshotId,
          );
          expect(
            await p.scalar('SELECT config_snapshot_id FROM raw_inbox'),
            first.snapshotId,
          );
          expect(
            await p.scalar(
              "SELECT commitment FROM secret_record WHERE reference='key'",
            ),
            secret,
          );
        }
        final next = await publish(
          _config(2, previous: first.snapshotId, ids: [_hook]),
        );
        await expectLater(
          publish(_config(3)..remove('expected_active_snapshot')),
          _reject('required'),
        );
        expect((await repo.activeSnapshot())!['snapshotId'], next.snapshotId);
      });
      test('Blocking room and publication race', () async {
        await expectLater(
          publish(_config(1, ids: [_hook], slots: 16383)),
          _reject('blocking_output_bound'),
        );
        final first = await publish(
          _config(1, ids: [_hook], slots: 16384, routed: true),
        );
        await raw.seed(p.session, [problem('a', 0)], observed: p.now);
        final witness = await PostgresLockWitness.start(p.session);
        addTearDown(witness.close);
        final entered = Completer<LockActor>(), release = Completer<void>();
        final blocked = Completer<LockActor>();
        final pinSession = builder.build();
        repo = IngestConfigRepository(
          p.session,
          secretStore: testSecretStore,
          beforeActiveLockForTest: (tx) async {
            if (!blocked.isCompleted) {
              blocked.complete(
                await pooledLockActor(
                  p.session,
                  tx,
                  waiter: SqlTimeouts.publication,
                ),
              );
            }
          },
        );
        final owner = PipelineRepository(
          pinSession,
          clock: p.clock,
          elapsedForTest: () => Duration.zero,
          beforePinCommitForTest: (tx) async {
            entered.complete(await pooledLockActor(pinSession, tx));
            await release.future;
          },
        );
        final work = owner.pinOne();
        late Future<void> lowering;
        try {
          final actor = await Future.any([
            entered.future,
            work.then<LockActor>((_) => throw StateError('pin did not enter')),
          ]);
          lowering = expectLater(
            publish(_config(2, previous: first.snapshotId, slots: 1000)),
            _reject('blocking_output_bound'),
          );
          final waiter = await Future.any([
            blocked.future,
            lowering.then<LockActor>(
              (_) => throw StateError('publication finished before pin'),
            ),
          ]);
          await witness.blockedBy(
            waiter,
            actor,
            lowering,
            statement: 'FOR UPDATE OF a',
          );
        } finally {
          release.complete();
          expect(await work, isTrue);
        }
        await lowering;
        await lane(1, 0);
        final removed = await publish(
          _config(2, previous: first.snapshotId, outputs: []),
        );
        await lane(1, 0, active: false);
        expect(
          await p.scalar(
            "SELECT max_rows FROM pipeline_output_capacity WHERE output_id='$_hook'",
          ),
          16384,
        );
        await expectLater(
          publish(_config(3, previous: removed.snapshotId, slots: 16383)),
          _reject('blocking_output_bound'),
        );
        expect(await owner.processOne(), isTrue);
        await publish(_config(3, previous: removed.snapshotId, slots: 1000));
        expect(
          await p.scalar(
            "SELECT max_rows FROM pipeline_output_capacity WHERE output_id='$_hook'",
          ),
          1000,
        );
      });
      test('Pending pin becomes a live intent', () async {
        final first = await publish(_config(1, ids: [_hook]));
        await p.seed([problem('a', 0)]);
        await lane(1, 0);
        final next = await publish(
          _config(2, previous: first.snapshotId, outputs: []),
        );
        await lane(1, 0, active: false);
        Future<void> rebound() => expectLater(
          publish(_config(3, previous: next.snapshotId), key: 5),
          _reject('reference_rebound'),
        );
        await rebound();
        final entered = Completer<void>(), release = Completer<void>();
        final worker = PipelineRepository(
          builder.build(),
          clock: p.clock,
          elapsedForTest: () => Duration.zero,
          beforeIntentWriteForTest: (_) async {
            entered.complete();
            await release.future;
          },
        );
        final writing = worker.processOne();
        late Future<void> publication;
        try {
          await Future.any([
            entered.future,
            writing.then<void>((_) => throw StateError('intent not reached')),
          ]);
          await lane(1, 0, active: false);
          publication = rebound();
        } finally {
          release.complete();
          expect(await writing, isTrue);
        }
        await publication;
        await lane(0, 2, active: false);
        await rebound();
        await p.ledger(['opened', 'threshold_crossed'], copies: 2);
        expect(
          await p.scalar(
            'SELECT count(*) FROM outbox WHERE config_snapshot_id=\'${first.snapshotId}\'',
          ),
          2,
        );
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: false,
    configOverride: cluster.override,
    testGroupTagsOverride: ['db'],
  );
}
