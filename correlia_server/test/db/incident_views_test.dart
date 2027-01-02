@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/src/console/saved_views.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/people/people.dart';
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

/// Saves and removes as [person] would, from one device.
extension on TestSessionBuilder {
  Session by(PersonRow person) {
    final session = copyWith(
      authentication: AuthenticationOverride.authenticationInfo(
        person.authUserId.uuid,
        const {},
      ),
    ).build();
    addTearDown(session.close);
    return session;
  }
}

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
  withServerpod(
    'saved views',
    (builder, _) {
      late Session session;
      late PersonRow sam;
      late Session desk;
      late Session phone;

      setUp(() async {
        session = builder.build();
        addTearDown(session.close);
        initializeSignIn(session.serverpod, RecordingMail());
        await initializeIngestSchema(session);
        await session.db.unsafeSimpleExecute(
          'DELETE FROM incident_view; DELETE FROM person; '
          'TRUNCATE serverpod_auth_core_user CASCADE',
        );
        sam = await addPerson(session, 'sam@example.test');
        desk = builder.by(sam);
        phone = builder.by(sam);
      });

      Future<List<String>> names() async => [
        for (final [name] in await _rows(
          session,
          'SELECT name FROM incident_view ORDER BY name COLLATE "C"',
        ))
          name! as String,
      ];
      Future<String> idOf(String name) async => [
        for (final [id] in await _rows(
          session,
          "SELECT id::text FROM incident_view WHERE name='$name'",
        ))
          id! as String,
      ].single;

      /// Saves [name] and returns why the server refused it, or null.
      Future<String?> save(
        String name, {
        String description = '/incidents?st=open',
        Session? via,
      }) async {
        try {
          await SavedViews.save(via ?? desk, name, description);
          return null;
        } on IncidentConsoleException catch (error) {
          expect(error.toJson().keys, {'__className__', 'code'});
          return error.code;
        } on NotAuthorizedException {
          return 'signed out';
        }
      }

      Future<void> fill(int count) async {
        for (var n = 0; n < count; n++) {
          await _seedView(session, sam, 'View $n');
        }
      }

      /// Starts [changes] one after another while Sam's row is locked, so that
      /// they run in this order.
      Future<List<Object?>> inOrder(
        List<Future<Object?> Function()> changes,
      ) async {
        final (held, release) = (Completer<void>(), Completer<void>());
        final holder = session.db.transaction((tx) async {
          await session.db.unsafeQuery(
            "SELECT 1 FROM person WHERE id='${sam.id}' FOR UPDATE",
            transaction: tx,
          );
          held.complete();
          await release.future;
        });
        await held.future;
        final results = <Future<Object?>>[];
        for (final change in changes) {
          results.add(change());
          await waitForBlocked(session, results.length);
        }
        release.complete();
        await holder;
        return Future.wait(results);
      }

      test('PV2 Names and limits', () async {
        const wide = '\u{1d4d0}';
        for (final name in [
          '',
          '  ',
          '\n',
          'Disks\n',
          '\tDisks',
          'a\u0000b',
          'a\u007fb',
          'a\u0085b',
          'a\ud800b',
          'x' * 65,
          wide * 65,
        ]) {
          expect(await save(name), 'invalid_view_name', reason: name);
        }
        for (final name in [
          'all incidents',
          ' ALL INCIDENTS ',
          'Waiting for my teams',
          'acknowledged by ME',
        ]) {
          expect(await save(name), 'duplicate_view_name', reason: name);
        }
        // A wrong name comes first, then a wrong description, then the rest.
        expect(await save(' ', description: ''), 'invalid_view_name');
        expect(
          await save('All incidents', description: ''),
          'invalid_view_description',
        );
        expect(await names(), isEmpty);

        const quoted = "Robert'); DROP TABLE person; --";
        expect(await save('  Two  disks '), isNull);
        expect(await save(wide * 64), isNull);
        expect(await save(quoted), isNull);
        expect(await save('\u00c4rger'), isNull);
        final kept = [quoted, 'Two  disks', '\u00c4rger', wide * 64];
        expect(await names(), kept);
        for (final name in ['two  DISKS', '\u00e4RGER', wide * 64]) {
          expect(await save(name), 'duplicate_view_name', reason: name);
        }
        expect(await save('two disks'), isNull);
        await fill(5);
        expect(await save('View 1'), 'duplicate_view_name');
        expect(await save('all incidents'), 'duplicate_view_name');
        expect(await save('Eleventh'), 'view_limit');
        expect(await names(), hasLength(10));
        expect(await names(), containsAll(kept));
      });

      test('PV3 Competing devices', () async {
        await fill(9);
        expect(
          await inOrder([() => save('Desk'), () => save('Phone', via: phone)]),
          [null, 'view_limit'],
        );
        expect(
          await names(),
          [for (var n = 0; n < 9; n++) 'View $n', 'Desk']..sort(),
        );

        final old = await idOf('Desk');
        await SavedViews.remove(desk, old);
        expect(
          await inOrder([() => save('Desk'), () => save('DESK', via: phone)]),
          [null, 'duplicate_view_name'],
        );
        await SavedViews.remove(phone, old);
        await SavedViews.remove(phone, 'bad-id');
        expect(await names(), contains('Desk'));
        expect(await idOf('Desk'), isNot(old));

        // A change that fails at the commit takes and frees no place.
        final current = await idOf('Desk');
        await session.db.unsafeSimpleExecute(r'''
CREATE FUNCTION refuse_view() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'refused by the test'; END $$;
CREATE CONSTRAINT TRIGGER refuse_view AFTER INSERT OR DELETE ON incident_view
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION refuse_view();
''');
        try {
          final failed = throwsA(isA<DatabaseException>());
          await expectLater(SavedViews.remove(desk, current), failed);
          expect(await save('Late'), 'view_limit');
          await session.db.unsafeExecute(
            'ALTER TABLE incident_view DISABLE TRIGGER refuse_view',
          );
          await SavedViews.remove(desk, current);
          await session.db.unsafeExecute(
            'ALTER TABLE incident_view ENABLE TRIGGER refuse_view',
          );
          await expectLater(save('Late'), failed);
        } finally {
          await session.db.unsafeExecute('DROP FUNCTION refuse_view CASCADE');
        }
        expect(await names(), hasLength(9));
        expect(await save('Late'), isNull);
      });

      test('PV4 Bounded private data', () async {
        final end = (await session.db.unsafeQuery(
          'SELECT (SELECT count(*) FROM activity),(SELECT count(*) FROM outbox)',
        )).single.toList();
        for (final (name, description) in [
          ('Hidden', '/incidents?team=key%3Ahidden'),
          ('Missing', '/incidents?owner=00000000-0000-0000-0000-000000000000'),
          ('Unknown', 'not an address'),
          ('Full', 'x' * 4096),
          ('Wide', '\u00e4' * 2048),
        ]) {
          expect(await save(name, description: description), isNull);
          expect(
            await _rows(
              session,
              "SELECT description FROM incident_view WHERE name='$name'",
            ),
            [
              [description],
            ],
          );
        }
        for (final description in [
          '',
          '/incidents\n',
          '/incidents\u0000',
          '/incidents\u0085',
          '/incidents\ud800',
          'x' * 4097,
          '${'\u00e4' * 2048}x',
        ]) {
          expect(
            await save('Wrong', description: description),
            'invalid_view_description',
          );
        }
        expect(await names(), hasLength(5));
        expect(
          (await session.db.unsafeQuery(
            'SELECT (SELECT count(*) FROM activity),(SELECT count(*) FROM outbox)',
          )).single.toList(),
          end,
        );
      });

      test('PV10 Removal during a save', () async {
        final ann = builder.by(
          await addPerson(session, 'ann@example.test', role: PersonRole.admin),
        );
        Future<Object?> remove() async {
          await People.remove(ann, sam.email);
          return null;
        }

        expect(await inOrder([() => save('Early'), remove]), [null, null]);
        expect(await names(), isEmpty);
        expect(await save('Later'), 'signed out');

        await People.invite(ann, sam.email, PersonRole.viewer);
        expect(await inOrder([remove, () => save('Late')]), [
          null,
          'signed out',
        ]);
        expect(await names(), isEmpty);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
