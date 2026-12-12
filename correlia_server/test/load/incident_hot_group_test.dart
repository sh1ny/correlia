@Timeout(Duration(minutes: 8))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/ingest/ingress.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:correlia_server/src/runtime/subsystem.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../db/ingest_config_test.dart' show sourceId, outputId, token;
import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/counting_session.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/secret_fixture.dart';
import '../support/storage_budget.dart';
import '../unit/correlation/fixture.dart';
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;

final class _Routes implements RouteHost {
  _Routes(this.web);
  final WebServer web;
  @override
  void addRoute(Route route, String path) => web.addRoute(route, path);
}

void main() {
  withServerpod(
    'single group',
    (builder, _) {
      for (final small in [true, false]) {
        test(small ? 'Concurrent crossing guard' : 'COR-6 hot group', () async {
          final session = builder.build();
          final p = IncidentPipeline(session);
          await IncidentHarness.reset(session);
          final batch = small ? 2 : 20;
          final waves = small ? 1 : 250;
          final total = batch * waves * 2;
          final threshold = batch + 1;
          final fixed = p.now;
          DateTime clock() => small ? fixed : DateTime.now().toUtc();
          if (small) {
            await installStorageFixture(session, clock());
          }
          final config =
              await IngestConfigRepository(
                session,
                secretStore: testSecretStore,
              ).publishConfig(
                {
                  'format_version': 2,
                  'revision': 1,
                  'expected_active_snapshot': null,
                  'sources': [
                    {
                      'id': sourceId,
                      'kind': 'alertmanager',
                      'enabled': true,
                      'credentials': [
                        {'ref': 'token', 'type': 'bearer'},
                      ],
                      'output_ids': <String>[],
                    },
                  ],
                  'outputs': [
                    {
                      'id': outputId,
                      'kind': 'webhook',
                      'url': 'https://example.test/events',
                      'signing_key_ref': 'key',
                    },
                  ],
                  'incident_output_ids': [outputId],
                  'correlation': correlationSection([
                    incidentRule('hot', count: threshold),
                  ]),
                },
                {'token': token(1), 'key': token(2)},
                runMode: 'test',
                clock: clock,
              );
          final web = WebServer(serverpod: session.serverpod);
          final ingress = IngressSubsystem(
            pod: session.serverpod,
            bootstrap: () => config,
            ready: () => true,
            log: (_) {},
            clock: clock,
          );
          ingress.mountRoutes(_Routes(web));
          await ingress.start();
          addTearDown(ingress.stop);
          expect(await web.start(), isTrue);
          addTearDown(web.stop);
          final client = HttpClient();
          addTearDown(() => client.close(force: true));
          final counts = [CountingSession(session), CountingSession(session)];
          for (final c in counts) {
            addTearDown(c.close);
          }
          final both = Completer<void>();
          var arrived = 0, waits = 0, waitMicros = 0, claims = 0;
          final workers = [
            for (final c in counts)
              PipelineRepository(
                c,
                clock: clock,
                afterClaim: () async {
                  claims++;
                },
                elapsedForTest: small ? () => Duration.zero : null,
                afterDiscoveryForTest: small
                    ? (_) async {
                        if (++arrived == 2) {
                          both.complete();
                        }
                        await both.future;
                      }
                    : null,
                measuredGroupWaitForTest: (d) {
                  waits++;
                  waitMicros += d.inMicroseconds;
                  return d;
                },
              ),
          ];
          final time = Stopwatch();
          final refused = <String, int>{};
          var offered = 0, accepted = 0, lastOffer = 0, intake = 0;
          Future<void> post(int row) async {
            final start = clock().toIso8601String();
            final bytes = utf8.encode(
              jsonEncode(
                payload.groupOf([
                  for (var n = 0; n < batch; n++)
                    payload.alert(
                      startsAt: start,
                      labels: {
                        'alertname': 'node-${row * batch + n}',
                        'grp': 'one',
                        'severity': 'warning',
                      },
                    ),
                ]),
              ),
            );
            offered += batch;
            lastOffer = time.elapsedMicroseconds;
            while (true) {
              final request = await client.post(
                '127.0.0.1',
                web.port!,
                '/hooks/alertmanager/$sourceId',
              );
              request.headers.contentType = ContentType.json;
              request.headers.set('Authorization', 'Bearer ${token(1)}');
              request.headers.set('Idempotency-Key', 'hot-$row');
              request.add(bytes);
              final response = await request.close();
              await response.drain<void>();
              if (response.statusCode == 202) {
                accepted += batch;
                intake = time.elapsedMicroseconds;
                return;
              }
              expect(response.statusCode, anyOf(429, 503));
              refused.update(
                '${response.statusCode}',
                (n) => n + 1,
                ifAbsent: () => 1,
              );
              final retry = int.parse(response.headers.value('retry-after')!);
              await Future<void>.delayed(Duration(seconds: retry));
            }
          }

          // Intake uses absolute offsets. Neither an earlier refusal nor a slow
          // worker moves a later offer. The stream queues only ready pairs.
          final ready = StreamController<int>();
          Future<void> produce() async {
            try {
              await Future.wait([
                for (var i = 0; i < waves; i++)
                  () async {
                    final due =
                        Duration(microseconds: i * 60000000 ~/ waves) -
                        time.elapsed;
                    if (due > Duration.zero) {
                      await Future<void>.delayed(due);
                    }
                    await Future.wait([post(2 * i), post(2 * i + 1)]);
                    ready.add(i);
                  }(),
              ]);
            } finally {
              await ready.close();
            }
          }

          Future<void> process() async {
            final result = await Future.wait([
              for (final worker in workers)
                worker.processOne().whenComplete(() {
                  if (small && !both.isCompleted) {
                    both.complete();
                  }
                }),
            ]);
            if (small) {
              expect(result, [true, true]);
            }
          }

          Future<void> drain() async {
            await for (final _ in ready.stream) {
              expect(
                await Future.wait([
                  for (final worker in workers) worker.pinOne(),
                ]),
                [true, true],
              );
              await process();
            }
            if (small) {
              expect(arrived, 2);
              return;
            }
            while (true) {
              final due =
                  (await p.rows(
                        "SELECT min(coalesce(next_attempt_at,correlia_now())) AS due FROM raw_inbox WHERE status='pending'",
                      )).single['due']
                      as DateTime?;
              if (due == null) return;
              final remaining = due.difference(clock());
              if (remaining > Duration.zero) {
                await Future<void>.delayed(remaining);
              }
              await process();
            }
          }

          time.start();
          await Future.wait([drain(), produce()]);
          time.stop();
          final retries = <String, int>{};
          var regexHits = 0, regexMisses = 0;
          for (final worker in workers) {
            for (final e in worker.counters.retryReasons.entries) {
              retries.update(
                e.key,
                (n) => n + e.value,
                ifAbsent: () => e.value,
              );
            }
            regexHits += worker.counters.correlationRegexHits;
            regexMisses += worker.counters.correlationRegexMisses;
          }
          final facts = (await p.rows('''WITH copies AS MATERIALIZED (
          SELECT convert_from(payload,'UTF8')::jsonb AS body,message_id,event_id FROM outbox
        ) SELECT (SELECT count(*) FROM raw_inbox WHERE status='done') AS drained_rows,
          (SELECT count(*) FROM raw_inbox WHERE status!='done') AS unfinished,
          (SELECT count(*) FROM events) AS drained,(SELECT count(*) FROM alerts) AS alerts,
          (SELECT count(*) FROM incidents) AS incidents,
          (SELECT count(DISTINCT alert_id) FROM incident_alerts WHERE active) AS members,
          (SELECT count(*) FROM activity WHERE entity_kind='incident') AS ledger,
          (SELECT count(*) FROM activity WHERE change_kind='threshold_crossed') AS crossings,
          (SELECT count(*) FROM incident_notification_intents n JOIN activity a ON a.entity_id=n.incident_id AND a.entity_version=n.version AND a.cause_event_id=n.cause_event_id AND a.change_kind=n.kind) AS work,
          (SELECT count(*) FROM outbox) AS intents,
          (SELECT count(DISTINCT o.message_id) FROM copies o JOIN activity a ON a.entity_version=(o.body->'data'->>'version')::bigint
            AND a.entity_id=(o.body->'data'->>'incident_id')::bigint AND a.change_kind=o.body->'data'->>'change_kind'
            AND a.cause_event_id=o.event_id AND o.event_id::text=o.body->'data'->>'cause_event_id'
            AND o.message_id::text=o.body->>'id') AS verified
        ''')).single;
          stdout.writeln(
            jsonEncode({
              ...facts,
              'offered': offered,
              'accepted': accepted,
              'refused_requests': refused,
              'batch': batch,
              'waves': waves,
              'claims': claims,
              'last_offer_us': lastOffer,
              'last_accept_us': intake,
              'elapsed_us': time.elapsedMicroseconds,
              'drain_us': time.elapsedMicroseconds - intake,
              'missed_window': lastOffer > 60000000,
              'alerts_per_second':
                  accepted * 1000000 / time.elapsedMicroseconds,
              'group_waits': waits,
              'group_wait_us': waitMicros,
              'retry_reasons': retries,
              'serialization_retries': retries['serialization'] ?? 0,
              'regex_hits': regexHits,
              'regex_misses': regexMisses,
              'statements': counts[0].statements + counts[1].statements,
              'deadline_setup': counts[0].limits + counts[1].limits,
            }),
          );
          expect(offered, total);
          expect(accepted, total);
          expect(facts['unfinished'], 0);
          expect(facts['drained_rows'], 2 * waves);
          expect(facts['drained'], total);
          expect(facts['alerts'], total);
          expect(facts['members'], total);
          expect(facts['incidents'], 1);
          expect(facts['crossings'], 1);
          expect(facts['work'], 1);
          for (final k in ['ledger', 'intents', 'verified']) {
            expect(facts[k], total + 1, reason: k);
          }
          final incident = (await p.incidents()).single;
          expect(incident['status'], 'open');
          expect(incident['active_members'], total);
          expect(incident['observation_count'], total);
          expect(incident['version'], total + 1);
          expect(incident['crossed_version'], threshold + 1);
          expect(retries, isNot(contains('deadlock')));
          await reconcileStorage(session);
        });
      }
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: true,
    testGroupTagsOverride: ['load'],
  );
}
