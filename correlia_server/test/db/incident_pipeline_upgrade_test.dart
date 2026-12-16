import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:correlia_server/src/schema/schema_steps.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/secret_fixture.dart';
import '../support/storage_budget.dart';
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;
import 'ingest_config_test.dart' as config;
import 'pipeline_test.dart' as pipeline;

void main() {
  withServerpod(
    'incident cutover',
    (builder, _) {
      test('Old worker survives cutover', () async {
        final session = builder.build();
        addTearDown(session.close);
        await applySchemaSteps(session, [
          for (final step in schemaSteps)
            if (step.version < 24) step,
        ]);
        final now = pipeline.now;
        await installStorageFixture(session, now);
        final snapshot = config.input(1);
        await IngestConfigRepository(
          session,
          secretStore: testSecretStore,
        ).publish(snapshot);
        await pipeline.seed(session, [payload.alert()], observed: now);
        await session.db.unsafeExecute(
          'UPDATE raw_inbox SET config_snapshot_id=@pin',
          parameters: QueryParameters.named({'pin': snapshot.snapshotId}),
        );
        Future<List<Object?>> pending() async => (await session.db.unsafeQuery(
          '''SELECT tableoid::bigint,ctid::text,
              config_snapshot_id,status,attempt_count,body_sha256 FROM raw_inbox''',
        )).single.toList();
        final before = await pending();
        await session.db.transaction((tx) async {
          final checkpoint = await tx.createSavepoint();
          await session.db.unsafeSimpleExecute(
            schemaSteps.singleWhere((step) => step.version == 24).sql,
            transaction: tx,
          );
          await checkpoint.rollback();
        });
        expect(await pending(), before);
        await applySchemaSteps(session, schemaSteps);
        await applySchemaSteps(session, schemaSteps);
        expect(await pending(), before);
        for (final write in [
          "UPDATE raw_inbox SET status='done'",
          "UPDATE raw_inbox SET status='failed'",
          'UPDATE raw_inbox SET attempt_count=1',
          'DELETE FROM raw_inbox',
        ]) {
          await expectLater(
            session.db.transaction((tx) async {
              await session.db.unsafeSimpleExecute('''
                SET LOCAL correlia.processor_version='1';
                INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
                VALUES (correlia_now(),'alert',1,1,'opened','pipeline');
                $write;
                SELECT correlia_storage_settle('reclaim');
              ''', transaction: tx);
            }),
            throwsA(
              isA<DatabaseQueryException>().having(
                (e) => e.message,
                'message',
                'outdated pipeline processor',
              ),
            ),
          );
          expect(await pending(), before);
          expect(await pipeline.count(session, 'activity'), 0);
        }
        final worker = PipelineRepository(session, clock: () => now);
        expect(await worker.processOne(), isTrue);
        expect(await worker.processOne(), isFalse);
        expect(await pipeline.count(session, 'events'), 1);
        expect(await pipeline.count(session, 'alerts'), 1);
        expect(await pipeline.count(session, 'outbox'), 1);
        expect(
          (await session.db.unsafeQuery(
            'SELECT message_id FROM outbox',
          )).single[0],
          isNull,
        );
        await reconcileStorage(session);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
