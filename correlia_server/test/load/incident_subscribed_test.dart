@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/people/people.dart';
import 'package:correlia_server/src/people/teams.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:test/test.dart';

import '../db/ingest_config_test.dart' show outputId;
import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/counting_session.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/storage_budget.dart';
import '../support/team_fixture.dart';

/// Publishes [rules] correlation rules whose incidents all go to one output.
Future<String> _publish(IncidentPipeline p, int rules, {String? team}) =>
    p.publish(
      [
        for (var n = 0; n < rules; n++)
          incidentRule('r$n', count: 1, keys: ['host'], team: team),
      ],
      subscribers: [outputId],
      outputs: [
        {
          'id': outputId,
          'kind': 'plugin',
          'plugin': 'output-nats',
          'sha256': 'a' * 64,
          'config': {'server': 'nats://127.0.0.1:4222', 'stream': 'CORRELIA'},
          'secret_refs': {'token': 'key'},
        },
      ],
    );

void main() {
  withServerpod(
    'subscribed pipeline',
    (builder, _) {
      test('One full subscribed batch', () async {
        final p = IncidentPipeline(builder.build());
        await IncidentHarness.reset(p.session);
        await installStorageFixture(p.session, p.clock());
        final pin = await _publish(p, 16);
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

      // The second pair shows how much two equal runs differ.
      test('Two workers beside team edits', () async {
        final p = IncidentPipeline(builder.build());
        await installStorageFixture(p.session, p.clock());
        for (final edits in [false, true, false, true]) {
          await _mixed(builder, edits: edits);
        }
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: true,
    testGroupTagsOverride: ['load'],
  );
}

/// Lets two workers open, repeat and clear alerts of team incidents, with or
/// without an admin who renames the team and changes its members meanwhile.
Future<void> _mixed(TestSessionBuilder builder, {required bool edits}) async {
  const alerts = 128, rules = 4, team = 'edited';
  final batches = Platform.environment['CORRELIA_TEAM_LOAD'] == 'full' ? 60 : 6;
  final p = IncidentPipeline(builder.build());
  await IncidentHarness.reset(p.session);
  final people = await teamPeople(p.session, [team]);
  p.pin =
      await p.scalar(
            'SELECT (SELECT "snapshotId" FROM ingest_active_config)',
          )
          as String?;
  p.revision =
      await p.scalar(
            'SELECT coalesce(max(revision),0) FROM ingest_config_snapshot',
          )
          as int;
  await _publish(p, rules, team: team);
  final workers = [
    for (var n = 0; n < 2; n++)
      PipelineRepository(
        builder.build(),
        clock: p.clock,
        retryDelay: (_) => Duration.zero,
      ),
  ];
  // Three batches in turn open 128 alerts, repeat them and clear them.
  for (var n = 0; n < batches; n++) {
    await p.seed(
      [
        for (var i = 0; i < alerts; i++)
          problem(
            'a',
            n,
            clear: n % 3 == 2,
            labels: {'host': 'node${n ~/ 3}-$i'},
          ),
      ],
      at: n,
      owner: workers.first,
    );
  }
  Future<int> pending() async =>
      await p.scalar("SELECT count(*) FROM raw_inbox WHERE status='pending'")
          as int;
  var working = true;
  final edited = <String, List<int>>{'rename': [], 'grant': []};
  var (samples, waits) = (0, 0);
  final admin = builder
      .copyWith(
        authentication: AuthenticationOverride.authenticationInfo(
          people['admin']!.authUserId.uuid,
          {},
        ),
      )
      .build();
  Future<void> repeat(String name, Future<void> Function(int) edit) async {
    for (var n = 0; working && edits; n++) {
      final watch = Stopwatch()..start();
      await edit(n);
      edited[name]!.add(watch.elapsedMicroseconds);
    }
  }

  final timer = Stopwatch()..start();
  final work =
      Future.wait([
        for (final worker in workers)
          Future(() async {
            while (await worker.processOne() || await pending() > 0) {}
          }),
      ]).whenComplete(() {
        timer.stop();
        working = false;
      });
  await Future.wait([
    work,
    repeat('rename', (n) => Teams.rename(admin, team, 'Name $n')),
    repeat(
      'grant',
      (n) => People.setTeamRole(
        admin,
        team,
        people['outsider']!.email,
        const ['viewer', 'operator', 'remove'][n % 3],
      ),
    ),
    Future(() async {
      while (working) {
        samples++;
        waits +=
            await p.scalar(
                  "SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() AND wait_event_type='Lock'",
                )
                as int;
      }
    }),
  ]);
  final result = (await p.rows(
    '''SELECT
    (SELECT count(*) FROM raw_inbox WHERE status='done') AS done,
    (SELECT max(attempt_count) FROM raw_inbox) AS charged,
    (SELECT count(*) FROM events) AS events,
    (SELECT count(*) FROM outbox) AS stored,
    (SELECT count(*) FROM activity WHERE entity_kind='incident') AS effects,
    count(*) AS incidents,count(*) FILTER (WHERE team_id='$team') AS assigned FROM incidents''',
  )).single;
  stdout.writeln(
    jsonEncode({
      'edits': edits,
      'elapsed_us': timer.elapsedMicroseconds,
      for (final MapEntry(:key, :value) in edited.entries) ...{
        '${key}s': value.length,
        '${key}_p50_us': value.isEmpty
            ? null
            : (value..sort())[value.length ~/ 2],
        '${key}_max_us': value.lastOrNull,
      },
      'lock_wait_samples': '$waits in $samples',
      'retries': [for (final w in workers) w.counters.retryReasons],
      'transient': [for (final w in workers) w.counters.transientRetries],
      ...result,
    }),
  );
  expect(result['done'], batches);
  expect(result['events'], batches * alerts);
  expect(result['incidents'], rules * alerts * batches ~/ 3);
  expect(result['assigned'], result['incidents']);
  expect(result['stored'], result['effects']);
}
