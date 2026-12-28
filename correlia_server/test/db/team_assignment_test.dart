@Timeout(Duration(minutes: 5))
library;

import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';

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
        // At four bytes a character these keys need several pages of rows.
        const alerts = 300;
        for (final (second, letter) in ['\u{1F600}', '"'].indexed) {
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
