@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:correlia_server/src/schema/schema_steps.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/ingest_schema.dart';
import '../support/sign_in_fixture.dart';
import '../support/storage_budget.dart';

const _step = 27;
const _request = '3ea06e31-130c-46c0-ae48-3c45d05886c9';

Matcher _sqlState(String state) => throwsA(
  isA<DatabaseQueryException>().having((e) => e.code, 'SQLSTATE', state),
);

Future<List<List<Object?>>> _rows(Session session, String sql) async => [
  for (final row in await session.db.unsafeQuery(sql)) row.toList(),
];

/// Every record an upgrade has to keep, without the column it adds.
Future<List<List<List<Object?>>>> _records(Session session) async => [
  for (final table in [
    'person',
    'alerts',
    'incidents',
    'incident_alerts',
    'incident_notes',
    'incident_operator_requests',
    'activity',
  ])
    await _rows(
      session,
      "SELECT (to_jsonb(t)-'team_id')::text FROM $table t ORDER BY 1",
    ),
];

/// Checks that nobody has a team and no incident belongs to one.
Future<void> _expectNoTeams(Session session) async {
  expect(
    await _rows(session, '''
      SELECT (SELECT count(*) FROM team),(SELECT count(*) FROM team_member),
        (SELECT count(*) FROM incidents WHERE team_id IS NOT NULL)
    '''),
    [
      [0, 0, 0],
    ],
  );
}

/// Opens an incident for each alert name, all of them labelled with a team.
Future<void> _open(IncidentPipeline p, List<String> names, int seconds) =>
    p.commit([
      for (final name in names)
        problem(name, seconds, labels: {'grp': name, 'team': 'blue'}),
    ], at: seconds);

void main() {
  withServerpod(
    'fresh installation',
    (builder, _) {
      test('TA4 Install and upgrade without assignment', () async {
        final session = builder.build();
        addTearDown(session.close);
        await initializeIngestSchema(session);
        await _expectNoTeams(session);
        final p = IncidentPipeline(session);
        await installStorageFixture(session, p.now);
        await p.publish([incidentRule('r')]);
        await _open(p, ['one', 'two'], 1);
        expect(await p.incidents(), hasLength(2));
        await _expectNoTeams(session);
        await initializeIngestSchema(session);
        await _expectNoTeams(session);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
  withServerpod(
    'populated upgrade',
    (builder, _) {
      test('TA4 Install and upgrade without assignment', () async {
        final session = builder.build();
        addTearDown(session.close);
        initializeSignIn(session.serverpod, RecordingMail());
        await applySchemaSteps(session, [
          for (final step in schemaSteps)
            if (step.version < _step) step,
        ]);
        final p = IncidentPipeline(session);
        await installStorageFixture(session, p.now);
        final sam = await addPerson(session, 'sam@example.test');
        await addPerson(session, 'ann@example.test', role: PersonRole.admin);
        await p.publish([incidentRule('r')]);
        await _open(p, ['one', 'two'], 1);
        final actor = 'person:${sam.id}';
        await session.db.unsafeSimpleExecute('''
          INSERT INTO incident_notes(incident_id,note_version,actor_ref,created_at,body)
            SELECT min(id),2,'$actor',correlia_now(),'kept private' FROM incidents;
          INSERT INTO incident_operator_requests(actor_ref,request_id,request_hash,created_at,deadline,result,writer_version)
            VALUES ('$actor','$_request',decode(repeat('00',32),'hex'),correlia_now(),'infinity','{"incidentId":"1"}',1);
        ''');
        final before = await _records(session);
        expect(before, everyElement(isNotEmpty));

        // A step that fails leaves the release before it in place.
        final step = schemaSteps.singleWhere((s) => s.version == _step);
        await expectLater(
          applySchemaSteps(session, [
            SchemaStep(_step, '${step.sql}\nSELECT 1/0;'),
          ]),
          throwsA(
            isA<SchemaStepException>().having((e) => e.version, 'step', _step),
          ),
        );
        expect(
          await _rows(session, '''
            SELECT to_regclass('team'),to_regclass('team_member'),
              (SELECT max(version) FROM correlia_schema_versions),
              EXISTS (SELECT 1 FROM information_schema.columns
                WHERE table_name='incidents' AND column_name='team_id')
          '''),
          [
            [null, null, _step - 1, false],
          ],
        );

        for (var start = 0; start < 2; start++) {
          await initializeIngestSchema(session);
          await _expectNoTeams(session);
          expect(await _records(session), before);
        }
        await _open(p, ['three'], 2);
        expect(await p.incidents(), hasLength(3));
        await _expectNoTeams(session);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
  withServerpod(
    'team constraints',
    (builder, _) {
      test('TA5 One role per person and team', () async {
        final session = builder.build();
        addTearDown(session.close);
        initializeSignIn(session.serverpod, RecordingMail());
        await initializeIngestSchema(session);
        final p = IncidentPipeline(session);
        await installStorageFixture(session, p.now);
        await p.publish([incidentRule('r')]);
        await _open(p, ['one'], 1);
        final sam = '${(await addPerson(session, 'sam@example.test')).id}';
        const nobody = '99999999-9999-4999-8999-999999999999';
        String member(String person, String team, String role) =>
            "INSERT INTO team_member(person_id,team_id,role) VALUES ('$person','$team','$role')";
        await session.db.unsafeSimpleExecute('''
          INSERT INTO team(key,name) VALUES ('blue','On call'),('red','On call');
          ${member(sam, 'blue', 'operator')};
          ${member(sam, 'red', 'viewer')};
          UPDATE incidents SET team_id='blue';
        ''');
        Future<List<Object?>> registry() async => [
          await _rows(session, 'SELECT key,name FROM team ORDER BY key'),
          await _rows(
            session,
            'SELECT person_id::text,team_id,role FROM team_member ORDER BY team_id',
          ),
          await _rows(session, 'SELECT team_id FROM incidents'),
        ];
        final valid = [
          [
            ['blue', 'On call'],
            ['red', 'On call'],
          ],
          [
            [sam, 'blue', 'operator'],
            [sam, 'red', 'viewer'],
          ],
          [
            ['blue'],
          ],
        ];
        expect(await registry(), valid);
        for (final (state, sql) in [
          ('23505', "INSERT INTO team(key,name) VALUES ('blue','Other')"),
          ('23502', "INSERT INTO team(key) VALUES ('green')"),
          ('23505', member(sam, 'blue', 'viewer')),
          ('23514', "UPDATE team_member SET role='admin'"),
          ('23503', member(nobody, 'blue', 'viewer')),
          ('23503', member(sam, 'green', 'viewer')),
          ('23503', "UPDATE incidents SET team_id='green'"),
        ]) {
          await expectLater(
            session.db.unsafeExecute(sql),
            _sqlState(state),
            reason: sql,
          );
          expect(await registry(), valid, reason: sql);
        }
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
