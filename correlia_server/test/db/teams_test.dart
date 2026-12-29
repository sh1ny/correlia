@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/people/people.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:correlia_server/src/people/teams.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/sign_in_fixture.dart';
import '../support/team_fixture.dart';

/// Text of [length] characters that each take two UTF-16 units.
String _wide(int length) => '\u{1F600}' * length;

/// Text no key, name or search may contain.
const _malformed = ['a\u0000b', 'a\u001f', '\u007f', 'a\u009fb', 'a\ud800'];

/// What [refusal] a call answers with.
Matcher refusedTeam(TeamRefusal refusal) =>
    throwsA(isA<TeamException>().having((e) => e.reason, 'reason', refusal));

void main() {
  withServerpod(
    'teams',
    (builder, _) {
      late Session session;
      late Session admin;
      late Session other;

      Session by(PersonRow person) => builder
          .copyWith(
            authentication: AuthenticationOverride.authenticationInfo(
              person.authUserId.uuid,
              {},
            ),
          )
          .build();

      setUp(() async {
        session = builder.build();
        initializeSignIn(session.serverpod, RecordingMail());
        await IncidentHarness.reset(session);
        await session.db.unsafeExecute(
          'TRUNCATE serverpod_auth_core_user CASCADE',
        );
        admin = by((await teamPeople(session, []))['admin']!);
        other = by(await addReader(session, role: PersonRole.admin));
      });

      Future<List<List<Object?>>> rows(String sql) async => [
        for (final row in await session.db.unsafeQuery(sql)) row.toList(),
      ];
      Future<List<List<Object?>>> teams() =>
          rows('SELECT key,name FROM team ORDER BY key COLLATE "C"');
      (String, String) pair(TeamInfo team) => (team.key, team.name);

      /// Adds [count] teams that share [name], with keys in ascending order.
      Future<void> addTeams(int count, String name) => session.db.unsafeExecute(
        "INSERT INTO team SELECT 'key-'||lpad(n::text,3,'0'),@name "
        'FROM generate_series(1,$count) n',
        parameters: QueryParameters.named({'name': name}),
      );

      /// Adds [count] viewers of [team] and returns their IDs in order.
      Future<List<String>> addMembers(int count, String team) async {
        await session.db.unsafeExecute('''
WITH added AS (
  INSERT INTO person ("authUserId",email,role,active)
  SELECT gen_random_uuid(),'m'||n||'@example.test','viewer',true
  FROM generate_series(1,$count) n RETURNING id)
INSERT INTO team_member SELECT id,'$team','viewer' FROM added''');
        return [
          for (final row in await rows(
            "SELECT person_id::text FROM team_member WHERE team_id='$team' "
            'ORDER BY person_id',
          ))
            row.single! as String,
        ];
      }

      test('TM1 Exact identity', () async {
        // The last two look alike but are different text.
        const keys = [' Red/% ', 'red/%', 'caf\u00e9', 'cafe\u0301'];
        for (final key in keys) {
          expect(
            pair(await Teams.create(admin, key, ' Same name ')),
            (key, ' Same name '),
          );
        }
        expect(await rows('SELECT * FROM team_member'), isEmpty);
        for (final _ in [1, 2]) {
          expect(
            pair(await Teams.rename(other, 'red/%', 'Red ')),
            ('red/%', 'Red '),
          );
        }
        expect(await teams(), [
          [' Red/% ', ' Same name '],
          ['cafe\u0301', ' Same name '],
          ['caf\u00e9', ' Same name '],
          ['red/%', 'Red '],
        ]);

        // Two renames at once: one of the two names stays, whole.
        final renamed = await Future.wait([
          Teams.rename(admin, 'red/%', 'One'),
          Teams.rename(other, 'red/%', 'Two'),
        ]);
        expect(renamed.map((team) => team.name), ['One', 'Two']);
        expect((await teams()).last.last, anyOf('One', 'Two'));
      });

      test('TM2 Duplicate create', () async {
        final names = ['First', 'Second'];
        final results = await Future.wait([
          for (final (index, caller) in [admin, other].indexed)
            Teams.create(caller, 'blue', names[index]).then<Object>(
              (team) => team.name,
              onError: (Object error) => (error as TeamException).reason,
            ),
        ]);
        expect(results, contains(TeamRefusal.keyTaken));
        final winner = results.whereType<String>().single;
        await addMembers(1, 'blue');
        await expectLater(
          Teams.create(admin, 'blue', winner),
          refusedTeam(.keyTaken),
        );
        expect(await teams(), [
          ['blue', winner],
        ]);
        expect(await rows('SELECT role FROM team_member'), [
          ['viewer'],
        ]);
      });

      test('TM3 Invalid text', () async {
        for (final text in ['', ' ', '\u00a0', ..._malformed, 'x' * 129]) {
          for (final call in [Teams.create, Teams.rename]) {
            await expectLater(
              call(admin, text, 'Name'),
              refusedTeam(.invalidKey),
            );
            await expectLater(
              call(admin, 'key', text),
              refusedTeam(.invalidName),
            );
          }
        }
        expect(await teams(), isEmpty);
        await expectLater(
          Teams.rename(admin, 'absent', 'Name'),
          refusedTeam(.unknownTeam),
        );
        await Teams.create(admin, _wide(128), _wide(128));
        expect(await teams(), [
          [_wide(128), _wide(128)],
        ]);
      });

      test('TM4 Narrow a search', () async {
        const names = {
          'c': r'50%_\!Pay B',
          'b': r'50%_\!pay a',
          'a': r'50%_\!PAY',
          'd': r'50x_\!pay',
          'e': r'50%x\!pay',
          'f': 'x50%',
          'g': '\u00c9cole',
        };
        for (final MapEntry(:key, :value) in names.entries) {
          await Teams.create(admin, key, value);
        }
        Future<List<String>> search(String prefix) async => [
          for (final team in await Teams.search(admin, prefix)) team.key,
        ];
        expect(await search(r'50%_\!Pa'), ['a', 'b', 'c']);
        expect(await search(r'50%_\!PAY '), ['b', 'c']);
        expect(await search(r'50%_\!pay z'), isEmpty);
        expect(await search('50%'), ['a', 'b', 'c', 'e']);
        expect(await search('\u00c9C'), ['g']);
      });

      test('TM5 Search boundary', () async {
        await addTeams(51, 'Same');
        String key(int n) => 'key-${'$n'.padLeft(3, '0')}';
        for (final prefix in ['sAME', '']) {
          final found = await Teams.search(admin, prefix);
          expect(found.map((team) => team.key), [
            for (var n = 1; n <= 50; n++) key(n),
          ]);
        }
        final last = await Teams.listMembers(admin, key(51), null);
        expect(pair(last.team), (key(51), 'Same'));
        for (final prefix in [..._malformed, 'x' * 129]) {
          await expectLater(
            Teams.search(admin, prefix),
            refusedTeam(.invalidPrefix),
          );
        }
        expect(await Teams.search(admin, _wide(128)), isEmpty);
      });

      /// Every person and every team role, as text.
      Future<List<List<Object?>>> people() async => [
        ...await rows('SELECT p::text FROM person p ORDER BY id'),
        ...await rows('SELECT m::text FROM team_member m ORDER BY 1'),
      ];

      test('TM6 Set and clear', () async {
        await Teams.create(admin, 'blue', 'Blue');
        await Teams.create(admin, 'red', 'Red');
        final sam = await addPerson(session, 'sam@example.test');
        await session.db.unsafeExecute(teamGrant(sam.id!, 'red', 'viewer'));
        Future<List<String>> roles(PersonRow person) async => [
          for (final row in await rows(
            "SELECT team_id||' '||role FROM team_member "
            "WHERE person_id='${person.id}' ORDER BY 1",
          ))
            row.single! as String,
        ];

        for (final (email, role, expected) in [
          (' Sam@Example.test', 'viewer', ['blue viewer', 'red viewer']),
          ('sam@example.TEST ', 'viewer', ['blue viewer', 'red viewer']),
          ('sam@example.test', 'operator', ['blue operator', 'red viewer']),
          ('sam@example.test', 'remove', ['red viewer']),
          ('sam@example.test', 'remove', ['red viewer']),
        ]) {
          await People.setTeamRole(admin, 'blue', email, role);
          expect(await roles(sam), expected);
        }
        expect(
          (await PersonRow.db.findById(session, sam.id!))!.role,
          PersonRole.viewer,
        );

        // An admin's role in a team starts to count when they are demoted.
        final bob = await addPerson(session, 'bob@example.test', role: .admin);
        await People.setTeamRole(admin, 'blue', bob.email, 'viewer');
        await Teams.search(by(bob), '');
        await People.changeRole(admin, bob.email, PersonRole.viewer);
        expect(await roles(bob), ['blue viewer']);
      });

      test('TM7 No implicit invitation', () async {
        await Teams.create(admin, 'blue', 'Blue');
        final sam = await addPerson(session, 'sam@example.test');
        final gone = await addPerson(session, 'gone@example.test');
        await People.setTeamRole(admin, 'blue', sam.email, 'viewer');
        await People.remove(admin, gone.email);
        final before = await people();
        Matcher refused(PeopleRefusal refusal) => throwsA(
          isA<PeopleException>().having((e) => e.reason, 'reason', refusal),
        );
        for (final (key, email, role, refusal) in [
          // Several things are wrong. The first in the documented order shows.
          ('', 'sam', 'admin', refused(.invalidEmail)),
          ('', 'nobody@example.test', 'admin', refusedTeam(.invalidKey)),
          for (final role in ['admin', 'incidentOperator', '', 'Viewer'])
            ('red', 'nobody@example.test', role, refusedTeam(.invalidRole)),
          for (final role in ['viewer', 'remove']) ...[
            ('red', 'nobody@example.test', role, refusedTeam(.unknownTeam)),
            ('blue', 'a@b.test,c@b.test', role, refused(.invalidEmail)),
            ('blue', 'nobody@example.test', role, refused(.notFound)),
            ('blue', gone.email, role, refused(.notFound)),
          ],
        ]) {
          await expectLater(
            People.setTeamRole(admin, key, email, role),
            refusal,
            reason: '$key $email $role',
          );
        }
        await expectLater(
          People.setTeamRole(by(sam), '', 'x', 'x'),
          refused(.notAdmin),
        );
        expect(await people(), before);
      });

      test('TM8 Continue past a removed member', () async {
        await Teams.create(admin, 'blue', 'Blue');
        await Teams.create(admin, 'red', 'Red');
        final ids = await addMembers(101, 'blue');
        await session.db.unsafeExecute(
          "INSERT INTO team_member VALUES ('${ids[60]}','red','operator')",
        );
        Future<TeamMemberPage> page(String? after) =>
            Teams.listMembers(admin, 'blue', after);
        List<String> shown(TeamMemberPage page) => [
          for (final member in page.members) member.personId,
        ];

        final first = await page(null);
        expect(shown(first), ids.sublist(0, 50));
        expect(first.next, ids[49]);
        expect(
          first.members.first.email,
          matches(RegExp(r'^m\d+@example\.test$')),
        );
        await session.db.unsafeExecute(
          "DELETE FROM team_member WHERE person_id='${ids[49]}'",
        );
        final second = await page(first.next);
        expect(shown(second), ids.sublist(50, 100));
        expect(second.members.map((member) => member.role).toSet(), {'viewer'});
        final third = await page(second.next);
        expect(shown(third), [ids[100]]);
        expect(third.next, isNull);

        // Exactly 50 are left after this one, and their roles are current.
        await session.db.unsafeExecute(
          "UPDATE team_member SET role='operator' "
          "WHERE team_id='blue' AND person_id='${ids[60]}'",
        );
        final exact = await page(ids[50]);
        expect(shown(exact), ids.sublist(51));
        expect(exact.next, isNull);
        expect(exact.members[9].role, 'operator');
      });

      test('TM9 Empty or invalid page', () async {
        await Teams.create(admin, 'blue', 'Blue');
        Future<TeamMemberPage> page(String? after) =>
            Teams.listMembers(admin, 'blue', after);
        const end = 'ffffffff-ffff-ffff-ffff-ffffffffffff';
        for (final after in [null, end]) {
          final empty = await page(after);
          expect(pair(empty.team), ('blue', 'Blue'));
          expect(empty.members, isEmpty);
          expect(empty.next, isNull);
        }
        for (final cursor in ['', 'x', end.toUpperCase(), '{$end}', '$end\n']) {
          await expectLater(page(cursor), refusedTeam(.invalidCursor));
        }
        await expectLater(
          Teams.listMembers(admin, 'Blue', null),
          refusedTeam(.unknownTeam),
        );
        await expectLater(
          Teams.listMembers(admin, '', 'x'),
          refusedTeam(.invalidKey),
        );
      });

      test('only an active admin gets past the role check', () async {
        await Teams.create(admin, 'blue', 'Blue');
        final refused = throwsA(
          isA<PeopleException>().having(
            (e) => e.reason,
            'reason',
            PeopleRefusal.notAdmin,
          ),
        );
        final before = await teams();
        final member = await addReader(session);
        await session.db.unsafeExecute(
          teamGrant(member.id!, 'blue', 'operator'),
        );
        for (final caller in [
          by(member),
          by(await addReader(session, role: PersonRole.incidentOperator)),
          session,
        ]) {
          for (final key in ['blue', '']) {
            for (final call in [
              () => Teams.create(caller, key, 'New'),
              () => Teams.rename(caller, key, 'New'),
              () => Teams.search(caller, 'x' * 129),
              () => Teams.listMembers(caller, key, 'x'),
            ]) {
              await expectLater(call(), refused);
            }
          }
        }
        expect(await teams(), before);
      });

      test('an incident opens while a rename is still open', () async {
        final p = IncidentPipeline(session);
        await Teams.create(admin, 'blue', 'Blue');
        await p.publish([incidentRule('r', count: 1, team: 'blue')]);
        // Holds the rename after its write and before its commit.
        await session.db.unsafeSimpleExecute(r'''
CREATE FUNCTION hold_rename() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN PERFORM pg_advisory_xact_lock(4601); RETURN NULL; END $$;
CREATE TRIGGER hold_rename AFTER UPDATE ON team
FOR EACH ROW EXECUTE FUNCTION hold_rename();
''');
        addTearDown(
          () => session.db.unsafeExecute('DROP FUNCTION hold_rename CASCADE'),
        );
        final held = Completer<void>();
        final release = Completer<void>();
        final holder = session.db.transaction((tx) async {
          await session.db.unsafeExecute(
            'SELECT pg_advisory_xact_lock(4601)',
            transaction: tx,
          );
          held.complete();
          await release.future;
        });
        await held.future;
        final order = <String>[];
        final rename = Teams.rename(admin, 'blue', 'New').then((team) {
          order.add('renamed');
          return team;
        });
        await waitForBlocked(session, 1);

        // Fails at once if the rename took a lock that opening waits for.
        await session.db.unsafeQuery(
          "SELECT 1 FROM team WHERE key='blue' FOR KEY SHARE NOWAIT",
        );
        await p.commit([problem('one', 1)], at: 1);
        order.add('opened');
        expect(await rows('SELECT team_id FROM incidents'), [
          ['blue'],
        ]);
        release.complete();
        await holder;
        expect((await rename).name, 'New');
        expect(order, ['opened', 'renamed']);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
