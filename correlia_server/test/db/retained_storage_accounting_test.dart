import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/ingest/bootstrap.dart';

import 'package:correlia_server/src/output/output_relay.dart';
import 'package:correlia_server/src/output/overflow_notices.dart';
import 'package:correlia_server/src/pipeline/maintenance.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:correlia_server/src/pipeline/queue_operations.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/generic_pipeline_fixture.dart';
import '../support/icinga2_pipeline.dart';
import '../support/secret_fixture.dart';
import '../support/storage_budget.dart';

final _epoch = DateTime.utc(2026, 11, 23, 12);

void main() {
  withServerpod(
    'Retained payload accounting',
    (builder, _) {
      late Session session;
      late DateTime clock;

      Future<IngestBootstrap> publish({int lanes = 1}) => publishGenericConfig(
        session,
        now: clock,
        outputs: [
          for (var i = 1; i <= lanes; i++)
            {
              'id': 'bbbbbbbb-bbbb-4bbb-8bbb-00000000000$i',
              'kind': 'webhook',
              'url': 'http://127.0.0.1:9191/events',
              'signing_key_ref': 'signing',
            },
        ],
        outputSecrets: {'signing': genericTestToken(2)},
      );
      Future<void> budget(int? bytes) => session.db.unsafeExecute(
        'UPDATE pipeline_queue_policy SET disk_budget_bytes=@bytes,disk_watermark_percent=100',
        parameters: QueryParameters.named({'bytes': bytes}),
      );
      Future<void> advance(Duration by) async {
        clock = clock.add(by);
        await session.db.unsafeExecute(
          'UPDATE storage_fixture SET instant=@instant',
          parameters: QueryParameters.named({'instant': clock}),
        );
      }

      PipelineRepository worker({Future<void> Function()? afterClaim}) =>
          PipelineRepository(
            session,
            clock: () => clock,
            elapsedForTest: () => Duration.zero,
            afterClaim: afterClaim,
          );
      Future<void> process() async {
        final repo = worker();
        expect(await repo.pinOne(), isTrue);
        expect(await repo.processOne(), isTrue);
      }

      Future<void> acknowledge() async {
        final output =
            (await session.db.unsafeQuery(
                  'SELECT DISTINCT output_id::text FROM outbox',
                )).single[0]!
                as String;
        final relay = OutputRelayRepository(
          session,
          testSecretResolver(session).resolve,
        );
        final batch = (await relay.claim(output))!;
        expect(
          await relay.completeBatch(batch, [const DeliveryAcknowledged()]),
          isTrue,
        );
      }

      setUp(() async {
        session = builder.build();
        await clearPipelineTables(session);
        clock = _epoch;
        await installStorageFixture(session, clock);
      });

      test('reserved_work_settles_under_a_lower_budget', () async {
        final config = await publish();
        final id = await admitGeneric(
          session,
          config,
          jsonEncode(genericAlert(clock)),
          clock,
        );
        final before = await reconcileStorage(session);
        expect(before.reserved, pipelineFanoutLimit);
        await budget(1);
        await process();
        final after = await reconcileStorage(session);
        expect(after.reserved, 0);
        expect(after.retained, greaterThan(before.retained));
        expect((await outcomeOf(session, id))['committed'], 1);
      });

      test(
        'delete_drop_and_rollback_preserve_the_exact_retained_charge',
        () async {
          final config = await publish();
          final child =
              (await session.db.unsafeQuery('''
            SELECT correlia_reserve_partition('events',correlia_now()::date,correlia_now())
          ''')).single[0]!
                  as int;
          expect(
            (await session.db.unsafeQuery('''
            SELECT correlia_attach_partition('events',correlia_now()::date,@child)
          ''', parameters: QueryParameters.named({'child': child}))).single[0],
            isTrue,
          );
          await admitGeneric(
            session,
            config,
            jsonEncode(genericAlert(clock)),
            clock,
          );
          await process();
          await acknowledge();
          final before = await reconcileStorage(session);
          final maintenance = MaintenanceRepository(
            session,
            beforeCommitForTest: (_) async => throw StateError('rollback'),
          );
          await advance(const Duration(days: 100));
          await maintenance.sweep('outbox');
          expect(await reconcileStorage(session), before);
          final reclaim = MaintenanceRepository(session);
          await reclaim.sweep('outbox');
          expect(
            (await reconcileStorage(session)).retained,
            lessThan(before.retained),
          );
          final part = (await session.db.unsafeQuery('''
            SELECT * FROM correlia_reserve_drop('events',correlia_now())
          ''')).single;
          expect(part[0], 'events_20261123');
          await expectLater(
            session.db.unsafeExecute('TRUNCATE events_20261123'),
            throwsA(
              isA<DatabaseQueryException>().having(
                (e) => e.code,
                'code',
                '0A000',
              ),
            ),
          );
          await expectLater(
            session.db.unsafeExecute('DELETE FROM events_20261123'),
            throwsA(
              isA<DatabaseQueryException>().having(
                (e) => e.code,
                'code',
                'CR002',
              ),
            ),
          );
          final beforeDrop = await reconcileStorage(session);
          final dropArgs = QueryParameters.named({
            'child': part[0],
            'attempt': part[1],
          });
          const drop =
              "SELECT correlia_drop_old_partition('events',@child,@attempt,correlia_now())";
          await expectLater(
            session.db.transaction((tx) async {
              expect(
                (await session.db.unsafeQuery(
                  drop,
                  parameters: dropArgs,
                  transaction: tx,
                )).single[0],
                isTrue,
              );
              throw StateError('rollback after drop');
            }),
            throwsStateError,
          );
          expect(await reconcileStorage(session), beforeDrop);
          expect(
            (await session.db.unsafeQuery(
              drop,
              parameters: dropArgs,
            )).single[0],
            isTrue,
          );
          expect(
            (await reconcileStorage(session)).retained,
            lessThan(beforeDrop.retained),
          );
          await reclaim.sweep('raw');
          expect(await reconcileStorage(session), (retained: 0, reserved: 0));
        },
      );

      test('delivery_ack_releases_lane_capacity_not_retained_charge', () async {
        final config = await publish();
        await admitGeneric(
          session,
          config,
          jsonEncode(genericAlert(clock)),
          clock,
        );
        await process();
        final before = await reconcileStorage(session);
        final status = QueueOperations(session, clock: () => clock);
        expect((await status.status()).outputs.single.usedRows, 1);
        await acknowledge();
        expect((await status.status()).outputs.single.usedRows, 0);
        expect(await reconcileStorage(session), before);
      });

      test(
        'commit_guard_rollback_restart_and_retries_leave_one_charge',
        () async {
          final config = await publish();
          await expectLater(
            session.db.unsafeExecute('''
          INSERT INTO raw_inbox(observed_at,raw_id,source_id,body,body_sha256,content_type)
          SELECT correlia_now(),gen_random_uuid(),"sourceId",'x'::bytea,'guard','application/json'
          FROM ingest_source LIMIT 1
        '''),
            throwsA(
              isA<DatabaseQueryException>().having(
                (e) => e.code,
                'code',
                'CR002',
              ),
            ),
          );
          final id = await admitGeneric(
            session,
            config,
            jsonEncode(genericAlert(clock)),
            clock,
          );
          final original = await reconcileStorage(session);
          await expectLater(
            session.db.transaction((tx) async {
              await session.db.unsafeExecute(
                '''
              INSERT INTO events (observed_at,event_id,disposition,raw_observed_at,raw_id,
                source_id,config_snapshot_id,source_time,payload)
              SELECT observed_at,gen_random_uuid(),'ready',observed_at,raw_id,source_id,
                @pin,observed_at,'{}'::bytea FROM raw_inbox
            ''',
                parameters: QueryParameters.named({'pin': config.snapshotId}),
                transaction: tx,
              );
              await session.db.unsafeQuery(
                "SELECT correlia_storage_settle('process')",
                transaction: tx,
              );
            }),
            throwsA(
              isA<DatabaseQueryException>().having(
                (e) => e.code,
                'code',
                'CR003',
              ),
            ),
          );
          expect(await reconcileStorage(session), original);
          final interrupted = worker(
            afterClaim: () async =>
                throw const SocketException('fixture rollback'),
          );
          expect(await interrupted.pinOne(), isTrue);
          expect(await interrupted.processOne(), isTrue);
          expect(await reconcileStorage(session), original);
          expect(await countRows(session, 'events'), 0);
          await advance(const Duration(seconds: 2));
          expect(await worker().processOne(), isTrue);
          expect((await outcomeOf(session, id))['committed'], 1);
          expect((await reconcileStorage(session)).reserved, 0);
          expect(await countRows(session, 'events'), 1);
          expect(await countRows(session, 'outbox'), 1);
        },
      );

      test('overflow_episode_stays_visible_when_notice_cannot_fit', () async {
        final config = await publish(lanes: 2);
        await admitGeneric(
          session,
          config,
          jsonEncode(genericAlert(clock)),
          clock,
        );
        await process();
        await session.db.unsafeExecute('''
          SELECT correlia_mark_overflow(output_id,'saturated',0,correlia_now())
          FROM pipeline_output_capacity LIMIT 1
        ''');
        final original = await reconcileStorage(session);
        await budget(original.retained);
        await OverflowNotices(session).routeOne();
        expect(await reconcileStorage(session), original);
        expect(await countRows(session, 'pipeline_overflow_notice'), 1);
        expect(
          (await QueueOperations(
            session,
          ).status()).outputs.any((lane) => lane.overflowActivityId != null),
          isTrue,
        );
      });

      test(
        'seed_or_lower_limit_pauses_ingress_without_shedding_work',
        () async {
          final config = await publish();
          final body = jsonEncode(genericAlert(clock));
          final keep = await admitGeneric(session, config, body, clock);
          await budget(1);
          expect(
            (await session.db.unsafeQuery(
              'SELECT correlia_disk_pressure()',
            )).single[0],
            isTrue,
          );
          await MaintenanceRepository(session).sweep('raw');
          expect(await countRows(session, 'raw_inbox'), 1);
          await process();
          expect((await outcomeOf(session, keep))['committed'], 1);
          expect((await reconcileStorage(session)).reserved, 0);
        },
      );

      test('failure_releases_only_allowance_in_operator_status', () async {
        final config = await publish();
        await admitGeneric(
          session,
          config,
          jsonEncode(genericAlert(clock)),
          clock,
        );
        await process();
        await advance(const Duration(seconds: 1));
        await admitGeneric(session, config, 'not json', clock);
        final status = QueueOperations(session, clock: () => clock);
        final original = await reconcileStorage(session);
        expect(
          (await status.status()).toJson()['reservedBytes'],
          pipelineFanoutLimit,
        );
        await acknowledge();
        await process();
        final after = await reconcileStorage(session);
        expect(after, (retained: original.retained, reserved: 0));
        final reported = (await status.status()).toJson();
        expect(reported['retainedBytes'], original.retained);
        expect(reported['reservedBytes'], 0);
        expect(await countRows(session, 'pipeline_dead_letter'), 1);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
