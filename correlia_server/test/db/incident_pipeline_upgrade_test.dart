import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:correlia_server/src/schema/schema_steps.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/old_alert.dart';
import '../support/secret_fixture.dart';
import '../support/storage_budget.dart';
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;
import 'ingest_config_test.dart' as config;
import 'pipeline_test.dart' as pipeline;

/// The one pending row, with its place on disk.
Future<List<Object?>> _pending(Session session) async =>
    (await session.db.unsafeQuery(
      '''SELECT tableoid::bigint,ctid::text,
      config_snapshot_id,status,attempt_count,body_sha256 FROM raw_inbox''',
    )).single.toList();

/// Checks that processor [version] can neither end, delay nor delete the
/// pending row, and keeps nothing it wrote before trying.
Future<void> _expectOutdated(Session session, String? version) async {
  final before = await _pending(session);
  for (final write in [
    "UPDATE raw_inbox SET status='done'",
    "UPDATE raw_inbox SET status='failed'",
    'UPDATE raw_inbox SET attempt_count=1',
    'DELETE FROM raw_inbox',
  ]) {
    await expectLater(
      session.db.transaction((tx) async {
        await session.db.unsafeSimpleExecute('''
          ${version == null ? '' : "SET LOCAL correlia.processor_version='$version';"}
          INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
          VALUES (correlia_now(),'alert',1,1,'opened','pipeline');
          $write;
          SELECT correlia_storage_settle('reclaim');
        ''', transaction: tx);
      }),
      throwsA(
        isA<DatabaseQueryException>()
            .having((e) => e.code, 'SQLSTATE', '55000')
            .having(
              (e) => e.message,
              'message',
              'outdated pipeline processor',
            ),
      ),
      reason: '$version: $write',
    );
    expect(await _pending(session), before);
    expect(await pipeline.count(session, 'activity'), 0);
  }
}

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
        final before = await _pending(session);
        await session.db.transaction((tx) async {
          final checkpoint = await tx.createSavepoint();
          await session.db.unsafeSimpleExecute(
            schemaSteps.singleWhere((step) => step.version == 24).sql,
            transaction: tx,
          );
          await checkpoint.rollback();
        });
        expect(await _pending(session), before);
        await applySchemaSteps(session, schemaSteps);
        await applySchemaSteps(session, schemaSteps);
        expect(await _pending(session), before);
        await _expectOutdated(session, '1');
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
  withServerpod(
    'team assignment cutover',
    (builder, _) {
      test('AS18 Offline cutover', () async {
        const version = 29;
        final session = builder.build();
        final other = builder.build();
        addTearDown(session.close);
        addTearDown(other.close);
        await applySchemaSteps(session, [
          for (final step in schemaSteps)
            if (step.version < version) step,
        ]);
        final now = pipeline.now;
        await installStorageFixture(session, now);
        final snapshot = config.input(1);
        final repository = IngestConfigRepository(
          session,
          secretStore: testSecretStore,
        );
        await repository.publish(snapshot);
        await session.db.unsafeSimpleExecute(oldAlert('kept'));
        await pipeline.seed(session, [payload.alert()], observed: now);
        await session.db.processFixtureRow(
          'UPDATE raw_inbox SET config_snapshot_id=@pin',
          parameters: QueryParameters.named({'pin': snapshot.snapshotId}),
        );
        // A later activation must not move the pin.
        await repository.publish(config.input(2));
        Future<List<List<Object?>>> alerts() async => [
          for (final row in await session.db.unsafeQuery(
            "SELECT to_jsonb(a)::text FROM alerts a WHERE fingerprint='kept'",
          ))
            row.toList(),
        ];
        Future<List<List<Object?>>> functions() async => [
          for (final row in await session.db.unsafeQuery('''
            SELECT pg_get_functiondef(oid) FROM pg_proc WHERE proname IN
              ('correlia_require_publisher_version','correlia_require_processor',
               'correlia_lock_alerts') ORDER BY proname
          '''))
            row.toList(),
        ];
        final before = await _pending(session);
        final (oldAlerts, oldFunctions) = (await alerts(), await functions());
        expect(before[2], snapshot.snapshotId);
        expect(oldFunctions, hasLength(3));

        final step = schemaSteps.singleWhere((s) => s.version == version);
        await expectLater(
          applySchemaSteps(session, [
            SchemaStep(version, '${step.sql}\nSELECT 1/0;'),
          ]),
          throwsA(
            isA<SchemaStepException>().having(
              (e) => e.version,
              'step',
              version,
            ),
          ),
        );
        expect(await functions(), oldFunctions);
        expect(await _pending(session), before);

        // Two processes start together, and later one of them again.
        await Future.wait([
          applySchemaSteps(session, schemaSteps),
          applySchemaSteps(other, schemaSteps),
        ]);
        await applySchemaSteps(session, schemaSteps);
        expect(await alerts(), oldAlerts);
        expect(await _pending(session), before);
        for (final version in [null, '2']) {
          await _expectOutdated(session, version);
        }
        expect(await pipeline.count(session, 'team'), 0);
        final worker = PipelineRepository(session, clock: () => now);
        expect(await worker.processOne(), isTrue);
        expect(await worker.processOne(), isFalse);
        expect(
          (await session.db.unsafeQuery(
            'SELECT status,config_snapshot_id FROM raw_inbox',
          )).single.toList(),
          ['done', snapshot.snapshotId],
        );
        expect(await pipeline.count(session, 'events'), 1);
        expect(await pipeline.count(session, 'alerts'), 2);
        expect(await pipeline.count(session, 'outbox'), 1);
        expect(await alerts(), oldAlerts);
        await reconcileStorage(session);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
