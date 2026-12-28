@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:correlia_server/src/console/incident_console_reader.dart';
import 'package:correlia_server/src/console/incident_member_reader.dart';
import 'package:correlia_server/src/console/incident_read_budget.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/team_fixture.dart';

Fields _own(String team, {Fields? when}) => {
  'language': 'matcher',
  'version': 1,
  'rules': [
    {
      'id': 'own',
      'when': when ?? {'field': 'summary', 'op': 'exists'},
      'actions': [
        {'type': 'team', 'value': team},
      ],
    },
  ],
};

void main() {
  withServerpod(
    'team assignment',
    (builder, _) {
      late IncidentPipeline p;
      setUp(() async {
        p = IncidentPipeline(builder.build());
        await IncidentHarness.reset(p.session);
      });

      test('AS6 Independent openings', () async {
        final people = await teamPeople(p.session, ['red', 'blue', 'green']);
        final budget = IncidentReadBudget(elapsedForTest: () => Duration.zero);
        const labelled = {'field': 'labels.team', 'op': 'exists'};
        await p.publish([
          incidentRule('red', count: 2, team: 'red', when: labelled),
          incidentRule('blue', count: 1, team: 'blue', when: labelled),
          incidentRule('open', count: 1, when: labelled),
        ]);
        const green = {'team': 'green'};
        await p.commit([
          problem('node', 0, labels: green),
          problem('control', 0),
        ]);
        final rows = await p.rows(
          'SELECT id,rule_id,team_id,crossed_version IS NOT NULL AS crossed '
          'FROM incidents ORDER BY rule_id',
        );
        expect(
          rows.map((r) => (r['rule_id'], r['team_id'], r['crossed'])),
          [('blue', 'blue', true), ('open', null, true), ('red', 'red', false)],
        );
        final [_, open, red] = [for (final row in rows) row['id']! as int];

        Future<Map<String, int>> hidden() async => {
          for (final MapEntry(key: name, value: person) in people.entries)
            name: await budget.run(
              p.session,
              (sql) async => (await IncidentConsoleReader(
                sql,
                teamReader(person),
              ).snapshot()).hiddenOpen,
            ),
        };
        Future<bool> opens(String name, int id) async {
          try {
            await budget.run(
              p.session,
              (sql) => IncidentMemberReader(
                sql,
                teamReader(people[name]!),
              ).page(IncidentMemberRequest.parse('$id')),
            );
            return true;
          } on IncidentConsoleException catch (error) {
            expect(error.code, 'not_found');
            return false;
          }
        }

        expect(await hidden(), {
          'outsider': 0,
          'admin': 1,
          'red': 1,
          'blue': 0,
          'green': 0,
        });
        final everyone = people.keys.toSet();
        expect(await alertReaders(p.session, people), {
          'control': everyone,
          'node': {'admin', 'blue'},
        });
        for (final name in everyone) {
          expect(await opens(name, red), isFalse, reason: name);
        }

        await p.commit([problem('peer', 1, labels: green)], at: 1);
        const both = {'admin', 'blue', 'red'};
        expect(await alertReaders(p.session, people), {
          'control': everyone,
          'node': both,
          'peer': both,
        });
        for (final name in everyone) {
          expect(await opens(name, open), isTrue, reason: name);
          expect(
            await opens(name, red),
            {'admin', 'red'}.contains(name),
            reason: name,
          );
          expect(await opens(name, 9000001), isFalse, reason: name);
        }
      });

      test('the_guide_query_explains_who_sees_an_alert', () async {
        final guide = File('../docs/ingest-pipeline.md').readAsStringSync();
        final query = guide
            .split('```sql\n')
            .singleWhere((block) => block.contains('AS key_registered'))
            .split('```')
            .first
            .split('\n')
            .where((line) => !line.startsWith(r'\set'))
            .join('\n');
        final people = await teamPeople(p.session, ['red', 'blue']);
        Future<List<List<Object?>>> explain(String alert) async => [
          for (final row in await p.rows(
            query
                .replaceFirst(":'tenant'", "'default'")
                .replaceFirst(":'email'", "'${people['blue']!.email}'")
                .replaceFirst(
                  ":'fingerprint'",
                  "(SELECT fingerprint FROM alerts WHERE summary='$alert')",
                ),
          ))
            [
              for (final column in [
                'status',
                'alert_key',
                'key_registered',
                'incident_team',
                'rule_id',
                'snapshot_id',
                'member_now',
                'person_role',
                'person_active',
                'person_teams',
              ])
                row[column],
            ],
        ];
        const labelled = {'field': 'labels.team', 'op': 'exists'};
        final pin = await p.publish([
          incidentRule('low', count: 9, team: 'blue', when: labelled),
          incidentRule('red', count: 1, team: 'red', when: labelled),
        ]);
        await p.commit([
          problem('node', 0, labels: {'team': 'nobody'}),
          problem('control', 0),
        ]);
        const blue = ['viewer', true, 'blue viewer'];
        expect(await explain('node'), [
          ['firing', 'nobody', false, 'red', 'red', pin, true, ...blue],
        ]);
        await p.commit([
          problem('node', 1, clear: true, labels: {'team': 'nobody'}),
        ], at: 1);
        expect(await explain('node'), [
          ['resolved', 'nobody', false, 'red', 'red', pin, false, ...blue],
        ]);
        expect(await explain('control'), [
          ['firing', null, false, null, null, null, null, ...blue],
        ]);
      });

      test('AS12 Replace and clear', () async {
        var second = 0;
        // Both alerts take the same steps, but only one of them has a team.
        Future<void> step(
          String? team,
          String? stored, {
          bool clear = false,
          String? enriched,
        }) async {
          await p.publish(
            [],
            excluded: ['team'],
            matcher: enriched == null
                ? null
                : _own(
                    enriched,
                    when: {
                      'field': 'labels.alertname',
                      'op': 'equals',
                      'value': 'node',
                    },
                  ),
          );
          await p.commit([
            problem('node', ++second, clear: clear, labels: {'team': ?team}),
            problem('control', second, clear: clear),
          ], at: second);
          final rows = await p.rows("""
            SELECT a.team_id,a.version,a.status,(SELECT count(*) FROM activity c
              WHERE c.entity_kind='alert' AND c.entity_id=a.id) AS entries
            FROM alerts a ORDER BY a.team_id NULLS LAST,a.id
          """);
          expect(rows, hasLength(2));
          expect(rows.map((row) => row['team_id']), [stored, null]);
          for (final field in ['version', 'status', 'entries']) {
            expect(rows.first[field], rows.last[field], reason: field);
          }
        }

        await step('blue', 'blue');
        await step('red', 'red');
        await step('red', 'patched', enriched: 'patched');
        await step(null, null);
        await step('green', 'green', clear: true);
        await step('nobody', 'nobody');
      });

      test('AS15 Exact text', () async {
        final texts = [
          '',
          '  ',
          ' blue ',
          'blue',
          'Blue',
          'blue-team',
          'caf\u00e9',
          'cafe\u0301',
          '<b>"blue"</b> & \'red\'',
          r'\u0000',
          'bl\u0000ue',
          '\u{1F600}' * 1024,
        ];
        await p.publish([]);
        await p.commit([
          for (final (i, text) in texts.indexed)
            problem('node-$i', 0, labels: {'team': text}),
        ]);
        final stored = await p.rows('SELECT team_id FROM alerts');
        expect(
          stored.map((row) => row['team_id']),
          unorderedEquals([
            for (final text in texts) text.contains('\u0000') ? null : text,
          ]),
        );
        expect(
          (await p.events()).map((event) => event.labels['team']),
          unorderedEquals(texts),
        );
      });

      test('AS15 Exact text', () async {
        // Four bytes a character, and six once escaped, need several pages.
        const alerts = 300;
        for (final (second, letter) in ['\u{1F600}', '\u0001'].indexed) {
          await p.publish([], matcher: _own(letter * 1024));
          await p.commit([
            for (var i = 0; i < alerts; i++) problem('node-$i', second),
          ], at: second);
          expect(
            await p.rows(
              'SELECT team_id,count(*) AS alerts FROM alerts GROUP BY 1',
            ),
            [
              {'team_id': letter * 1024, 'alerts': alerts},
            ],
          );
        }
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
