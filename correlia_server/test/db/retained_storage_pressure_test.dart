import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:correlia_server/src/ingest/admission.dart';
import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/ingest/icinga2/stream/admission.dart';
import 'package:correlia_server/src/ingest/icinga2/stream/database.dart';
import 'package:correlia_server/src/ingest/icinga2/stream/decoder.dart';
import 'package:correlia_server/src/ingest/icinga2/stream/lease.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/icinga2_pipeline.dart';
import '../support/icinga2_stream_fixture.dart';
import '../support/icinga2_stream_pipeline.dart';
import '../support/postgres_lock_witness.dart';
import '../support/secret_fixture.dart';
import '../support/storage_budget.dart';
import 'ingest_config_test.dart' as fixture;

const _measured = 4096;

void main() {
  final cluster = LockWitnessCluster();
  tearDownAll(cluster.close);
  withServerpod(
    'Projected and retained storage admission',
    (builder, _) {
      late Session session;
      late SourceCredential credential;
      late String snapshot;

      setUp(() async {
        session = builder.build();
        await clearPipelineTables(session);
        await installStorageFixture(session, streamDbNow, bytes: _measured);
        await session.db.unsafeSimpleExecute('''
          TRUNCATE icinga2_stream_lease, icinga2_admitted_batch;
          UPDATE pipeline_disk_sample SET sampled_at='-infinity';
        ''');
        final config =
            await IngestConfigRepository(
              session,
              secretStore: testSecretStore,
            ).publishConfig(
              streamBootstrap(1, [
                streamSource(icinga2DbSourceId),
                {
                  'id': fixture.sourceId,
                  'kind': 'alertmanager',
                  'enabled': true,
                  'credentials': [
                    {'ref': 'test-token', 'type': 'bearer'},
                  ],
                  'output_ids': <String>[],
                },
              ]),
              {...streamMaterial(), 'test-token': fixture.token(1)},
              runMode: 'test',
              clock: () => streamDbNow,
            );
        snapshot = config.snapshotId;
        credential = config.sources
            .singleWhere((s) => s.id == fixture.sourceId)
            .credentials
            .single;
      });

      Future<void> budget(int cap) => session.db.unsafeExecute(
        'UPDATE pipeline_queue_policy SET disk_budget_bytes=@cap,disk_watermark_percent=100',
        parameters: QueryParameters.named({'cap': cap}),
      );

      Future<AdmissionOutcome> webhook(
        String key,
        String body, {
        IngestAdmission? via,
      }) =>
          (via ??
                  IngestAdmission(
                    session,
                    reservationElapsedForTest: () => Duration.zero,
                  ))
              .admit(
                sourceId: fixture.sourceId,
                kind: 'alertmanager',
                credential: credential,
                pathToken: false,
                body: Uint8List.fromList(utf8.encode(body)),
                contentType: 'application/json',
                observedAt: streamDbNow,
                idempotencyKey: key,
              );

      Future<bool> readinessPressure() async =>
          (await session.db.unsafeQuery(
                'SELECT correlia_disk_pressure()',
              )).single[0]!
              as bool;

      test(
        'logical_pressure_is_independent_of_sample_and_candidate_size',
        () async {
          await storeFixturePayload(session, '''
          INSERT INTO raw_inbox(observed_at,raw_id,source_id,body,body_sha256,content_type,status)
          VALUES (correlia_now(),gen_random_uuid(),'${fixture.sourceId}',repeat('x',8192)::bytea,
            'seed','application/json','done')
        ''');
          await budget(8192 + pipelineFanoutLimit + 1);
          expect(
            await webhook('too-large', 'xx'),
            AdmissionOutcome.storagePressure,
          );
          expect(await readinessPressure(), isFalse);
          expect(await webhook('exact', 'x'), AdmissionOutcome.accepted);
          expect(await readinessPressure(), isTrue);
          expect(await webhook('exact', 'x'), AdmissionOutcome.duplicate);
          expect(
            await webhook('exact', 'different'),
            AdmissionOutcome.conflict,
          );
          expect(await countRows(session, 'transport_keys'), 1);
          expect(await reconcileStorage(session), (
            retained: 8193,
            reserved: pipelineFanoutLimit,
          ));
          await budget(8192 + pipelineFanoutLimit + 2);
          expect(await readinessPressure(), isFalse);
        },
      );

      test('webhook_and_pull_cannot_spend_the_same_storage_headroom', () async {
        await budget(_measured + pipelineFanoutLimit + 4096);
        final connection = await openStreamDatabase(session.serverpod);
        addTearDown(connection.close);
        final lease = (await StreamLeaseStore(
          connection,
        ).acquire(icinga2DbSourceId, 'storage-racer'))!;
        final gate = ContentionGate();
        final webhookHeld = Completer<void>();
        final pulling = Completer<void>();
        final first = gate.run(
          () => webhook(
            'wins',
            'x',
            via: IngestAdmission(
              builder.build(),
              reservationElapsedForTest: () => Duration.zero,
              beforeRawInsertForTest: (_) async {
                webhookHeld.complete();
                await gate.future;
              },
            ),
          ),
        );
        await Future.any([
          webhookHeld.future,
          first.then<void>((r) => fail('$r before barrier')),
        ]);
        final second = gate.run(
          () =>
              ConsumerAdmission(
                connection,
                beforeCapacityLockForTest: (_) async => pulling.complete(),
              ).admit(
                lease: lease,
                snapshotId: snapshot,
                batch: StreamRawBatch(
                  id: 'a0000000-0000-4000-8000-000000000001',
                  connectionId: 'a0000000-0000-4000-8000-000000000002',
                  origin: IcingaStreamOrigin.stream,
                  rows: [
                    [
                      StreamAdmissionItem.text(
                        streamDbNow,
                        jsonEncode(streamDbCheck(streamDbNow)),
                      ),
                    ],
                  ],
                ),
              ),
        );
        await Future.any([
          pulling.future,
          second.then<void>((r) => fail('$r before barrier')),
        ]);
        await gate.join();
        expect(await first, AdmissionOutcome.accepted);
        expect((await second).name, 'storagePressure');
        expect(await countRows(session, 'icinga2_admitted_batch'), 0);
        expect(await countRows(session, 'transport_keys'), 1);
        expect(await reconcileStorage(session), (
          retained: 1,
          reserved: pipelineFanoutLimit,
        ));
      });

      test(
        'sample_retains_intervening_debits_and_unspent_allowances',
        () async {
          await budget(_measured + 2 * pipelineFanoutLimit + 10);
          expect(await webhook('pending', 'x'), AdmissionOutcome.accepted);
          await session.db.unsafeSimpleExecute(r'''
            UPDATE storage_fixture SET instant=instant+interval '2 seconds';
            CREATE OR REPLACE FUNCTION correlia_measure_database() RETURNS bigint
            LANGUAGE plpgsql VOLATILE AS $$
            BEGIN
              PERFORM pg_advisory_xact_lock(1129271999);
              RETURN (SELECT bytes FROM storage_fixture);
            END;
            $$;
          ''');
          final witness = await PostgresLockWitness.start(session);
          addTearDown(witness.close);
          final gate = ContentionGate();
          final held = Completer<LockActor>();
          final started = Completer<LockActor>();
          final blocker = builder.build();
          final sampler = builder.build();
          final blocking = gate.run(
            () => blocker.db.transaction((tx) async {
              final actor = await pooledLockActor(blocker, tx);
              await blocker.db.unsafeQuery(
                'SELECT pg_advisory_xact_lock(1129271999)',
                transaction: tx,
              );
              held.complete(actor);
              await gate.future;
            }),
          );
          final holder = await Future.any([
            held.future,
            blocking.then<LockActor>((_) => fail('No measurement barrier')),
          ]);
          const measure = 'SELECT correlia_storage_measure()';
          final sampling = gate.run(
            () => sampler.db.transaction((tx) async {
              started.complete(
                await pooledLockActor(
                  sampler,
                  tx,
                  waiter: SqlTimeouts.poolDefault,
                ),
              );
              final ticket =
                  (await sampler.db.unsafeQuery(
                        measure,
                        transaction: tx,
                      )).single[0]!
                      as String;
              await sampler.db.unsafeQuery(
                "SELECT correlia_storage_settle('reclaim',@ticket::jsonb)",
                parameters: QueryParameters.named({'ticket': ticket}),
                transaction: tx,
              );
              return ticket;
            }),
          );
          await witness.blockedBy(
            await Future.any([
              started.future,
              sampling.then<LockActor>((_) => fail('No sampling wait')),
            ]),
            holder,
            sampling,
            statement: measure,
            advisory: true,
          );
          await storeFixturePayload(session, '''
          INSERT INTO raw_inbox(observed_at,raw_id,source_id,body,body_sha256,content_type,status)
          VALUES (correlia_now(),gen_random_uuid(),'${fixture.sourceId}',repeat('x',10)::bytea,
            'intervening','application/json','done')
        ''');
          await gate.join();
          final ticket = await sampling;
          expect(
            await webhook('would-fit-without-the-debit', 'x'),
            AdmissionOutcome.storagePressure,
          );
          expect(await readinessPressure(), isFalse);
          expect(await reconcileStorage(session), (
            retained: 11,
            reserved: pipelineFanoutLimit,
          ));
          await session.db.unsafeSimpleExecute('''
          UPDATE storage_fixture SET instant=instant+interval '2 seconds',bytes=bytes+100;
        ''');
          expect(await readinessPressure(), isFalse);
          await session.db.unsafeQuery(
            "SELECT correlia_storage_settle('reclaim',@ticket::jsonb)",
            parameters: QueryParameters.named({'ticket': ticket}),
          );
          expect(
            (await session.db.unsafeQuery(
              'SELECT database_bytes FROM pipeline_disk_sample',
            )).single[0],
            _measured + 100,
          );
          expect(
            await webhook('still-no-fit', 'x'),
            AdmissionOutcome.storagePressure,
          );
          expect(await countRows(session, 'transport_keys'), 1);
        },
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    configOverride: cluster.override,
    ephemeralDatabase: false,
    testGroupTagsOverride: ['db'],
  );
}
