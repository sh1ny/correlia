@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/matcher/query_client.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/team_fixture.dart';

Fields _matcher(List<Fields> rules) => {
  'language': 'matcher',
  'version': 1,
  'rules': rules,
};
Fields _rule(String id, List<Fields> actions, {Fields? when}) => {
  'id': id,
  'when': when ?? {'field': 'summary', 'op': 'exists'},
  'actions': actions,
};
Fields _label(String key, String value) => {
  'type': 'set_label',
  'key': key,
  'value': value,
};

void main() {
  withServerpod(
    'incident selection',
    (builder, _) {
      late IncidentPipeline p;
      setUp(() async {
        p = IncidentPipeline(builder.build());
        await IncidentHarness.reset(p.session);
      });
      final independent = incidentRule('independent');
      final dependent = incidentRule('by-patch', keys: ['patched']);
      final optional = _matcher([
        _rule('early', [_label('first', 'accepted')]),
        _rule('optional', [_label('patched', 'new')], when: matchName),
      ]);
      PipelineRepository cutoff() {
        var time = Duration.zero;
        return p.worker(
          regex: controlledRegex(
            completed: () => time = const Duration(seconds: 2),
          ),
          elapsed: () => time,
        );
      }

      test('A cutoff can remove a match', () async {
        await p.publish([independent, dependent], matcher: optional);
        await p.commit([problem('node', 0)], owner: cutoff());
        final event = (await p.events()).single;
        expect(event.labels['first'], 'accepted');
        expect(event.labels['patched'], isNull);
        expect((await p.incidents()).single['rule_id'], 'independent');
        await p.ledger(['opened']);
      });
      test('Historical membership needs a reserve', () async {
        await p.publish([
          incidentRule('history', count: 2, unit: 'observations'),
        ]);
        await p.commit([problem('node', 0)]);
        await p.publish([], matcher: optional);
        await p.commit([problem('node', 1)], at: 1, owner: cutoff());
        expect((await p.events()).last.labels['patched'], isNull);
        await p.ledger(['opened', 'threshold_crossed']);
        expect((await p.incidents()).single['observation_count'], 2);
      });
      test('No incident work is possible', () async {
        await p.publish([], matcher: optional);
        await p.commit([problem('node', 0)], owner: cutoff());
        expect((await p.events()).single.labels['patched'], 'new');
        await p.ledger([]);
      });
      test('Enrichment and priority', () async {
        await p.publish(
          [
            {
              ...incidentRule('missing', keys: ['missing']),
              'priority': 100,
            },
            for (final name in ['high', 'low'])
              {
                ...incidentRule(
                  name,
                  keys: ['patched'],
                  count: 1,
                  unit: 'distinct_hosts',
                  hostField: 'labels.patched',
                  when: {
                    'field': 'severity',
                    'op': 'equals',
                    'value': 'critical',
                  },
                ),
                'priority': name == 'high' ? 2 : 1,
              },
          ],
          matcher: _matcher([
            _rule('apply', [
              _label('patched', 'host-a'),
              {
                'type': 'map_severity',
                'values': {'warning': 'critical'},
              },
            ]),
          ]),
        );
        await p.commit([problem('node', 0)]);
        expect(await p.scalar('SELECT severity FROM alerts'), 'warning');
        final rows = await p.incidents();
        expect(rows.map((r) => r['rule_id']), ['high', 'low']);
        for (final r in rows) {
          expect(r['distinct_hosts'], 1);
          expect(r['current_severity'], 'critical');
          expect(r['active_critical'], 1);
        }
        await p.ledger([
          'opened',
          'threshold_crossed',
          'opened',
          'threshold_crossed',
        ]);
      });
      test('ID-1 structured keys', () async {
        await p.publish([
          incidentRule('structured', keys: ['host', 'service']),
        ]);
        await p.commit([
          problem('a', 0, labels: {'host': 'a|service=b', 'service': 'c'}),
          problem('b', 0, labels: {'host': 'a', 'service': 'b|service=c'}),
        ]);
        expect(
          await p.scalar(
            'SELECT count(DISTINCT group_digest) FROM incidents WHERE active_members=1',
          ),
          2,
        );
        await p.ledger(['opened', 'opened']);
      });
      test('Pinned query enrichment', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final client = MatcherQueryClient(arm: (_, _) => () {});
        addTearDown(() async {
          client.close();
          await server.close(force: true);
        });
        server.listen((r) async {
          await r.drain<void>();
          r.response.write(
            jsonEncode({
              'status': 'success',
              'data': {
                'resultType': 'scalar',
                'result': [0, '42'],
              },
            }),
          );
          await r.response.close();
        });
        final first = await p.publish(
          [dependent],
          matcher: {
            ..._matcher([
              _rule('patch', [
                {
                  'type': 'query',
                  'target': 'demo',
                  'expr': 'up',
                  'key': 'patched',
                },
              ]),
            ]),
            'query_targets': {
              'demo': {'url': 'http://127.0.0.1:${server.port}/api/v1/query'},
            },
          },
        );
        final owner = PipelineRepository(
          p.session,
          clock: p.clock,
          leaseClockForTest: p.clock,
          queryClient: client,
          elapsedForTest: () => Duration.zero,
          evaluationElapsedForTest: () => Duration.zero,
          beforeLeaseLockForTest: (_) async {
            await p.publish([independent]);
          },
        );
        await p.commit([problem('node', 0)], owner: owner);
        expect(p.pin, isNot(first));
        expect((await p.events()).single.labels['patched'], '42');
        final row = (await p.incidents()).single;
        expect(row['snapshot_id'], first);
        expect(row['rule_id'], 'by-patch');
        expect(row['display_parts'].toString(), contains('42'));
        await p.ledger(['opened']);
      });
      test('AS21 Query under a pin', () async {
        await teamPeople(p.session, ['red', 'blue', 'green']);
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final client = MatcherQueryClient(arm: (_, _) => () {});
        addTearDown(() async {
          client.close();
          await server.close(force: true);
        });
        server.listen((r) async {
          await r.drain<void>();
          r.response.write(
            jsonEncode({
              'status': 'success',
              'data': {
                'resultType': 'scalar',
                'result': [0, '42'],
              },
            }),
          );
          await r.response.close();
        });
        final first = await p.publish(
          [incidentRule('r', team: 'red')],
          matcher: {
            ..._matcher([
              _rule('own', [
                {
                  'type': 'query',
                  'target': 'demo',
                  'expr': 'up',
                  'key': 'team',
                },
              ]),
            ]),
            'query_targets': {
              'demo': {'url': 'http://127.0.0.1:${server.port}/api/v1/query'},
            },
          },
        );
        final owner = PipelineRepository(
          p.session,
          clock: p.clock,
          leaseClockForTest: p.clock,
          queryClient: client,
          elapsedForTest: () => Duration.zero,
          evaluationElapsedForTest: () => Duration.zero,
          beforeLeaseLockForTest: (_) async {
            await p.publish(
              [incidentRule('r', team: 'blue')],
              matcher: _matcher([
                _rule('own', [
                  {'type': 'team', 'value': 'green'},
                ]),
              ]),
            );
          },
        );
        await p.commit([problem('node', 0)], owner: owner);
        expect(p.pin, isNot(first));
        expect(await p.scalar('SELECT team_id FROM alerts'), '42');
        final row = (await p.incidents()).single;
        expect((row['snapshot_id'], row['team_id']), (first, 'red'));
      });
      for (final correlated in [false, true]) {
        test('AS11 Insert and recovery', () async {
          await p.session.db.unsafeSimpleExecute(r"""
            CREATE FUNCTION reject_update() RETURNS trigger LANGUAGE plpgsql AS $$
            BEGIN RAISE EXCEPTION 'second write'; END; $$;
            CREATE TRIGGER reject_update BEFORE UPDATE ON alerts
            FOR EACH ROW EXECUTE FUNCTION reject_update();
          """);
          addTearDown(
            () => p.session.db.unsafeSimpleExecute(
              'DROP FUNCTION reject_update() CASCADE',
            ),
          );
          await p.publish(
            [if (correlated) independent],
            matcher: _matcher([
              _rule('own', [
                {'type': 'team', 'value': 'final'},
                {
                  'type': 'map_severity',
                  'values': {'warning': 'critical'},
                },
              ]),
            ]),
          );
          await p.commit([
            problem('fires', 0, labels: {'team': 'source'}),
            problem('clears', 0, clear: true, labels: {'team': 'source'}),
          ]);
          expect(
            await p.rows(
              'SELECT status,severity,team_id,version FROM alerts ORDER BY status',
            ),
            [
              for (final status in ['firing', 'resolved'])
                {
                  'status': status,
                  'severity': 'warning',
                  'team_id': 'final',
                  'version': 1,
                },
            ],
          );
          for (final event in await p.events()) {
            expect(event.labels['team'], 'final');
            expect(event.severity.name, 'critical');
            expect(event.labelsOrigin['team'], isNotNull);
          }
          expect(
            await p.scalar(
              "SELECT count(*) FROM activity WHERE entity_kind='alert'",
            ),
            2,
          );
          await p.ledger([if (correlated) 'opened']);
        });
      }
      test('A rejected patch contributes nothing', () async {
        await p.publish(
          [independent, dependent],
          matcher: _matcher([
            _rule('large', [_label('patched', 'x' * 1024)]),
          ]),
        );
        final worker = PipelineRepository(
          p.session,
          clock: p.clock,
          elapsedForTest: () => Duration.zero,
          fanoutLimitForTest: 2100,
        );
        await p.commit([problem('node', 0)], owner: worker);
        expect((await p.events()).single.labels['patched'], isNull);
        expect((await p.incidents()).single['rule_id'], 'independent');
        await p.ledger(['opened']);
      });
      test('Enrichment spends its allowance', () async {
        await p.publish([
          incidentRule('required', when: matchName),
        ], matcher: optional);
        var calls = 0;
        final owner = p.worker(
          regex: controlledRegex(expire: () => ++calls == 1),
        );
        await p.commit([problem('node', 0)], owner: owner);
        expect((await p.events()).single.labels['patched'], isNull);
        expect((await p.incidents()).single['rule_id'], 'required');
        expect(calls, 2);
        await p.ledger(['opened']);
      });
      test('Selection runs out of budget', () async {
        final first = await p.publish([
          independent,
          incidentRule('second', when: matchName),
        ], routed: true);
        final owner = p.worker(regex: controlledRegex(expire: () => true));
        await p.seed([problem('node', 0), problem('sibling', 0)]);
        for (var attempt = 1; attempt <= 5; attempt++) {
          expect(await owner.processOne(), isTrue);
          final raw = (await p.rows(
            'SELECT status,attempt_count,config_snapshot_id,octet_length(body) AS bytes FROM raw_inbox',
          )).single;
          expect(raw['attempt_count'], attempt);
          expect(raw['status'], attempt == 5 ? 'failed' : 'pending');
          expect(raw['config_snapshot_id'], first);
          expect(raw['bytes'], greaterThan(0));
          for (final t in [
            'incidents',
            'incident_alerts',
            'observation_keys',
            'events',
            'alerts',
            'activity',
            'outbox',
            'incident_notification_intents',
          ]) {
            expect(await p.scalar('SELECT count(*) FROM $t'), 0, reason: t);
          }
        }
      });
      test('An excluded firing cannot fail selection', () async {
        await p.publish([independent]);
        await p.commit([problem('node', 1)], at: 1);
        await p.publish([incidentRule('bomb', when: matchName)]);
        var calls = 0;
        final owner = p.worker(
          regex: controlledRegex(
            expire: () {
              calls++;
              return true;
            },
          ),
        );
        await p.commit(
          [problem('node', 0), problem('node', 2, clear: true)],
          at: 2,
          owner: owner,
        );
        expect(calls, 0);
        expect((await p.outcome())['stale'], 1);
        await p.ledger(['opened', 'resolved']);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: false,
    testGroupTagsOverride: ['db'],
  );
}
