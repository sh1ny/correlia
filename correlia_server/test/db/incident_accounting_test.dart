import 'package:correlia_server/src/schema/schema_steps.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/storage_budget.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import 'ingest_config_test.dart' show outputId;

const _cause = '44444444-4444-4444-8444-444444444444';

String _insert(String relation, String dates, {String state = 'queued'}) =>
    '''
  INSERT INTO $relation(created_at,delivery_id,event_observed_at,event_id,event_disposition,
    output_id,config_snapshot_id,target_url,signing_key_ref,signing_key_commitment,payload,status)
  SELECT day::timestamptz,gen_random_uuid(),'2020-01-02 UTC','$_cause','ready',
    '$outputId','fixture','https://example.test/events','key','digest',convert_to('ab','UTF8'),'$state'
  FROM (VALUES $dates) AS d(day)
''';

void main() {
  withServerpod(
    'incident retention',
    (builder, _) {
      for (final expires in [true, false]) {
        test('Retention during delivery: expires $expires', () async {
          final p = IncidentPipeline(builder.build());
          await IncidentHarness.reset(p.session);
          final db = p.session.db;
          await installStorageFixture(p.session, p.clock());
          await p.publish([incidentRule('r')], subscribers: [outputId]);
          await p.commit([problem('a', 0)]);
          await p.ledger(['opened'], copies: 1);
          final charged = (await reconcileStorage(p.session)).retained;
          final payload =
              await p.scalar('SELECT octet_length(payload) FROM outbox') as int;
          Future<void> advance() async {
            p.now = p.now.add(const Duration(days: 400));
            await db.unsafeExecute(
              "UPDATE storage_fixture SET instant='${p.now.toIso8601String()}'",
            );
          }

          Future<Object?> maintain(String lane) =>
              p.scalar("SELECT correlia_maintain('$lane',correlia_now(),10)");
          if (expires) {
            await db.unsafeExecute(
              "UPDATE outbox SET status='dead',dead_reason='network'",
            );
          }
          await advance();
          expect(await maintain('events'), 0);
          expect(await p.scalar('SELECT count(*) FROM events'), 1);
          expect(
            await p.scalar(
              "SELECT used_bytes FROM pipeline_output_capacity WHERE output_id='$outputId'",
            ),
            payload,
          );
          if (expires) {
            expect(await maintain('expiry'), 1);
          } else {
            await db.unsafeExecute("UPDATE outbox SET status='delivered'");
          }
          expect((await reconcileStorage(p.session)).retained, charged);
          expect(
            await p.scalar(
              "SELECT used_bytes FROM pipeline_output_capacity WHERE output_id='$outputId'",
            ),
            0,
          );
          expect(await maintain('events'), 1);
          expect(await maintain('outbox'), 0);
          await advance();
          final before = (await reconcileStorage(p.session)).retained;
          expect(await maintain('outbox'), 1);
          expect(await maintain('outbox'), 0);
          expect(
            (await reconcileStorage(p.session)).retained,
            before - payload,
          );
        });
      }
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: true,
    testGroupTagsOverride: ['db'],
  );
  withServerpod(
    'grouped outbox inserts',
    (builder, _) {
      test('Multi-child insert rolls back', () async {
        final session = builder.build();
        addTearDown(session.close);
        final db = session.db;
        await applySchemaSteps(session, [
          for (final step in schemaSteps)
            if (step.version < 18) step,
        ]);
        await db.unsafeExecute(
          _insert('outbox', "('2020-01-02 UTC')", state: 'delivered'),
        );
        await applySchemaSteps(session, schemaSteps);
        final now = DateTime.utc(2040, 4, 5);
        await installStorageFixture(session, now);
        await db.unsafeSimpleExecute('''
          SELECT correlia_attach_partition('outbox','2040-04-05',
            correlia_reserve_partition('outbox','2040-04-05',correlia_now()));
          CREATE TABLE lane_writes(id uuid);
          CREATE FUNCTION observe_lane() RETURNS trigger LANGUAGE plpgsql AS \$\$
            BEGIN INSERT INTO lane_writes VALUES (NEW.output_id); RETURN NULL; END;
          \$\$;
          CREATE TRIGGER observe_lane AFTER INSERT OR UPDATE ON pipeline_output_capacity
            FOR EACH ROW EXECUTE FUNCTION observe_lane();
        ''');
        final insert = _insert(
          'outbox',
          "('2020-01-02 UTC'),('2040-04-05 UTC'),('2040-04-06 UTC'),('2040-04-06 UTC')",
        );
        Future<List<Object?>> totals() async => (await db.unsafeQuery('''
          SELECT (SELECT count(*) FROM lane_writes),
            (SELECT coalesce(sum(used_rows),0)::bigint FROM pipeline_output_capacity),
            (SELECT coalesce(sum(live_rows),0)::bigint FROM pipeline_output_capacity),
            (SELECT coalesce(sum(used_bytes),0)::bigint FROM pipeline_output_capacity),
            (SELECT coalesce(sum(protected_count),0)::bigint FROM pipeline_event_reference
              WHERE event_id='$_cause' AND disposition='ready' AND observed_at='2020-01-02 UTC'),
            (SELECT coalesce(sum(live_count),0)::bigint FROM pipeline_output_commitment
              WHERE reference='key' AND commitment='digest' AND kind='webhook'),
            (SELECT sum(stored_rows)::bigint FROM pipeline_outbox_partition_count)
        ''')).single.toList();
        final before = await totals();
        await expectLater(
          db.transaction<void>((tx) async {
            await db.seedStorageExecute(insert, transaction: tx);
            throw StateError('rollback');
          }),
          throwsStateError,
        );
        expect(await totals(), before);
        await reconcileStorage(session);
        await db.seedStorageExecute(insert);
        expect(await totals(), [1, 4, 4, 8, 4, 4, 5]);
        await db.seedStorageExecute(
          _insert('outbox_20400405', "('2040-04-05 UTC'),('2040-04-05 UTC')"),
        );
        expect(await totals(), [2, 6, 6, 12, 6, 6, 7]);
        final inventory = await db.unsafeQuery('''SELECT child_name,stored_rows
          FROM pipeline_outbox_partition_count ORDER BY child_name''');
        expect(
          [for (final row in inventory) row.toList()],
          [
            ['legacy_outbox', 2],
            ['outbox_20400405', 3],
            ['outbox_default', 2],
          ],
        );
        await reconcileStorage(session);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
