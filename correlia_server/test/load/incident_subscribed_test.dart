@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:test/test.dart';

import '../db/ingest_config_test.dart' show outputId;
import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/counting_session.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/storage_budget.dart';

void main() {
  withServerpod(
    'subscribed pipeline',
    (builder, _) {
      test('One full subscribed batch', () async {
        final p = IncidentPipeline(builder.build());
        await IncidentHarness.reset(p.session);
        await installStorageFixture(p.session, p.clock());
        final pin = await p.publish(
          [
            for (var n = 0; n < 16; n++)
              incidentRule('r$n', count: 1, keys: ['host']),
          ],
          subscribers: [outputId],
          outputs: [
            {
              'id': outputId,
              'kind': 'plugin',
              'plugin': 'output-nats',
              'sha256': 'a' * 64,
              'config': {
                'server': 'nats://127.0.0.1:4222',
                'stream': 'CORRELIA',
              },
              'secret_refs': {'token': 'key'},
            },
          ],
        );
        final workerSession = CountingSession(p.session);
        addTearDown(workerSession.close);
        final worker = PipelineRepository(workerSession, clock: p.clock);
        await p.seed([
          for (var n = 0; n < 512; n++)
            problem('a', 0, labels: {'host': 'node$n'}),
        ], owner: worker);
        final before = await reconcileStorage(p.session);
        final statements = workerSession.statements,
            limits = workerSession.limits;
        final timer = Stopwatch()..start();
        final processed = await worker.processOne();
        timer.stop();
        final raw = (await p.rows(
          'SELECT status,attempt_count,outcome_json FROM raw_inbox',
        )).single;
        final metrics = {
          'elapsed_us': timer.elapsedMicroseconds,
          'statements': workerSession.statements - statements,
          'limit_settings': workerSession.limits - limits,
          'retries': worker.counters.retryReasons,
          'attempts_charged': raw['attempt_count'],
          'status': raw['status'],
        };
        stdout.writeln(jsonEncode(metrics));
        expect(processed, isTrue);
        expect(raw['status'], 'done');
        expect(raw['attempt_count'], 0);
        expect(worker.counters.retryReasons, isEmpty);
        final counts = (await p.rows('''SELECT
        (SELECT count(*) FROM events) AS events,
        (SELECT sum(octet_length(payload))::bigint FROM events) AS event_bytes,
        (SELECT count(*) FROM incidents WHERE version=2 AND active_members=1) AS groups,
        (SELECT count(*) FROM activity WHERE entity_kind='incident') AS effects,
        (SELECT count(*) FROM incident_notification_intents WHERE version=2) AS crossings,
        (SELECT count(*) FROM outbox) AS stored,
        (SELECT count(DISTINCT message_id) FROM outbox WHERE output_kind='plugin' AND config_snapshot_id='$pin' AND definition_digest IS NOT NULL) AS messages,
        (SELECT sum(octet_length(payload))::bigint FROM outbox) AS copied_bytes,
        (SELECT count(*) FROM pipeline_event_reference r JOIN events e USING(observed_at,event_id,disposition) WHERE protected_count=32) AS protected_causes,
        (SELECT live_count FROM pipeline_output_commitment WHERE reference='key' AND pinned_count=0) AS live_commitments,
        (SELECT count(*) FROM (SELECT convert_from(payload,'UTF8')::json AS body,message_id,event_id FROM outbox) o
          JOIN activity a ON a.cause_event_id=o.event_id AND (o.body->'data'->>'incident_id')::bigint=a.entity_id
          AND (o.body->'data'->>'version')::bigint=a.entity_version AND a.change_kind=o.body->'data'->>'change_kind'
          WHERE o.body->>'id'=o.message_id::text AND o.body->'data'->>'cause_event_id'=o.event_id::text
          AND (o.body->'data'->>'crossed')::boolean=(a.entity_version=2)) AS verified
      ''')).single;
        final lane = (await p.rows(
          "SELECT used_rows,used_bytes,live_rows,pinned_rows,discarded_count FROM pipeline_output_capacity WHERE output_id='$outputId'",
        )).single;
        final children = await p.rows(
          '''SELECT c.relname AS child,count(*) AS physical,inventory.stored_rows
      FROM outbox o JOIN pg_class c ON c.oid=o.tableoid JOIN pipeline_outbox_partition_count inventory
      ON inventory.child_name=c.relname AND inventory.output_id=o.output_id GROUP BY 1,3''',
        );
        final after = await reconcileStorage(p.session);
        expect(counts['stored'], 16384);
        final requested =
            (counts['event_bytes'] as int) + (counts['copied_bytes'] as int);
        stdout.writeln(
          jsonEncode({
            ...metrics,
            ...counts,
            'lane': lane,
            'children': children,
            'retained_delta': after.retained - before.retained,
            'requested_bytes': requested,
            'reserved_delta': after.reserved - before.reserved,
          }),
        );
        expect(requested, lessThanOrEqualTo(16777216));
        expect(after.retained - before.retained, requested);
        expect(after.reserved, 0);
        expect(before.reserved, 16777216);
        expect(counts['events'], 512);
        expect(counts['groups'], 8192);
        expect(counts['crossings'], 8192);
        expect(counts['protected_causes'], 512);
        for (final name in [
          'effects',
          'messages',
          'stored',
          'verified',
          'live_commitments',
        ]) {
          expect(counts[name], 16384, reason: name);
        }
        expect(lane, {
          'used_rows': 16384,
          'used_bytes': counts['copied_bytes'],
          'live_rows': 16384,
          'pinned_rows': 0,
          'discarded_count': 0,
        });
        expect(children.single['physical'], 16384);
        expect(children.single['stored_rows'], 16384);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: true,
    testGroupTagsOverride: ['load'],
  );
}
