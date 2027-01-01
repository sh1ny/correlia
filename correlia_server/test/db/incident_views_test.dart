@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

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

const _step = 31;

Future<List<List<Object?>>> _rows(Session session, String sql) async => [
  for (final row in await session.db.unsafeQuery(sql)) row.toList(),
];

/// Checks the personal keys of the table and that it holds [views].
Future<void> _expectTable(Session session, List<String> views) async {
  expect(
    await _rows(session, '''
      SELECT pg_get_constraintdef(oid) FROM pg_constraint
      WHERE conrelid='incident_view'::regclass AND contype IN ('p','f') ORDER BY 1
    '''),
    [
      ['FOREIGN KEY (person_id) REFERENCES person(id)'],
      ['PRIMARY KEY (person_id, id)'],
    ],
  );
  expect(
    [
      for (final [name] in await _rows(
        session,
        'SELECT name FROM incident_view ORDER BY name',
      ))
        name,
    ],
    views,
  );
}

Future<void> _seedView(Session session, PersonRow person, String name) =>
    session.db.unsafeExecute(
      'INSERT INTO incident_view (person_id,name,description) '
      'VALUES (@person::uuid,@name,@description)',
      parameters: QueryParameters.named({
        'person': person.id!.uuid,
        'name': name,
        'description': '/incidents?st=open',
      }),
    );

void main() {
  withServerpod(
    'fresh installation',
    (builder, _) {
      test('PV8 Fresh and restored databases', () async {
        final session = builder.build();
        addTearDown(session.close);
        initializeSignIn(session.serverpod, RecordingMail());
        await initializeIngestSchema(session);
        await _expectTable(session, []);
        await _seedView(
          session,
          await addPerson(session, 'sam@example.test'),
          'Disks',
        );
        await initializeIngestSchema(session);
        await _expectTable(session, ['Disks']);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
  withServerpod(
    'populated upgrade',
    (builder, _) {
      test('PV8 Fresh and restored databases', () async {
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
        await p.publish([incidentRule('r')]);
        await p.commit([problem('one', 1), problem('two', 1)], at: 1);
        Future<List<List<List<Object?>>>> records() async => [
          for (final table in ['person', 'incidents', 'alerts', 'activity'])
            await _rows(
              session,
              'SELECT to_jsonb(t)::text FROM $table t ORDER BY 1',
            ),
        ];
        final before = await records();
        expect(before, everyElement(isNotEmpty));

        // The reference to people has to wait for anyone who changes them.
        final (held, release) = (Completer<void>(), Completer<void>());
        final holder = session.db.transaction((tx) async {
          await session.db.unsafeExecute(
            'UPDATE person SET email=email',
            transaction: tx,
          );
          held.complete();
          await release.future;
        });
        addTearDown(() {
          if (!release.isCompleted) release.complete();
          return holder;
        });
        await held.future;
        await expectLater(
          applySchemaSteps(
            session,
            schemaSteps,
            lockTimeout: const Duration(milliseconds: 50),
          ),
          throwsA(
            isA<SchemaStepException>()
                .having((e) => e.version, 'step', _step)
                .having(
                  (e) => e.failureClass,
                  'class',
                  SchemaFailureClass.lockTimeout,
                ),
          ),
        );
        expect(
          await _rows(
            session,
            "SELECT to_regclass('incident_view'),"
            '(SELECT max(version) FROM correlia_schema_versions)',
          ),
          [
            [null, _step - 1],
          ],
        );

        release.complete();
        await holder;
        await initializeIngestSchema(session);
        await _expectTable(session, []);
        expect(await records(), before);
        await _seedView(session, sam, 'Disks');
        await initializeIngestSchema(session);
        await _expectTable(session, ['Disks']);
        expect(await records(), before);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
