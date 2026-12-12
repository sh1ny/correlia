@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';

import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:test/test.dart';

import '../db/ingest_config_test.dart' as fixture;
import '../db/pipeline_test.dart' as pipeline;
import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/counting_session.dart';
import '../support/icinga2_pipeline.dart' show clearPipelineTables;
import '../support/incident_fixture.dart' show incidentRule;
import '../support/secret_fixture.dart';
import '../unit/correlation/fixture.dart' show correlationSection;
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;

void main() {
  withServerpod(
    'wide correlation',
    (builder, _) {
      for (final cutoff in [false, true]) {
        group(cutoff ? 'at optional cutoff' : 'production budget', () {
          test('Wide batch beside another worker', () async {
            final session = builder.build();
            final other = builder.build();
            addTearDown(session.close);
            addTearDown(other.close);
            await clearPipelineTables(session);
            await session.db.unsafeSimpleExecute('TRUNCATE incidents CASCADE');
            var now = pipeline.now;
            DateTime clock() => now;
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
                    'id': fixture.sourceId,
                    'kind': 'alertmanager',
                    'enabled': true,
                    'credentials': [
                      {'ref': 'token', 'type': 'bearer'},
                    ],
                    'output_ids': <String>[],
                  },
                ],
                'outputs': <Object?>[],
                if (cutoff)
                  'matcher': {
                    'language': 'matcher',
                    'version': 1,
                    'rules': [
                      {
                        'id': 'optional',
                        'when': {'field': 'summary', 'op': 'exists'},
                        'actions': [
                          {
                            'type': 'set_label',
                            'key': 'extra',
                            'value': 'matched',
                          },
                        ],
                      },
                    ],
                  },
                'correlation': correlationSection([
                  for (var i = 0; i < 32; i++)
                    incidentRule(
                      'rule-$i',
                      keys: ['host'],
                      count: 1,
                      when: {
                        'field': 'labels.host',
                        'op': 'regex',
                        'value': 'node[0-9]+',
                      },
                    ),
                ]),
              },
              {'token': fixture.token(7)},
              runMode: 'test',
              clock: clock,
            );
            Map<String, Object?> alert(String host) => payload.alert(
              labels: {
                'alertname': 'Load',
                'host': host,
                'severity': 'warning',
              },
              startsAt: now.toIso8601String(),
            );
            await pipeline.seed(session, [
              for (var i = 0; i < 1000; i++) alert('node$i'),
            ], observed: now);
            final claimed = Completer<void>();
            final ready = Completer<void>();
            final locked = Completer<void>();
            final timer = Stopwatch();
            var adjustment = Duration.zero;
            final measured = CountingSession(session);
            addTearDown(measured.close);
            final wide = PipelineRepository(
              measured,
              clock: clock,
              afterClaim: () async {
                if (!claimed.isCompleted) claimed.complete();
                await ready.future;
              },
              afterGroupLocksForTest: (tx) async {
                final locks = await measured.db.unsafeQuery(
                  "SELECT count(*) FROM pg_locks WHERE pid=pg_backend_pid() AND locktype='advisory' AND classid=1129271890 AND granted AND objsubid=2",
                  transaction: tx,
                );
                if (!locked.isCompleted) locked.complete();
                expect(locks.single[0], 1024);
              },
              elapsedForTest: cutoff ? () => timer.elapsed + adjustment : null,
              afterKeyReservationForTest: cutoff
                  ? () async {
                      if (adjustment == Duration.zero) {
                        final left = const Duration(seconds: 2) - timer.elapsed;
                        if (left > Duration.zero) adjustment = left;
                      }
                    }
                  : null,
            );
            final peer = PipelineRepository(
              other,
              clock: clock,
              afterClaim: () async {
                ready.complete();
                await locked.future;
              },
            );
            expect(await wide.pinOne(), isTrue);
            await pipeline.seed(other, [
              alert('independent'),
            ], observed: now.add(const Duration(microseconds: 1)));
            expect(await peer.pinOne(), isTrue);
            measured.statements = 0;
            measured.limits = 0;
            timer.start();
            final work = wide.processOne().whenComplete(timer.stop);
            await Future.any<void>([claimed.future, work.then((_) {})]);
            expect(claimed.isCompleted, isTrue);
            final peerWork = peer.processOne();
            final attempts = <Map<String, Object?>>[];
            try {
              expect(await work, isTrue);
              // A cold worker can lose a 20 ms regex call. Exercise the durable
              // schedule, not a local loop inside selection. Never retry a row
              // deadline failure here: it must be reported to the owner.
              while (wide.counters.retryReasons['regex_timeout'] ==
                  attempts.length + 1) {
                final pending = await session.db.unsafeQuery(
                  "SELECT next_attempt_at,attempt_count FROM raw_inbox WHERE status='pending'",
                );
                if (pending.isEmpty) break;
                attempts.add({
                  'reason': 'regex_timeout',
                  'elapsed_us': timer.elapsedMicroseconds,
                  'statements': measured.statements,
                  'limits': measured.limits,
                });
                expect(pending.single[1], attempts.length);
                now = (pending.single[0] as DateTime).toUtc();
                measured.statements = 0;
                measured.limits = 0;
                adjustment = Duration.zero;
                timer
                  ..reset()
                  ..start();
                expect(
                  await wide.processOne().whenComplete(timer.stop),
                  isTrue,
                );
              }
            } finally {
              if (!locked.isCompleted) locked.complete();
              expect(await peerWork, isTrue);
            }
            final result = (await session.db.unsafeQuery('''
SELECT (SELECT count(*) FROM events) AS events,
       (SELECT count(*) FROM alerts) AS alerts,
       (SELECT count(*) FROM incident_alerts WHERE active) AS memberships,
       (SELECT count(*) FROM activity WHERE entity_kind='incident') AS entries,
       (SELECT count(*) FROM outbox) AS copies,
       count(*) AS incidents, count(crossed_version) AS crossed,
       count(DISTINCT ((lock_key >> 54) + 512)) AS buckets
FROM incidents''')).single.toColumnMap();
            final statements = measured.statements;
            final limits = measured.limits;
            final raw = (await session.db.unsafeQuery(
              'SELECT status,attempt_count,outcome_json FROM raw_inbox ORDER BY observed_at',
            ));
            final workItems = await pipeline.count(
              session,
              'incident_notification_intents',
            );
            // ignore: avoid_print
            print(
              jsonEncode({
                ...result,
                'raw': [for (final r in raw) r.toColumnMap()],
                'notification_intents': workItems,
                'statements': statements,
                'deadline_setup': limits,
                'regex_hits': wide.counters.correlationRegexHits,
                'regex_misses': wide.counters.correlationRegexMisses,
                'cutoff': cutoff,
                'commit_us': timer.elapsedMicroseconds,
                'cutoff_us': adjustment.inMicroseconds,
                'transient': wide.counters.transientRetries,
                'charged': wide.counters.internalAttempts,
                'selection_failures': wide.counters.retryReasons,
                'earlier_attempts': attempts,
                'peer_selection_failures': peer.counters.retryReasons,
              }),
            );
            expect(result['events'], 1001);
            expect(result['alerts'], 1001);
            expect(result['incidents'], 32000);
            expect(result['memberships'], 32000);
            expect(result['entries'], 64000);
            expect(result['crossed'], 32000);
            expect(result['copies'], 0);
            expect(result['buckets'], inInclusiveRange(1, 1024));
            expect(workItems, 32000);
            expect(raw.map((r) => r[0]), ['done', 'done']);
            if (cutoff) {
              expect(
                jsonDecode(raw.first[2] as String),
                containsPair('matcher_unattempted', 1000),
              );
            }
            expect(wide.counters.correlationRegexHits, 31000);
            expect(wide.counters.correlationRegexMisses, 1000);
            expect(statements, inInclusiveRange(1, 1648));
            expect(limits, inInclusiveRange(1, statements));
            if (cutoff) return;

            for (final clear in [false, true]) {
              final started = now;
              now = now.add(const Duration(seconds: 1));
              await pipeline.seed(session, [
                for (var i = 0; i < 1000; i++)
                  if (!clear)
                    alert('node$i')
                  else
                    {
                      ...alert('node$i'),
                      'startsAt': started.toIso8601String(),
                      'status': 'resolved',
                      'endsAt': now.toIso8601String(),
                    },
              ], observed: now);
              expect(await wide.pinOne(), isTrue);
              measured.statements = 0;
              measured.limits = 0;
              timer
                ..reset()
                ..start();
              expect(await wide.processOne().whenComplete(timer.stop), isTrue);
              final state = (await session.db.unsafeQuery('''
SELECT (SELECT count(*) FROM incident_alerts WHERE active) AS active,
       (SELECT count(*) FROM activity WHERE entity_kind='incident') AS entries,
       (SELECT count(*) FROM incident_notification_intents) AS work,
       (SELECT count(*) FROM events) AS events,
       (SELECT status FROM raw_inbox ORDER BY observed_at DESC LIMIT 1) AS latest,
       count(*) AS incidents, count(*) FILTER (WHERE status='resolved') AS resolved,
       count(*) FILTER (WHERE observation_count=2) AS repeated
FROM incidents''')).single.toColumnMap();
              // ignore: avoid_print
              print(
                jsonEncode({
                  'phase': clear ? 'clear' : 'repeat',
                  'commit_us': timer.elapsedMicroseconds,
                  'statements': measured.statements,
                  'deadline_setup': measured.limits,
                  'retry_reasons': wide.counters.retryReasons,
                  ...state,
                }),
              );
              expect(state['latest'], 'done');
              expect(state['events'], clear ? 3001 : 2001);
              expect(state['incidents'], 32000);
              expect(state['repeated'], 32000);
              expect(state['active'], clear ? 0 : 32000);
              expect(state['resolved'], clear ? 32000 : 0);
              expect(state['entries'], clear ? 96000 : 64000);
              expect(state['work'], 32000);
            }
          });
        });
      }
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['load'],
  );
}
