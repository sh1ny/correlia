@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/ingest/admission.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/people/code_sign_in.dart';
import 'package:correlia_server/src/people/people.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../support/secret_fixture.dart';
import '../support/sign_in_fixture.dart';
import '../support/team_fixture.dart';
import 'ingest_config_test.dart' as fixture;

const _ann = 'ann@example.test';
const _bob = 'bob@example.test';
const _sam = 'sam@example.test';

void main() {
  withServerpod(
    'people',
    (builder, _) {
      late Session session;
      late RecordingMail mail;

      setUp(() async {
        session = builder.build();
        mail = RecordingMail();
        initializeSignIn(session.serverpod, mail);
        await initializeIngestSchema(session);
        await session.db.unsafeSimpleExecute(
          'DELETE FROM team_member; DELETE FROM incident_view',
        );
        await PersonRow.db.deleteWhere(
          session,
          where: (t) => Constant.bool(true),
        );
        await session.db.unsafeExecute(
          'TRUNCATE serverpod_auth_core_user CASCADE',
        );
        await session.db.unsafeExecute(
          'TRUNCATE serverpod_auth_idp_rate_limited_request_attempt',
        );
      });

      /// A call by [person], whose session claims every scope there is.
      Session by(PersonRow person) => builder
          .copyWith(
            authentication: AuthenticationOverride.authenticationInfo(
              person.authUserId.uuid,
              {Scope.admin, const Scope('admin')},
            ),
          )
          .build();

      Future<PersonRow> find(String email) async =>
          (await PersonRow.db.findFirstRow(
            session,
            where: (t) => t.email.equals(email),
          ))!;

      Future<List<String>> activeAdmins() async => [
        for (final person in await PersonRow.db.find(
          session,
          where: (t) => t.active.equals(true) & t.role.equals(PersonRole.admin),
          orderBy: (t) => t.email,
        ))
          person.email,
      ];

      Future<List<String>> teamRoles(PersonRow person) async => [
        for (final row in await session.db.unsafeQuery(
          'SELECT team_id,role FROM team_member '
          "WHERE person_id='${person.id}' ORDER BY team_id",
        ))
          '${row[0]} ${row[1]}',
      ];

      Matcher refusedAs(PeopleRefusal reason) => throwsA(
        isA<PeopleException>().having((e) => e.reason, 'reason', reason),
      );

      Future<String> signIn(String email) async {
        await CodeSignIn.requestCode(session, email);
        return (await CodeSignIn.signIn(
          session,
          email,
          mail.codeFor(email),
        )).token;
      }

      /// Runs [body] while every change of a person fails at the commit, after
      /// everything else in its transaction.
      Future<void> refusingCommit(Future<void> Function() body) async {
        await session.db.unsafeSimpleExecute('''
CREATE FUNCTION refuse_removal() RETURNS trigger LANGUAGE plpgsql AS \$\$
BEGIN RAISE EXCEPTION 'removal refused by the test'; END \$\$;
CREATE CONSTRAINT TRIGGER refuse_removal AFTER UPDATE ON person
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION refuse_removal();
''');
        try {
          await body();
        } finally {
          await session.db.unsafeExecute(
            'DROP FUNCTION refuse_removal CASCADE',
          );
        }
      }

      test('role follows the same person', () async {
        final ann = by(await addPerson(session, _ann, role: PersonRole.admin));
        await People.invite(ann, ' Sam@Example.test', PersonRole.viewer);
        final sam = await find(_sam);
        final caller = by(sam);

        for (final role in [
          PersonRole.viewer,
          PersonRole.incidentOperator,
          PersonRole.admin,
        ]) {
          if (role != PersonRole.viewer) {
            await People.changeRole(ann, _sam, role);
          }
          final current = await People.current(caller);
          expect(
            (current!.id, current.email, current.role),
            (sam.id, _sam, role),
          );
          final invited = '${role.name.toLowerCase()}@example.test';
          final attempt = People.invite(caller, invited, PersonRole.viewer);
          if (role == PersonRole.admin) {
            await attempt;
          } else {
            await expectLater(attempt, refusedAs(PeopleRefusal.notAdmin));
          }
        }

        await expectLater(
          People.invite(ann, _sam, PersonRole.viewer),
          refusedAs(PeopleRefusal.alreadyInvited),
        );
        expect((await find(_sam)).role, PersonRole.admin);
        await expectLater(
          People.invite(ann, 'a@example.test, b@example.test', .viewer),
          refusedAs(PeopleRefusal.invalidEmail),
        );
        for (final change in [
          () => People.changeRole(ann, 'nobody@example.test', .admin),
          () => People.remove(ann, 'nobody@example.test'),
        ]) {
          await expectLater(change(), refusedAs(PeopleRefusal.notFound));
        }

        // A demoted admin loses the right at once, whatever the session says.
        await People.changeRole(ann, _sam, PersonRole.viewer);
        await expectLater(
          People.remove(caller, _ann),
          refusedAs(PeopleRefusal.notAdmin),
        );
      });

      test('two admins inviting one address invite one person', () async {
        final ann = by(await addPerson(session, _ann, role: PersonRole.admin));
        final bob = by(await addPerson(session, _bob, role: PersonRole.admin));
        final results = await Future.wait([
          for (final caller in [ann, bob])
            People.invite(caller, _sam, PersonRole.viewer).then<Object?>(
              (_) => null,
              onError: (Object error) => (error as PeopleException).reason,
            ),
        ]);
        expect(
          results,
          unorderedEquals([null, PeopleRefusal.alreadyInvited]),
        );
      });

      test('reinvite restores no previous proof', () async {
        final ann = by(await addPerson(session, _ann, role: PersonRole.admin));
        await People.invite(ann, _sam, PersonRole.incidentOperator);
        final first = await find(_sam);
        await session.db.unsafeExecute(
          teamGrant(first.id!, 'blue', 'operator'),
        );
        final sessions = [await signIn(_sam), await signIn(_sam)];
        await CodeSignIn.requestCode(session, _sam);
        final unused = mail.codeFor(_sam);

        Future<void> expectNoAccess() async {
          for (final token in sessions) {
            expect(await authenticate(session, token), isNull);
          }
          await expectLater(
            CodeSignIn.signIn(session, _sam, unused),
            throwsA(isA<SignInRefusedException>()),
          );
        }

        await People.remove(ann, _sam);
        expect(await People.current(by(first)), isNull);
        await expectNoAccess();
        final delivered = mail.sent.length;
        await CodeSignIn.requestCode(session, _sam);
        expect(mail.sent, hasLength(delivered));

        await People.invite(ann, _sam, PersonRole.viewer);
        await expectNoAccess();
        expect(await teamRoles(first), isEmpty);
        final again = await authenticate(session, await signIn(_sam));
        final current = await find(_sam);
        expect(again!.userIdentifier, current.authUserId.uuid);
        expect((current.id, current.role), (first.id, PersonRole.viewer));
      });

      test('PV9 Removal and return', () async {
        final person = await addPerson(session, _ann, role: PersonRole.admin);
        final ann = by(person);
        final sam = await addPerson(session, _sam);
        for (final (who, name) in [(person, 'Ann'), (sam, 'Sam')]) {
          await session.db.unsafeExecute(
            'INSERT INTO incident_view (person_id,name,description) '
            "VALUES ('${who.id}','$name','/incidents')",
          );
        }
        Future<List<Object?>> views() async => [
          for (final row in await session.db.unsafeQuery(
            'SELECT name FROM incident_view ORDER BY name',
          ))
            row[0],
        ];

        await People.changeRole(ann, _sam, PersonRole.incidentOperator);
        final signedIn = (await authenticate(session, await signIn(_sam)))!;
        await AuthServices.instance.tokenManager.revokeToken(
          session,
          tokenId: signedIn.authId,
        );
        await expectLater(
          People.remove(by(sam), _sam),
          refusedAs(PeopleRefusal.notAdmin),
        );
        await expectLater(
          People.remove(ann, _ann),
          refusedAs(PeopleRefusal.lastAdmin),
        );
        await refusingCommit(
          () => expectLater(
            People.remove(ann, _sam),
            throwsA(isA<DatabaseException>()),
          ),
        );
        expect(await views(), ['Ann', 'Sam']);

        await People.remove(ann, _sam);
        expect(await views(), ['Ann']);
        await People.invite(ann, _sam, PersonRole.viewer);
        expect((await find(_sam)).id, sam.id);
        expect(await views(), ['Ann']);
      });

      test('P11 Failed removal preserves grants', () async {
        final person = await addPerson(session, _ann, role: PersonRole.admin);
        final ann = by(person);
        final sam = await addPerson(session, _sam);
        for (final (who, team, role) in [
          (person, 'blue', 'operator'),
          (sam, 'blue', 'operator'),
          (sam, 'red', 'viewer'),
        ]) {
          await session.db.unsafeExecute(teamGrant(who.id!, team, role));
        }
        final token = await signIn(_sam);
        await CodeSignIn.requestCode(session, _sam);

        await refusingCommit(
          () => expectLater(
            People.remove(ann, _sam),
            throwsA(isA<DatabaseException>()),
          ),
        );
        await expectLater(
          People.remove(ann, _ann),
          refusedAs(PeopleRefusal.lastAdmin),
        );

        expect(await teamRoles(person), ['blue operator']);
        expect(await teamRoles(sam), ['blue operator', 'red viewer']);
        expect((await find(_sam)).active, isTrue);
        expect(await authenticate(session, token), isNotNull);
        await CodeSignIn.signIn(session, _sam, mail.codeFor(_sam));
      });

      test('a removal waits for a sign-in and then ends it', () async {
        final ann = by(await addPerson(session, _ann, role: PersonRole.admin));
        await addPerson(session, _sam);
        final sending = Completer<void>();
        final release = Completer<void>();
        mail.beforeSend = () {
          sending.complete();
          return release.future;
        };
        final request = CodeSignIn.requestCode(session, _sam);
        await sending.future;
        final removal = People.remove(ann, _sam);
        await waitForBlocked(session, 1);
        release.complete();
        await Future.wait([request, removal]);
        await expectLater(
          CodeSignIn.signIn(session, _sam, mail.codeFor(_sam)),
          throwsA(isA<SignInRefusedException>()),
        );
      });

      test('no session outlives a removal that races the sign-in', () async {
        final ann = by(await addPerson(session, _ann, role: PersonRole.admin));
        await addPerson(session, _sam);
        await CodeSignIn.requestCode(session, _sam);
        final (token, _) = await (
          CodeSignIn.signIn(session, _sam, mail.codeFor(_sam)).then<String?>(
            (success) => success.token,
            onError: (Object error) =>
                error is SignInRefusedException ? null : throw error,
          ),
          People.remove(ann, _sam),
        ).wait;
        if (token != null) expect(await authenticate(session, token), isNull);
        expect(await People.current(by(await find(_sam))), isNull);
      });

      test('linked identities share one role', () async {
        final ann = by(await addPerson(session, _ann, role: PersonRole.admin));
        final sam = await addPerson(session, _sam);
        // Two ways to sign in, both linked to Sam's one user.
        final identities = [
          for (final method in ['email', 'test'])
            builder
                .copyWith(
                  authentication: AuthenticationOverride.authenticationInfo(
                    sam.authUserId.uuid,
                    {Scope(method)},
                    authId: const Uuid().v4(),
                  ),
                )
                .build(),
        ];
        await People.changeRole(ann, _sam, PersonRole.incidentOperator);
        for (final identity in identities) {
          final person = await People.current(identity);
          expect(
            (person!.id, person.role),
            (sam.id, PersonRole.incidentOperator),
          );
        }
      });

      test('last admin cannot leave or step down', () async {
        final person = await addPerson(session, _ann, role: PersonRole.admin);
        final ann = by(person);
        await addPerson(session, _sam);
        final token = await signIn(_ann);
        for (final change in [
          () => People.remove(ann, _ann),
          () => People.changeRole(ann, _ann, PersonRole.viewer),
          () => People.changeRole(ann, _ann, PersonRole.incidentOperator),
        ]) {
          await expectLater(change(), refusedAs(PeopleRefusal.lastAdmin));
          expect((await People.current(ann))?.role, PersonRole.admin);
          expect(await authenticate(session, token), isNotNull);
        }
        await People.changeRole(ann, _ann, PersonRole.admin);

        await People.invite(ann, _bob, PersonRole.admin);
        await People.remove(ann, _ann);
        expect(await activeAdmins(), [_bob]);
        expect(await authenticate(session, token), isNull);
        // A removed admin does not count as one who stays.
        await expectLater(
          People.remove(by(await find(_bob)), _bob),
          refusedAs(PeopleRefusal.lastAdmin),
        );
      });

      /// Starts [changes] one after another while Ann's row is locked, so that
      /// they run in this order. Returns why each was refused, or null.
      Future<List<Object?>> inOrder(
        List<Future<void> Function()> changes,
      ) async {
        final release = Completer<void>();
        final held = Completer<void>();
        final holder = session.db.transaction((tx) async {
          await PersonRow.db.lockRows(
            session,
            where: (t) => t.email.equals(_ann),
            lockMode: LockMode.forUpdate,
            transaction: tx,
          );
          held.complete();
          await release.future;
        });
        await held.future;
        final results = <Future<Object?>>[];
        for (final change in changes) {
          results.add(
            change().then<Object?>(
              (_) => null,
              onError: (Object error) => switch (error) {
                PeopleException(:final reason) => reason,
                TeamException(:final reason) => reason,
                _ => throw error,
              },
            ),
          );
          await waitForBlocked(session, results.length);
        }
        release.complete();
        await holder;
        return Future.wait(results);
      }

      Future<void> addTeams() => session.db.unsafeExecute(
        "INSERT INTO team VALUES ('blue','Blue'),('red','Red') "
        'ON CONFLICT DO NOTHING',
      );

      for (final role in [PersonRole.viewer, PersonRole.admin]) {
        test(
          'P12 Grant against removal and invitation: ${role.name}',
          () async {
            await addTeams();
            final ann = by(await addPerson(session, _ann, role: .admin));
            final bob = by(await addPerson(session, _bob, role: .admin));
            final sam = await addPerson(session, _sam, role: role);
            Future<void> grant() =>
                People.setTeamRole(bob, 'blue', _sam, 'operator');
            Future<void> remove() => People.remove(ann, _sam);
            Future<void> invite() => People.invite(ann, _sam, role);

            expect(await inOrder([grant, remove]), [null, null]);
            expect(await teamRoles(sam), isEmpty);
            await invite();
            expect(await teamRoles(sam), isEmpty);

            expect(
              await inOrder([remove, grant, invite]),
              [null, PeopleRefusal.notFound, null],
            );
            expect(await teamRoles(sam), isEmpty);
            expect((await find(_sam)).id, sam.id);

            expect(await inOrder([remove, invite, grant]), [null, null, null]);
            expect(await teamRoles(sam), ['blue operator']);
          },
        );
      }

      test('P12 Grant against removal and invitation: first', () async {
        await addTeams();
        final ann = by(await addPerson(session, _ann, role: .admin));
        final bob = by(await addPerson(session, _bob, role: .admin));
        Future<void> invite() => People.invite(ann, _sam, PersonRole.viewer);
        Future<void> grant() => People.setTeamRole(bob, 'red', _sam, 'viewer');
        final [invited, granted] = await inOrder([invite, grant]);
        expect(invited, isNull);
        expect(granted, anyOf(isNull, PeopleRefusal.notFound));
        final sam = await find(_sam);
        expect(await teamRoles(sam), [if (granted == null) 'red viewer']);
        await grant();
        expect(await teamRoles(sam), ['red viewer']);
      });

      test('P13 Admin and target demotion', () async {
        await addTeams();
        final ann = by(await addPerson(session, _ann, role: .admin));
        final bob = by(await addPerson(session, _bob, role: .admin));
        final sam = await addPerson(session, _sam, role: .admin);
        await People.setTeamRole(ann, 'red', _sam, 'viewer');
        Future<void> Function() edit(Session by, String role) =>
            () => People.setTeamRole(by, 'blue', _sam, role);

        // Both stay admins, so the last edit wins, also when it removes.
        for (final (first, second) in [
          ('viewer', 'operator'),
          ('operator', 'remove'),
          ('remove', 'viewer'),
        ]) {
          expect(
            await inOrder([edit(ann, first), edit(bob, second)]),
            [null, null],
          );
          expect(
            await teamRoles(sam),
            [if (second != 'remove') 'blue $second', 'red viewer'],
          );
        }

        // Neither the target's demotion nor their rights change a team role.
        expect(
          await inOrder([
            () => People.changeRole(ann, _sam, PersonRole.viewer),
            edit(bob, 'operator'),
          ]),
          [null, null],
        );
        expect(await teamRoles(sam), ['blue operator', 'red viewer']);

        // A caller who lost the right while waiting changes nothing.
        for (final leave in [
          () => People.changeRole(ann, _bob, PersonRole.viewer),
          () => People.remove(ann, _bob),
        ]) {
          expect(
            await inOrder([edit(bob, 'viewer'), leave, edit(bob, 'remove')]),
            [null, null, PeopleRefusal.notAdmin],
          );
          expect(await teamRoles(sam), ['blue viewer', 'red viewer']);
          if ((await find(_bob)).active) {
            await People.changeRole(ann, _bob, PersonRole.admin);
          }
        }
      });

      test('a team role that fails at the commit changes nothing', () async {
        await addTeams();
        final ann = by(await addPerson(session, _ann, role: .admin));
        final sam = await addPerson(session, _sam);
        await People.setTeamRole(ann, 'blue', _sam, 'viewer');
        await People.setTeamRole(ann, 'red', _sam, 'viewer');
        final token = await signIn(_sam);
        await CodeSignIn.requestCode(session, _sam);
        await session.db.unsafeSimpleExecute('''
CREATE FUNCTION refuse_role() RETURNS trigger LANGUAGE plpgsql AS \$\$
BEGIN RAISE EXCEPTION 'role refused by the test'; END \$\$;
CREATE CONSTRAINT TRIGGER refuse_role AFTER UPDATE OR DELETE ON team_member
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION refuse_role();
''');
        try {
          for (final role in ['operator', 'remove']) {
            await expectLater(
              People.setTeamRole(ann, 'blue', _sam, role),
              throwsA(isA<DatabaseException>()),
            );
          }
        } finally {
          await session.db.unsafeExecute('DROP FUNCTION refuse_role CASCADE');
        }
        expect(await teamRoles(sam), ['blue viewer', 'red viewer']);
        expect((await find(_sam)).active, isTrue);
        expect(await authenticate(session, token), isNotNull);
        await CodeSignIn.signIn(session, _sam, mail.codeFor(_sam));
      });

      group('concurrent departures keep one admin', () {
        Future<void> remove(Session by, String email) =>
            People.remove(by, email);
        Future<void> demote(Session by, String email) =>
            People.changeRole(by, email, PersonRole.viewer);

        /// Runs [changes] while all of them wait for the same locks.
        Future<List<PeopleRefusal?>> race(
          List<Future<void> Function()> changes,
        ) async {
          final release = Completer<void>();
          final held = Completer<void>();
          final holder = session.db.transaction((tx) async {
            await PersonRow.db.lockRows(
              session,
              where: (t) => t.role.equals(PersonRole.admin),
              lockMode: LockMode.forUpdate,
              transaction: tx,
            );
            held.complete();
            await release.future;
          });
          await held.future;
          final results = [
            for (final change in changes)
              change().then<PeopleRefusal?>(
                (_) => null,
                onError: (Object error) => (error as PeopleException).reason,
              ),
          ];
          await waitForBlocked(session, changes.length);
          release.complete();
          await holder;
          return Future.wait(results);
        }

        for (final (name, first, second, mutual) in [
          ('mutual removal', remove, remove, true),
          ('mutual demotion', demote, demote, true),
          ('removal against demotion', remove, demote, true),
          ('both remove themselves', remove, remove, false),
          ('both demote themselves', demote, demote, false),
          ('one leaves, one steps down', remove, demote, false),
        ]) {
          test(name, () async {
            final ann = await addPerson(session, _ann, role: PersonRole.admin);
            final bob = await addPerson(session, _bob, role: PersonRole.admin);
            final results = await race([
              () => first(by(ann), mutual ? _bob : _ann),
              () => second(by(bob), mutual ? _ann : _bob),
            ]);
            expect(
              results,
              unorderedEquals([
                null,
                mutual ? PeopleRefusal.notAdmin : PeopleRefusal.lastAdmin,
              ]),
            );
            final left = await activeAdmins();
            expect(left, hasLength(1));
            await People.invite(by(await find(left.single)), _sam, .viewer);
          });
        }

        for (final (name, leave) in [('remove', remove), ('demote', demote)]) {
          test('two of three may $name themselves', () async {
            final ann = await addPerson(session, _ann, role: PersonRole.admin);
            final bob = await addPerson(session, _bob, role: PersonRole.admin);
            await addPerson(session, _sam, role: PersonRole.admin);
            expect(
              await race([
                () => leave(by(ann), _ann),
                () => leave(by(bob), _bob),
              ]),
              [null, null],
            );
            expect(await activeAdmins(), [_sam]);
          });
        }
      });

      test('callers without authority never wait for the admin lock', () async {
        await IngestConfigRepository(
          session,
          secretStore: testSecretStore,
        ).publish(fixture.input(1));
        await addPerson(session, _ann, role: PersonRole.admin);
        final sam = by(await addPerson(session, _sam));

        final release = Completer<void>();
        final held = Completer<void>();
        final holder = session.db.transaction((tx) async {
          await PersonRow.db.lockRows(
            session,
            where: (t) => t.email.equals(_ann),
            lockMode: LockMode.forUpdate,
            transaction: tx,
          );
          held.complete();
          await release.future;
        });
        await held.future;
        // More calls than the pool has connections, all answered while the
        // admin's row stays locked.
        await Future.wait([
          for (var i = 0; i < 30; i++)
            expectLater(
              switch (i % 4) {
                0 => People.invite(sam, 'x$i@example.test', PersonRole.admin),
                1 => People.changeRole(sam, _sam, PersonRole.admin),
                2 => People.setTeamRole(sam, 'blue', _sam, 'operator'),
                _ => People.remove(sam, _ann),
              },
              refusedAs(PeopleRefusal.notAdmin),
            ),
        ]);
        final admitted = await IngestAdmission(session).admit(
          sourceId: fixture.sourceId,
          kind: 'alertmanager',
          credential: fixture.input(1).sources.single.credentials.single,
          pathToken: false,
          body: Uint8List.fromList([1]),
          contentType: 'application/json',
          observedAt: DateTime.utc(2026),
          idempotencyKey: 'during-contention',
        );
        expect(admitted, AdmissionOutcome.accepted);
        release.complete();
        await holder;
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
