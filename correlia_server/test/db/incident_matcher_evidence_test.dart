@Timeout(Duration(minutes: 5))
library;

import 'dart:isolate';

import 'package:correlia_server/src/matcher/matcher_regex_worker.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import 'ingest_config_test.dart' show outputId;
import 'pipeline_routing_test.dart' show secondOutput;

void _exit(SendPort _) => Isolate.exit();

Fields _matcher(
  List<Fields> actions, {
  bool later = true,
  bool filter = true,
}) => {
  'language': 'matcher',
  'version': 1,
  'rules': [
    {
      'id': 'optional',
      'when': filter ? matchName : {'field': 'summary', 'op': 'exists'},
      'actions': actions,
    },
    if (later)
      {
        'id': 'later',
        'when': {'field': 'summary', 'op': 'exists'},
        'actions': [
          {'type': 'team', 'value': 'ops'},
        ],
      },
  ],
};

void main() {
  withServerpod(
    'matcher evidence',
    (builder, _) {
      late IncidentPipeline p;
      setUp(() async {
        p = IncidentPipeline(builder.build());
        await IncidentHarness.reset(p.session);
        await p.session.db.unsafeSimpleExecute('TRUNCATE matcher_failure');
      });
      Future<void> check(String pin, int failures, int delivered) async {
        expect(
          await p.rows(
            'SELECT snapshot_id,rule_id,failure_count FROM matcher_failure',
          ),
          [
            {
              'snapshot_id': pin,
              'rule_id': 'optional',
              'failure_count': failures,
            },
          ],
        );
        expect(
          await p.scalar(
            "SELECT count(*) FROM activity WHERE entity_kind='matcher_failure'",
          ),
          1,
        );
        expect(await p.scalar('SELECT count(*) FROM outbox'), delivered);
        expect(
          await p.scalar(
            '''SELECT count(*) FROM outbox o JOIN events e ON
          (o.event_observed_at,o.event_id,o.event_disposition)=(e.observed_at,e.event_id,e.disposition)
          WHERE o.payload=e.payload AND o.message_id IS NULL AND o.output_id='$outputId' ''',
          ),
          delivered,
        );
        expect(await p.scalar('SELECT sum(attempt_count) FROM raw_inbox'), 0);
      }

      for (final exit in [true, false]) {
        test('Regex failure across events: early exit $exit', () async {
          final pin = await p.publish(
            [incidentRule('fallback')],
            routed: true,
            matcher: _matcher([
              {'type': 'owner', 'value': 'matched'},
            ]),
          );
          var starts = 0;
          var elapsed = Duration.zero;
          final worker = MatcherRegexWorker(
            entryPoint: exit ? _exit : null,
            elapsed: () => elapsed,
            arm: (delay, _) {
              if (delay > const Duration(milliseconds: 20)) {
                starts++;
              } else {
                elapsed += const Duration(milliseconds: 10);
              }
              return () {};
            },
          );
          addTearDown(worker.close);
          await p.commit([
            for (var i = 0; i < 12; i++) problem('node$i', 0),
          ], owner: p.worker(regex: worker));
          final events = await p.events();
          expect(events, hasLength(12));
          expect(starts, 1);
          expect(events.map((e) => e.labels['team']), everyElement('ops'));
          expect(
            events.where((e) => e.labels['owner'] == 'matched'),
            hasLength(exit ? 0 : 9),
          );
          expect((await p.incidents()).single['active_members'], 12);
          await check(pin, exit ? 12 : 3, 12);
        });
      }
      test('Late action discards label and route', () async {
        final pin = await p.publish(
          [
            incidentRule('lost', keys: ['owner']),
            incidentRule('other', keys: ['team']),
          ],
          routed: true,
          outputs: [
            for (final id in [outputId, secondOutput])
              {
                'id': id,
                'kind': 'webhook',
                'url': 'https://example.test/$id',
                'signing_key_ref': 'key',
              },
          ],
          matcher: _matcher([
            {'type': 'owner', 'value': 'lost'},
            {'type': 'route', 'output_id': secondOutput},
            {
              'type': 'extract',
              'pattern': '.+',
              'group': 0,
              'field': 'summary',
              'key': 'extracted',
            },
          ], filter: false),
        );
        await p.commit([
          problem('node', 0),
        ], owner: p.worker(regex: controlledRegex(expire: () => true)));
        final event = (await p.events()).single;
        expect(event.labels['owner'], isNull);
        expect(event.labels['extracted'], isNull);
        expect(event.labels['team'], 'ops');
        expect(event.pipeline.enrichmentErrors.single.message, 'optional');
        expect((await p.incidents()).single['rule_id'], 'other');
        await p.ledger(['opened']);
        await check(pin, 1, 1);
      });
      test(
        'Full wire event keeps its alert copy but omits the diagnostic',
        () async {
          final pin = await p.publish(
            [],
            routed: true,
            matcher: _matcher([
              {'type': 'owner', 'value': 'lost'},
            ], later: false),
          );
          // Same-width event IDs, receipt and source times and six-digit raw sizes.
          // Measure with a nonmatching sibling before filling the remaining bytes.
          Fields padded(String name, int extra) => {
            ...problem(name, 0),
            'annotations': {
              for (var n = 0; n < 124; n++) 'pad$n': '"' * 1024,
              for (var n = 0; n < 4; n++)
                'tail$n':
                    ('界' * ((extra ~/ 3 - n * 1023).clamp(0, 1023))) +
                    (n < extra % 3 ? 'x' : ''),
            },
          };
          await p.commit([
            padded('base', 0),
          ], owner: p.worker(regex: controlledRegex()));
          final bytes =
              await p.scalar('SELECT octet_length(payload) FROM events') as int;
          await p.commit([
            padded('node', 262144 - bytes),
          ], owner: p.worker(regex: controlledRegex(expire: () => true)));
          expect(
            await p.scalar('SELECT max(octet_length(payload)) FROM events'),
            262144,
          );
          final event = (await p.events()).singleWhere(
            (e) => e.labels['alertname'] == 'node',
          );
          expect(event.pipeline.enrichmentErrors, isEmpty);
          expect(event.labels['owner'], isNull);
          await check(pin, 1, 2);
        },
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: true,
    testGroupTagsOverride: ['db'],
  );
}
