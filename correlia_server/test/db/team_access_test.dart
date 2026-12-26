@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/incident/incident_operator_repository.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:correlia_server/src/people/team_access.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/counting_session.dart';
import '../support/incident_operator_process.dart' show actionKey;
import '../support/ingest_schema.dart';
import '../support/sign_in_fixture.dart';
import '../support/team_fixture.dart';

void main() {
  withServerpod(
    'team access',
    (builder, _) {
      late Session session;

      setUp(() async {
        session = builder.build();
        initializeSignIn(session.serverpod, RecordingMail());
        await initializeIngestSchema(session);
        await session.db.unsafeSimpleExecute(
          'TRUNCATE incidents,team,person,serverpod_auth_core_user CASCADE',
        );
      });

      Future<int> incident([String? team]) async {
        final id =
            (await session.db.unsafeQuery('''
INSERT INTO incidents(tenant,rule_id,group_digest,lock_key,display_parts,status,
  admission_open,opened_seconds,opened_nanos,snapshot_id,threshold_unit,
  threshold_count,reopen_seconds,version,created_at,updated_at)
SELECT 'default','r',n::text,n,'[]','open',true,0,0,'s',
  'distinct_active_alerts',2,0,1,correlia_now(),correlia_now()
FROM (SELECT count(*) AS n FROM incidents) i RETURNING id''')).single[0]
                as int;
        if (team != null) {
          await session.db.unsafeExecute(teamIncident(id, team));
        }
        return id;
      }

      Future<void> grant(PersonRow person, String team, String role) =>
          session.db.unsafeExecute(teamGrant(person.id!, team, role));

      test('TA1 Opposite roles', () async {
        final incidents = {
          for (final team in ['blue', 'red', 'green', null])
            await incident(team): team,
        };
        final sam = await addPerson(session, 'sam@example.test');
        await grant(sam, 'blue', 'operator');
        await grant(sam, 'red', 'viewer');
        // Someone else's roles never count for Sam.
        final kim = await addPerson(session, 'kim@example.test');
        await grant(kim, 'green', 'operator');
        await grant(kim, 'red', 'operator');
        final ann = await addPerson(session, 'ann@example.test', role: .admin);

        Future<Map<String?, String>> rights(PersonRow person) async => {
          for (final row in await session.db.unsafeQuery('''
SELECT i.id,${const TeamAccess().allows(.read, person: 'p', incident: 'i')},
  ${const TeamAccess().allows(.act, person: 'p', incident: 'i')}
FROM incidents i, person p WHERE p.id='${person.id}' '''))
            incidents[row[0]]: switch ((row[1], row[2])) {
              (true, true) => 'act',
              (true, false) => 'read',
              (false, false) => 'none',
              _ => 'wrong',
            },
        };

        const teams = {'blue': 'act', 'red': 'read', 'green': 'none'};
        const all = {'blue': 'act', 'red': 'act', 'green': 'act', null: 'act'};
        expect(await rights(sam), {...teams, null: 'read'});
        await PersonRow.db.updateRow(
          session,
          sam.copyWith(role: .incidentOperator),
        );
        expect(await rights(sam), {...teams, null: 'act'});
        await PersonRow.db.updateRow(session, sam.copyWith(role: .admin));
        expect(await rights(sam), all);
        expect(await rights(ann), all);
      });

      test('TA2 Many memberships', () async {
        final sam = await addPerson(session, 'sam@example.test');
        final caller = builder
            .copyWith(
              authentication: AuthenticationOverride.authenticationInfo(
                sam.authUserId.uuid,
                {},
              ),
            )
            .build();
        final acts = await incident('team1');
        final reads = await incident('team2');
        final hidden = await incident('other');
        await grant(sam, 'team1', 'operator');
        await grant(sam, 'team2', 'viewer');

        /// The answer to each request for these incidents, and the number of
        /// statements that read team roles.
        Future<List<String>> decide(Session caller) async {
          final counted = CountingSession(
            caller,
            include: (sql) => sql.contains('team_member'),
          )..updateAuthenticated(caller.authenticated);
          final answers = <String>[];
          for (final ids in [
            [acts],
            [acts, reads],
            [reads, acts],
            [hidden, reads],
            [reads, hidden],
            [acts, 99999],
            <int>[],
          ]) {
            try {
              await IncidentOperatorRepository(
                counted,
                limitForTest: const Duration(minutes: 2),
              ).mutate(
                ids,
                actionKey(1),
                ids,
                (_, actor, _) async => throw IncidentOperatorException(
                  code: 'admitted $actor',
                ),
              );
            } on IncidentOperatorException catch (error) {
              answers.add(error.code);
            }
          }
          await counted.close();
          return [...answers, '${counted.statements} statements'];
        }

        final expected = [
          'admitted person:${sam.id}',
          'operator_access_denied',
          'operator_access_denied',
          'not_found',
          'not_found',
          'not_found',
          'invalid_input',
          '7 statements',
        ];
        expect(await decide(caller), expected);
        await session.db.unsafeSimpleExecute('''
INSERT INTO team SELECT 'team'||n,'Team' FROM generate_series(3,999) n;
INSERT INTO team_member SELECT '${sam.id}','team'||n,'viewer'
FROM generate_series(3,50) n;
''');
        expect(await decide(caller), expected);
        await PersonRow.db.updateRow(session, sam.copyWith(active: false));
        await expectLater(
          decide(caller),
          throwsA(isA<NotAuthorizedException>()),
        );
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
