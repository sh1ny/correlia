@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import 'ingest_config_test.dart' show outputId;
import 'pipeline_routing_test.dart' show secondOutput;

const _sub = [outputId];
Fields _web(String id) => {
  'id': id,
  'kind': 'webhook',
  'url': 'https://example.test/$id',
  'signing_key_ref': 'key',
};
Fields _patch(String host) => {
  'language': 'matcher',
  'version': 1,
  'rules': [
    {
      'id': 'severity',
      'when': {'field': 'summary', 'op': 'exists'},
      'actions': [
        {'type': 'set_label', 'key': 'host', 'value': host},
        {
          'type': 'map_severity',
          'values': {'warning': 'critical'},
        },
      ],
    },
  ],
};

typedef _Version = (
  String kind,
  int members,
  int observations,
  String? current,
  bool crossed,
);
void main() {
  withServerpod(
    'incident snapshots',
    (builder, _) {
      late IncidentPipeline p;
      setUp(() async {
        p = IncidentPipeline(builder.build());
        await IncidentHarness.reset(p.session);
      });
      Future<void> snapshots(
        List<_Version> versions, {
        int copies = 1,
        bool hosts = false,
        bool acknowledged = false,
      }) async {
        final i = (await p.incidents()).single;
        await p.ledger([
          for (final v in versions) v.$1,
          if (acknowledged) 'acknowledged',
        ], copies: versions.length * copies);
        final rows = await p.rows(
          '''SELECT o.output_id::text,o.message_id::text,o.payload,o.event_id::text,a.occurred_at,
       a.entity_version,a.change_kind,a.cause_event_id::text FROM outbox o JOIN events e ON
       (o.event_observed_at,o.event_id,o.event_disposition)=(e.observed_at,e.event_id,e.disposition)
       JOIN activity a ON a.cause_event_id=e.event_id AND a.cause_raw_id=e.raw_id
         AND a.entity_kind='incident' AND a.entity_version=(convert_from(o.payload,'UTF8')::json->'data'->>'version')::bigint
       ORDER BY a.entity_version,o.output_id''',
        );
        expect(rows, hasLength(versions.length * copies));
        final seen = <String>{};
        var peak = 'warning';
        for (final (n, (kind, members, observations, current, crossed))
            in versions.indexed) {
          final row = rows[n * copies];
          expect(row['entity_version'], n + 1);
          expect(row['change_kind'], kind);
          expect(row['event_id'], row['cause_event_id']);
          final id = row['message_id'] as String;
          expect(
            id,
            matches(
              r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
            ),
          );
          expect(id, isNot(row['event_id']));
          expect(seen.add(id), isTrue);
          final bytes = row['payload'] as Uint8List;
          expect(bytes.length, lessThanOrEqualTo(2048));
          if (current == 'critical') peak = 'critical';
          final body = utf8.decode(bytes);
          expect(body, isNot(contains('PRIVATE')));
          expect(jsonDecode(body), {
            'specversion': '1.0',
            'type': 'io.correlia.incident.v1',
            'source': 'urn:correlia:incidents',
            'subject': '${i['id']}',
            'id': id,
            'time': (row['occurred_at'] as DateTime).toUtc().toIso8601String(),
            'datacontenttype': 'application/json',
            'data': {
              'tenant': 'default',
              'incident_id': '${i['id']}',
              'version': '${n + 1}',
              'change_kind': kind,
              'cause_event_id': row['cause_event_id'],
              'rule_id': i['rule_id'],
              'snapshot_id': i['snapshot_id'],
              'group_digest': i['group_digest'],
              'status': members == 0 ? 'resolved' : 'open',
              'admission_open': true,
              'crossed': crossed,
              'active_members': members,
              'distinct_hosts': hosts ? members : 0,
              'observation_count': '$observations',
              'current_severity': current,
              'peak_severity': peak,
            },
          });
          expect(row['output_id'], outputId);
          if (copies == 2) {
            final twin = rows[n * copies + 1];
            expect(twin['output_id'], secondOutput);
            expect(twin['message_id'], id);
            expect(twin['payload'], bytes);
          }
        }
      }

      test('Threshold one', () async {
        await p.publish(
          [incidentRule('r', count: 1)],
          subscribers: [outputId, secondOutput],
          outputs: [_web(outputId), _web(secondOutput)],
        );
        await p.commit([problem('a', 0)]);
        await snapshots([
          ('opened', 1, 1, 'warning', false),
          ('threshold_crossed', 1, 1, 'warning', true),
        ], copies: 2);
      });
      test('Several effects in one batch', () async {
        final rule = incidentRule(
          'r',
          count: 2,
          unit: 'observations',
          reopen: 60,
        );
        await p.publish([rule], subscribers: _sub);
        await p.commit([problem('a', 0)]);
        await p.publish(
          [rule],
          matcher: _patch('PRIVATE-X'),
          subscribers: _sub,
        );
        await p.commit([
          problem('a', 4),
          problem('a', 3, clear: true),
          problem('a', 1),
          problem('b', 5),
          problem('b', 6, clear: true),
          problem('b', 7),
        ], at: 7);
        await snapshots([
          ('opened', 1, 1, 'warning', false),
          ('severity_changed', 1, 2, 'critical', false),
          ('threshold_crossed', 1, 2, 'critical', true),
          ('resolved', 0, 2, null, true),
          ('reopened', 1, 3, 'critical', true),
          ('member_joined', 2, 4, 'critical', true),
          ('member_left', 1, 4, 'critical', true),
          ('member_rejoined', 2, 5, 'critical', true),
        ]);
      });
      test('Folded and internal changes', () async {
        final rule = incidentRule(
          'r',
          unit: 'distinct_hosts',
          hostField: 'labels.host',
        );
        await p.publish([rule], subscribers: _sub);
        await p.commit([
          problem('a', 0, labels: {'host': 'PRIVATE-A'}),
        ]);
        await p.publish(
          [rule],
          subscribers: _sub,
          matcher: _patch('PRIVATE-B'),
        );
        await p.commit([problem('b', 1)], at: 1);
        await p.publish(
          [rule],
          subscribers: _sub,
          matcher: _patch('PRIVATE-C'),
        );
        await p.commit([problem('b', 2)], at: 2);
        final i = (await p.incidents()).single;
        expect(i['observation_count'], 3);
        expect(i['distinct_hosts'], 2);
        await p.h.acknowledge(i['id'] as int, 'PRIVATE-operator');
        await snapshots(
          [
            ('opened', 1, 1, 'warning', false),
            ('member_joined', 2, 2, 'critical', false),
          ],
          hosts: true,
          acknowledged: true,
        );
      });
      test('Sender data stays private', () async {
        await p.session.db.unsafeQuery(
          "SELECT setval('incidents_id_seq',9223372036854775000)",
        );
        await p.publish([
          incidentRule('r' * 64, count: 100),
        ], subscribers: _sub);
        await p.commit([
          for (var n = 0; n < 12; n++)
            problem(
              'PRIVATE-$n',
              0,
              labels: {'grp': 'PRIVATE\u0000GROUP', 'host': 'PRIVATE-$n'},
            ),
        ]);
        await snapshots([
          ('opened', 1, 1, 'warning', false),
          for (var n = 2; n <= 12; n++)
            ('member_joined', n, n, 'warning', false),
        ]);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: true,
    testGroupTagsOverride: ['db'],
  );
}
