import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/access/access.dart';
import 'package:correlia_server/src/access/people_list.dart';
import 'package:correlia_server/src/access/session_manager.dart';
import 'package:correlia_server/src/access/sign_in_address.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/incident/incident_operator_repository.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:path/path.dart' as p;
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/ingest_schema.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

/// The last migration before this change; the migrated schema starts here.
const _baseMigration = '20261123201822967-icinga2-stream-admission';

/// The tables this change adds.
const _accessTables = [
  'access_budget',
  'access_event',
  'access_key_check',
  'first_admin',
  'person',
  'person_session',
  'sign_in_code',
];

/// Every index the access tables need, as `table(columns) unique?`.
const _expectedIndexes = {
  'access_budget(name) unique',
  'access_event(subjectPersonId,occurredAt)',
  'access_key_check(slot) unique',
  'first_admin(slot) unique',
  'person(emailKey) unique',
  'person(emailSort,id)',
  'person(nameSort,id)',
  'person(role,state)',
  'person(state,id)',
  'person_session(endedAt)',
  'person_session(endedAt,createdAt)',
  'person_session(endedAt,lastUsedAt)',
  'person_session(handle) unique',
  'person_session(personId,endedAt)',
  'person_session(tokenDigest) unique',
  'sign_in_code(expiresAt)',
  'sign_in_code(personId) unique',
};

/// The columns of [tables] in [schema], as `table.column type nullable?`.
Future<List<String>> _columns(Session session, String schema) async {
  final rows = await session.db.unsafeQuery(
    '''
    SELECT table_name, column_name, data_type, is_nullable
    FROM information_schema.columns
    WHERE table_schema = @schema AND table_name = ANY(@tables)
    ORDER BY table_name, column_name
    ''',
    parameters: QueryParameters.named({
      'schema': schema,
      'tables': _accessTables,
    }),
  );
  return [
    for (final r in rows)
      '${r[0]}.${r[1]} ${r[2]}${r[3] == 'YES' ? ' nullable' : ''}',
  ];
}

/// The non-primary indexes of the access tables in [schema].
Future<Set<String>> _indexes(Session session, String schema) async {
  final rows = await session.db.unsafeQuery(
    '''
    SELECT t.relname,
      (SELECT string_agg(a.attname, ',' ORDER BY k.ord)
         FROM unnest(ix.indkey) WITH ORDINALITY AS k(attnum, ord)
         JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = k.attnum),
      ix.indisunique
    FROM pg_index ix
    JOIN pg_class t ON t.oid = ix.indrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    WHERE n.nspname = @schema AND t.relname = ANY(@tables)
      AND NOT ix.indisprimary
    ''',
    parameters: QueryParameters.named({
      'schema': schema,
      'tables': _accessTables,
    }),
  );
  return {
    for (final r in rows) '${r[0]}(${r[1]})${r[2] == true ? ' unique' : ''}',
  };
}

/// The migration folders after [_baseMigration], in registry order.
List<String> _laterMigrations() {
  final registry = File(p.join('migrations', 'migration_registry.txt'))
      .readAsLinesSync()
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty && !line.startsWith('#'))
      .toList();
  return registry.sublist(registry.indexOf(_baseMigration) + 1);
}

String _sql(String migration, String file) =>
    File(p.join('migrations', migration, file)).readAsStringSync();

void main() {
  withServerpod(
    'people tables',
    (builder, _) {
      test('a fresh and a migrated database have the same access tables '
          'and indexes', () async {
        final session = builder.build();
        const migrated = 'people_migrated';
        await session.db.unsafeSimpleExecute(
          'DROP SCHEMA IF EXISTS $migrated CASCADE; CREATE SCHEMA $migrated',
        );
        try {
          final later = _laterMigrations();
          expect(later, isNotEmpty, reason: 'this change adds a migration');
          await session.db.unsafeSimpleExecute(
            'SET search_path TO $migrated;\n'
            '${_sql(_baseMigration, 'definition.sql')}',
          );
          for (final migration in later) {
            await session.db.unsafeSimpleExecute(
              'SET search_path TO $migrated;\n'
              '${_sql(migration, 'migration.sql')}',
            );
          }
          await session.db.unsafeSimpleExecute('SET search_path TO public');

          final fresh = await _indexes(session, 'public');
          expect(fresh, _expectedIndexes);
          expect(await _indexes(session, migrated), fresh);
          final freshColumns = await _columns(session, 'public');
          expect(freshColumns, isNotEmpty);
          expect(await _columns(session, migrated), freshColumns);
          expect(
            freshColumns,
            containsAll([
              'person_session.handle bytea',
              'person_session.tokenDigest bytea',
              'access_event.subjectSessionId bigint nullable',
              'access_event.subjectPersonId bigint nullable',
              'person.emailKey text nullable',
              'person.emailSort bytea',
              'person.nameSort bytea',
            ]),
          );
        } finally {
          await session.db.unsafeSimpleExecute(
            'SET search_path TO public; DROP SCHEMA IF EXISTS $migrated CASCADE',
          );
        }
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );

  withServerpod(
    'people lookups',
    (builder, _) {
      test('lookups use an index at 20,000 people', () async {
        final session = builder.build();
        await session.db.unsafeSimpleExecute('''
          INSERT INTO person ("email", "emailKey", "emailSort", "displayName",
            "nameSort", "role", "state", "invitedAt", "codeChallenge",
            "codeHourCount")
          SELECT 'p' || g || '@example.test', 'p' || g || '@example.test',
            convert_to('p' || g || '@example.test', 'UTF8'), 'Person ' || g,
            convert_to('person ' || g, 'UTF8'), 'viewer',
            CASE WHEN g % 10 = 0 THEN 'removed' ELSE 'active' END,
            '2026-12-18 00:00:00', 0, 0
          FROM generate_series(1, 20000) g;
          INSERT INTO person_session ("personId", "tokenDigest", "handle",
            "createdAt", "lastUsedAt", "endedAt", "browser")
          SELECT id, sha256(convert_to('t' || id, 'UTF8')),
            sha256(convert_to('h' || id, 'UTF8')), '2026-12-18 00:00:00',
            '2026-12-18 00:00:00',
            CASE WHEN id % 2 = 0 THEN TIMESTAMP '2026-12-18 01:00:00' END,
            'test'
          FROM person;
          INSERT INTO sign_in_code ("personId", "challenge", "codeHmac",
            "expiresAt", "wrongTries")
          SELECT id, 1, sha256(convert_to('c' || id, 'UTF8')),
            '2026-12-18 00:10:00', 0
          FROM person WHERE id % 4 = 0;
          INSERT INTO access_event ("occurredAt", "kind", "actorRef",
            "subjectPersonId", "eventCount")
          SELECT '2026-12-18 00:00:00', 'signedIn', 'person:' || id, id, 1
          FROM person;
          ANALYZE person; ANALYZE person_session; ANALYZE sign_in_code;
          ANALYZE access_event;
        ''');
        const lookups = {
          'by address': '''SELECT id FROM person
            WHERE "emailKey" = 'p777@example.test' ''',
          'by address prefix':
              '''SELECT id FROM person WHERE "emailSort" >= convert_to('p77', 'UTF8')
            AND "emailSort" < convert_to('p78', 'UTF8')
            ORDER BY "emailSort", id LIMIT 101''',
          'by name prefix':
              '''SELECT id FROM person WHERE "nameSort" >= convert_to('person 77', 'UTF8')
            AND "nameSort" < convert_to('person 78', 'UTF8')
            ORDER BY "nameSort", id LIMIT 101''',
          'by secret digest': '''SELECT id FROM person_session
            WHERE "tokenDigest" = sha256(convert_to('t777', 'UTF8'))''',
          'by handle': '''SELECT id FROM person_session
            WHERE "handle" = sha256(convert_to('h777', 'UTF8'))''',
          'by person': '''SELECT id FROM person_session
            WHERE "personId" = 777 AND "endedAt" IS NULL''',
          'by idle expiry': '''SELECT id FROM person_session
            WHERE "endedAt" IS NULL AND "lastUsedAt" < '2026-12-17 00:00:00' ''',
          'by absolute expiry': '''SELECT id FROM person_session
            WHERE "endedAt" IS NULL AND "createdAt" < '2026-12-17 00:00:00' ''',
          'by code expiry': '''SELECT id FROM sign_in_code
            WHERE "expiresAt" < '2026-12-17 00:00:00' ''',
          'events by person': '''SELECT id FROM access_event
            WHERE "subjectPersonId" = 777 ORDER BY "occurredAt" DESC LIMIT 20''',
        };
        for (final MapEntry(key: name, value: sql) in lookups.entries) {
          final plan = (await session.db.unsafeQuery(
            'EXPLAIN $sql',
          )).map((r) => r[0]! as String).join('\n');
          expect(plan, contains('Index'), reason: '$name:\n$plan');
          expect(plan, isNot(contains('Seq Scan')), reason: '$name:\n$plan');
        }
      });
    },
    testGroupTagsOverride: ['db'],
  );
  withServerpod(
    'people accounts',
    (builder, _) {
      late SignInBench bench;
      late int admin;
      late BenchSession adminSession;

      // The schema steps create the real clock before the bench replaces
      // it, so the incident harness finds them applied.
      setUpAll(() => initializeIngestSchema(builder.build()));

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        admin = await bench.person(_admin, state: 'active', role: 'admin');
        adminSession = await bench.signIn(admin, _admin);
      });

      Future<List<List<Object?>>> rows(
        String sql, [
        Map<String, Object?> parameters = const {},
      ]) async => [
        for (final row in await bench.session.db.unsafeQuery(
          sql,
          parameters: QueryParameters.named(parameters),
        ))
          row.toList(),
      ];

      // Everything an admin write may change, but the callers' last use.
      Future<List<String>> world() async => [
        for (final r in await rows(
          'SELECT id, email, "emailKey", role, state, "displayName" '
          'FROM person ORDER BY id',
        ))
          'person ${r.join(' ')}',
        for (final r in await rows(
          'SELECT id, "endedAt", "endReason" FROM person_session ORDER BY id',
        ))
          'session ${r.join(' ')}',
        for (final r in await rows(
          'SELECT "personId", challenge, "wrongTries" FROM sign_in_code '
          'ORDER BY "personId"',
        ))
          'code ${r.join(' ')}',
        for (final r in await rows(
          'SELECT id, kind, "actorRef", "subjectPersonId", detail '
          'FROM access_event ORDER BY id',
        ))
          'event ${r.join(' ')}',
      ];

      Future<int> active(String email, String role) =>
          bench.person(email, state: 'active', role: role);

      Future<SessionChange> invite(
        String address,
        String role, {
        String? name,
        BenchSession? by,
      }) {
        final invitation = parseInvitation(address, role, name);
        if (invitation == null) fail('not an invitation: $address $role');
        final caller = by ?? adminSession;
        return bench.sessions().invite(
          adminId: caller.personId,
          adminSessionId: caller.sessionId,
          address: invitation.address,
          role: invitation.role,
          displayName: invitation.displayName,
        );
      }

      Future<SessionChange> changeRole(
        int target,
        PersonRole role, {
        BenchSession? by,
        SessionChangeProbe? probe,
      }) {
        final caller = by ?? adminSession;
        return bench
            .sessions(probe: probe)
            .changeRole(
              adminId: caller.personId,
              adminSessionId: caller.sessionId,
              targetId: target,
              role: role,
            );
      }

      Future<SessionChange> remove(
        int target, {
        BenchSession? by,
        SessionChangeProbe? probe,
      }) {
        final caller = by ?? adminSession;
        return bench
            .sessions(probe: probe)
            .remove(
              adminId: caller.personId,
              adminSessionId: caller.sessionId,
              targetId: target,
            );
      }

      Future<SessionChange> endSessions(int target, {BenchSession? by}) {
        final caller = by ?? adminSession;
        return bench.sessions().endPersonSessions(
          adminId: caller.personId,
          adminSessionId: caller.sessionId,
          targetId: target,
        );
      }

      Future<bool> works(BenchSession s) async =>
          await bench.call(bench.lookup(), s.secret) is Proceed;

      Future<String?> roleOf(BenchSession s) async =>
          switch (await bench.lookup().find(s.secret)) {
            FoundSession(:final storedRole) => storedRole,
            _ => null,
          };

      Future<Map<String, Object?>> personRow(int id) async {
        final [row] = await rows(
          'SELECT email, "emailKey", role, state, "displayName" '
          'FROM person WHERE id = @id',
          {'id': id},
        );
        return {
          'email': row[0],
          'emailKey': row[1],
          'role': row[2],
          'state': row[3],
          'name': row[4],
        };
      }

      Future<int> activeAdmins() async =>
          (await rows(
                "SELECT count(*) FROM person WHERE role = 'admin' "
                "AND state = 'active'",
              )).single[0]!
              as int;

      Matcher refused(SessionRefusal refusal) => isA<SessionChangeRefused>()
          .having((r) => r.refusal, 'refusal', refusal);

      Matcher answered(AccessAnswer answer) =>
          isA<Refusal>().having((r) => r.answer, 'answer', answer);

      // A probe that waits at the first lock step until [theirs] reached
      // theirs too.
      SessionChangeProbe barrier(Completer<void> mine, Future<void> theirs) =>
          (step) async {
            if (step != SessionChangeStep.beforeLocks) return;
            if (!mine.isCompleted) mine.complete();
            await theirs;
          };

      test('AC1 roles grant in order', () async {
        final viewer = await active('vera@example.org', 'viewer');
        final operator = await active('otto@example.org', 'operator');
        final people = {
          'viewer': await bench.signIn(viewer, 'vera@example.org'),
          'operator': await bench.signIn(operator, 'otto@example.org'),
          'admin': adminSession,
        };
        final answers = <String, List<Object>>{};
        for (final MapEntry(key: role, value: s) in people.entries) {
          // A use is due before the acknowledgement, the first call.
          await bench.advance(const Duration(minutes: 5));
          final before = (await bench.sessionRow(s.sessionId)).lastUsed;
          final ack = await bench.call(
            bench.lookup(),
            s.secret,
            method: 'incidentOperator.acknowledge',
          );
          final afterAck = (await bench.sessionRow(s.sessionId)).lastUsed;
          if (role == 'viewer') expect(afterAck, before);
          answers[role] = [
            for (final outcome in [
              ack,
              await bench.call(
                bench.lookup(),
                s.secret,
                method: 'alertConsole.snapshot',
              ),
              await bench.call(bench.lookup(), s.secret, method: 'people.list'),
            ])
              switch (outcome) {
                Proceed() => 'allowed',
                Refusal(:final answer) => answer,
              },
          ];
        }
        expect(answers, {
          'viewer': [AccessAnswer.forbidden, 'allowed', AccessAnswer.forbidden],
          'operator': ['allowed', 'allowed', AccessAnswer.forbidden],
          'admin': ['allowed', 'allowed', 'allowed'],
        });
      });

      test(
        'AC2 a stored role that is not one of the three is refused',
        () async {
          final odd = await active('odd@example.org', 'viewer');
          final s = await bench.signIn(odd, 'odd@example.org');
          await rows("UPDATE person SET role = 'superuser' WHERE id = @id", {
            'id': odd,
          });
          for (final method in [
            'me.whoAmI',
            'alertConsole.snapshot',
            'incidentOperator.acknowledge',
            'people.list',
          ]) {
            expect(
              await bench.call(bench.lookup(), s.secret, method: method),
              answered(AccessAnswer.forbidden),
              reason: method,
            );
          }
        },
      );

      test('AC3 invite and sign in', () async {
        final id = switch (await invite(' Mira@Example.org ', 'operator')) {
          PersonInvited(:final personId) => personId,
          final other => fail('not invited: $other'),
        };
        expect(await personRow(id), {
          'email': 'mira@example.org',
          'emailKey': 'mira@example.org',
          'role': 'operator',
          'state': 'invited',
          'name': null,
        });
        final queue = FakeMailQueue();
        expect(
          await bench
              .service(queue: queue, codes: ScriptedCodes(['731904']))
              .requestCode('mira@example.org'),
          isA<RequestAnswered>(),
        );
        expect(queue.mails, [(address: 'mira@example.org', code: '731904')]);
      });

      test('AC4 malformed or repeated invitations are refused', () async {
        await bench.person('ivy@example.org');
        await active('abe@example.org', 'viewer');
        final local = 'a' * (addressMaxBytes - '@example.org'.length + 1);
        expect('$local@example.org'.length, 255);
        for (final (address, role, name) in [
          ('ana\n@example.org', 'viewer', null),
          ('mira@example.org\n', 'viewer', null),
          ('\r\nmira@example.org', 'viewer', null),
          ('mira@example.org\r', 'viewer', null),
          ('\tmira@example.org', 'viewer', null),
          ('mira@example.org\u2028', 'viewer', null),
          ('\u00a0mira@example.org', 'viewer', null),
          ('an\u0085a@example.org', 'viewer', null),
          ('ana@exa\u009fmple.org', 'viewer', null),
          ('ana@', 'viewer', null),
          ('ana', 'viewer', null),
          ('.mira@example.org', 'viewer', null),
          ('mira.@example.org', 'viewer', null),
          ('mira..smith@example.org', 'viewer', null),
          ('"mira"@example.org', 'viewer', null),
          ('mi(ra)@example.org', 'viewer', null),
          ('mi[ra]@example.org', 'viewer', null),
          ('mi;ra@example.org', 'viewer', null),
          ('mi:ra@example.org', 'viewer', null),
          ('mi\\ra@example.org', 'viewer', null),
          ('$local@example.org', 'viewer', null),
          ('ana@example.org', 'viewer', 'N' * 101),
          ('ana@example.org', 'viewer', 'Ana\u0007'),
          ('ana@example.org', 'superuser', null),
        ]) {
          expect(
            parseInvitation(address, role, name),
            isNull,
            reason: '$address $role $name',
          );
        }
        expect(
          parseInvitation('ana@example.org', 'viewer', 'N' * 100),
          isNotNull,
        );
        for (final address in [
          'mira.smith@example.org',
          "o'neil+ops@example.org",
          'a_b-c!#\$%&*/=?^`{|}~@example.org',
        ]) {
          expect(
            parseInvitation(address, 'viewer', null),
            isNotNull,
            reason: address,
          );
        }
        final before = await world();
        for (final address in [
          'ivy@example.org',
          'abe@example.org',
          ' ABE@Example.org',
        ]) {
          expect(
            await invite(address, 'viewer'),
            refused(SessionRefusal.personExists),
            reason: address,
          );
        }
        expect(await world(), before);
      });

      group('AC5 lowering a role ends the sessions', () {
        late int ana;

        setUp(() async {
          ana = await active(_ana, 'operator');
        });

        test('with two sessions and an unused code', () async {
          final first = await bench.signIn(ana, _ana);
          final second = await bench.signIn(ana, _ana);
          await bench.seedCode(ana, '515151', challenge: 7);
          expect(
            await changeRole(ana, PersonRole.viewer),
            isA<SessionsEnded>().having((e) => e.ended, 'ended', [
              first.sessionId,
              second.sessionId,
            ]),
          );
          for (final s in [first, second]) {
            expect(await works(s), isFalse);
            final last = (await bench.events(s.sessionId)).last;
            expect(
              (last.kind, last.actor, last.detail),
              ('session_ended', 'person:$admin', endedByLoweredRoleReason),
            );
          }
          expect(await bench.code(ana), isNull);
          expect(
            await bench.service().enterCode(_ana, '515151'),
            isA<EntryRefused>(),
          );
          expect(await bench.liveSessions(ana), 0);
          expect(await roleOf(await bench.signIn(ana, _ana)), 'viewer');
        });

        test('an entry that commits first is ended by the demotion', () async {
          final s = await bench.signIn(ana, _ana);
          expect(
            await changeRole(ana, PersonRole.viewer),
            isA<SessionsEnded>().having((e) => e.ended, 'ended', [
              s.sessionId,
            ]),
          );
          expect(await works(s), isFalse);
        });

        test('an entry after the demotion is refused and charged', () async {
          await bench.seedCode(ana, '626262');
          expect(
            await changeRole(ana, PersonRole.viewer),
            isA<SessionsEnded>(),
          );
          final charged = await bench.budget(guessBudgetName) ?? 0;
          expect(
            await bench.service().enterCode(_ana, '626262'),
            isA<EntryRefused>(),
          );
          expect(await bench.budget(guessBudgetName), charged + 1);
          expect(await bench.liveSessions(ana), 0);
        });
      });

      test('AC6 raising a role keeps the sessions', () async {
        final vera = await active('vera@example.org', 'viewer');
        final s = await bench.signIn(vera, 'vera@example.org');
        await bench.seedCode(vera, '737373', challenge: 3);
        expect(
          await changeRole(vera, PersonRole.operator),
          isA<SessionsEnded>().having((e) => e.ended, 'ended', isEmpty),
        );
        expect(await roleOf(s), 'operator');
        expect(
          await bench.call(
            bench.lookup(),
            s.secret,
            method: 'incidentOperator.acknowledge',
          ),
          isA<Proceed>(),
        );
        final entry = await bench.service().enterCode(
          'vera@example.org',
          '737373',
        );
        final secret = switch (entry) {
          EntrySignedIn(:final secret) => secret,
          final other => fail('not signed in: $other'),
        };
        expect(
          await bench.call(
            bench.lookup(),
            secret,
            method: 'incidentOperator.acknowledge',
          ),
          isA<Proceed>(),
        );
        expect(await bench.liveSessions(vera), 2);
      });

      test('AC7 an admin cannot change their own role', () async {
        final before = await world();
        expect(
          await changeRole(admin, PersonRole.viewer),
          refused(SessionRefusal.ownRole),
        );
        expect(await world(), before);
      });

      group('acknowledgements', () {
        late IncidentHarness h;

        setUp(() async {
          h = IncidentHarness(bench.session);
          await IncidentHarness.reset(bench.session);
          addTearDown(() => IncidentHarness.reset(bench.session));
        });

        // Acknowledges [incident] as [actor] under [requestId] through the
        // operator receipts, as the endpoint does; true when it ran.
        Future<bool> acknowledge(
          int incident,
          String actor,
          String requestId,
        ) async {
          final version = (await h.incident(incident))['version'] as int;
          var ran = false;
          await IncidentOperatorRepository(bench.session).mutate(
            inputs: [incident],
            actor,
            requestId,
            ['acknowledge', incident, version],
            (sql, now) async {
              ran = true;
              final writer = IncidentWriter(
                bench.session,
                beforeQuery: sql.beforeQuery,
              );
              await writer.lockOperatorIncident(sql.tx, incident);
              await writer.acknowledge(
                sql.tx,
                incident,
                expectedVersion: version,
                actor: OperatorActor(actor),
                now: now,
              );
              return IncidentActionResult(
                incidentId: '$incident',
                version: '${version + 1}',
              );
            },
          );
          return ran;
        }

        Future<List<String>> actors(int incident) async => [
          for (final r in await rows(
            "SELECT actor_ref FROM activity WHERE entity_kind = 'incident' "
            "AND entity_id = @id AND actor_kind = 'operator' ORDER BY id",
            {'id': incident},
          ))
            r[0]! as String,
        ];

        test('AC8 removal ends access at once', () async {
          final otto = await active('otto@example.org', 'operator');
          final s = await bench.signIn(otto, 'otto@example.org');
          await bench.seedCode(otto, '848484', challenge: 5);
          await h.fire('x', t: 0);
          final incident = (await h.incidentIds()).single;
          expect(
            await acknowledge(
              incident,
              'person:$otto',
              '0b7e1c2d-3f4a-4b5c-8d6e-7f8091a2b3c4',
            ),
            isTrue,
          );
          expect(
            await remove(otto),
            isA<SessionsEnded>().having((e) => e.ended, 'ended', [
              s.sessionId,
            ]),
          );
          expect(await works(s), isFalse);
          expect((await bench.sessionRow(s.sessionId)).reason, 'removed');
          expect(
            await bench.service().enterCode('otto@example.org', '848484'),
            isA<EntryRefused>(),
          );
          expect(await bench.code(otto), isNull);
          expect((await personRow(otto))['state'], 'removed');
          expect(await actors(incident), ['person:$otto']);
          expect(
            (await h.incident(incident))['acknowledged_by'],
            'person:$otto',
          );
        });

        test('AC8b inviting a removed address again', () async {
          const request = '5f0c7e9a-2b1d-4c3e-9a8f-6d2e1b0c4a7f';
          final otto = await active('otto@example.org', 'operator');
          await h.fire('x', t: 0);
          await h.fire('y', t: 1, labels: const {'grp': 'g2'});
          final [first, second] = await h.incidentIds();
          expect(await acknowledge(first, 'person:$otto', request), isTrue);
          await remove(otto);
          final again = switch (await invite('otto@example.org', 'operator')) {
            PersonInvited(:final personId) => personId,
            final other => fail('not invited: $other'),
          };
          expect(again, isNot(otto));
          expect(
            await works(await bench.signIn(again, 'otto@example.org')),
            isTrue,
          );
          // The same request ID under the new identity is a new write.
          expect(await acknowledge(second, 'person:$again', request), isTrue);
          expect(await actors(first), ['person:$otto']);
          expect(await actors(second), ['person:$again']);
          expect((await personRow(otto))['state'], 'removed');
          expect((await personRow(again))['state'], 'active');
        });
      });

      test('AC8c a stolen code is cut off', () async {
        final ana = await active(_ana, 'operator');
        final thief = await bench.signIn(ana, _ana);
        expect(await works(thief), isTrue);
        expect(await endSessions(ana), isA<SessionsEnded>());
        expect(
          await bench.call(bench.lookup(), thief.secret),
          answered(AccessAnswer.unauthorized),
        );
      });

      test('AC8d a stolen code not yet used', () async {
        final ana = await active(_ana, 'operator');
        await bench.seedCode(ana, '959595');
        expect(await endSessions(ana), isA<SessionsEnded>());
        expect(
          await bench.service().enterCode(_ana, '959595'),
          isA<EntryRefused>(),
        );
        expect(await bench.liveSessions(ana), 0);
      });

      test('AC9 removing yourself or an unknown person', () async {
        final gone = await active('gone@example.org', 'viewer');
        await remove(gone);
        final before = await world();
        for (final (target, refusal) in [
          (admin, SessionRefusal.ownAccount),
          (999999, SessionRefusal.notFound),
          (gone, SessionRefusal.notFound),
        ]) {
          expect(await remove(target), refused(refusal), reason: '$target');
        }
        expect(await world(), before);
      });

      test(
        'AC9b a stale selection after removal and a new invitation',
        () async {
          final bea = await active('bea@example.org', 'admin');
          final beaSession = await bench.signIn(bea, 'bea@example.org');
          final pia = await active('pia@example.org', 'operator');
          final page = await readPeoplePage(
            PeopleQuery.parse(100)!,
            (sql, parameters) => rows(sql, parameters),
          );
          final held = page.people.singleWhere(
            (x) => x.email == 'pia@example.org',
          );
          expect(held.personId, pia);
          await remove(pia, by: beaSession);
          final q = switch (await invite(
            'pia@example.org',
            'operator',
            by: beaSession,
          )) {
            PersonInvited(:final personId) => personId,
            final other => fail('not invited: $other'),
          };
          final qSession = await bench.signIn(q, 'pia@example.org');
          await bench.seedCode(q, '171717', challenge: 9);
          final before = await world();
          for (final target in [held.personId, 999999]) {
            for (final call in [
              () => changeRole(target, PersonRole.viewer),
              () => remove(target),
              () => endSessions(target),
            ]) {
              expect(await call(), refused(SessionRefusal.notFound));
            }
          }
          expect(await world(), before);
          expect(await works(qSession), isTrue);
          expect(await bench.code(q), isNotNull);
        },
      );

      test('AC10 two admins lower each other at the same time', () async {
        final bea = await active('bea@example.org', 'admin');
        final beaSession = await bench.signIn(bea, 'bea@example.org');
        final mine = Completer<void>(), theirs = Completer<void>();
        final results = await Future.wait([
          changeRole(
            bea,
            PersonRole.operator,
            probe: barrier(mine, theirs.future),
          ),
          changeRole(
            admin,
            PersonRole.operator,
            by: beaSession,
            probe: barrier(theirs, mine.future),
          ),
        ]);
        expect(results.whereType<SessionsEnded>(), hasLength(1));
        expect(
          [
            for (final r in results.whereType<SessionChangeRefused>())
              r.refusal,
          ],
          [SessionRefusal.signedOut],
        );
        expect(await activeAdmins(), 1);
        final adminWon = results.first is SessionsEnded;
        expect(await works(adminWon ? adminSession : beaSession), isTrue);
        expect(await works(adminWon ? beaSession : adminSession), isFalse);
      });

      test('AC10b an admin who loses the role mid-call', () async {
        final bea = await active('bea@example.org', 'admin');
        final beaSession = await bench.signIn(bea, 'bea@example.org');
        final vera = await active('vera@example.org', 'viewer');
        final result = await remove(
          vera,
          probe: (step) async {
            if (step != SessionChangeStep.beforeLocks) return;
            expect(
              await changeRole(admin, PersonRole.operator, by: beaSession),
              isA<SessionsEnded>(),
            );
          },
        );
        expect(result, refused(SessionRefusal.signedOut));
        expect((await personRow(vera))['state'], 'active');
      });

      test('AC10e a live session with a lower role', () async {
        final bea = await active('bea@example.org', 'admin');
        final beaSession = await bench.signIn(bea, 'bea@example.org');
        await changeRole(admin, PersonRole.operator, by: beaSession);
        final again = await bench.signIn(admin, _admin);
        expect(
          await bench.call(
            bench.lookup(),
            again.secret,
            method: 'people.invite',
          ),
          answered(AccessAnswer.forbidden),
        );
        final before = await world();
        expect(
          await invite('new@example.org', 'viewer', by: again),
          refused(SessionRefusal.forbidden),
        );
        expect(await world(), before);
      });

      group('AC10c a stolen admin session waits behind a revocation', () {
        late int bea;
        late BenchSession beaSession;

        setUp(() async {
          bea = await active('bea@example.org', 'admin');
          beaSession = await bench.signIn(bea, 'bea@example.org');
        });

        Future<List<List<Object?>>> invited() =>
            rows("SELECT id FROM person WHERE email = 'new@example.org'");

        // B's revocation of A holds the guard while A's invitation waits
        // for it; then B commits.
        Future<void> revokeWhileWaiting(
          Future<SessionChange> Function(SessionManager b) revoke,
        ) async {
          final holding = Completer<void>(), release = Completer<void>();
          final revocation = revoke(
            bench.sessions(
              probe: (step) async {
                if (step != SessionChangeStep.afterLocks) return;
                holding.complete();
                await release.future;
              },
            ),
          );
          await holding.future;
          final invitation = invite('new@example.org', 'viewer');
          await bench.waitForLockWaiter('first_admin');
          release.complete();
          expect(await revocation, isA<SessionsEnded>());
          expect(await invitation, refused(SessionRefusal.signedOut));
          expect(await invited(), isEmpty);
        }

        test('B removes A', () async {
          await revokeWhileWaiting(
            (b) => b.remove(
              adminId: bea,
              adminSessionId: beaSession.sessionId,
              targetId: admin,
            ),
          );
        });

        test("B ends A's sessions", () async {
          await revokeWhileWaiting(
            (b) => b.endPersonSessions(
              adminId: bea,
              adminSessionId: beaSession.sessionId,
              targetId: admin,
            ),
          );
        });

        // The runs with the reset come with the reset command (task 8.3).

        test("a held person row outlasts A's lock cutoff", () async {
          expect(await remove(admin, by: beaSession), isA<SessionsEnded>());
          final release = await bench.hold((other, tx) async {
            await other.db.unsafeQuery(
              'SELECT 1 FROM person WHERE id = $admin FOR UPDATE',
              transaction: tx,
            );
          });
          final transact = await bench.placesTransact(
            length: const Duration(milliseconds: 1500),
          );
          final invitation = bench
              .sessions(transact: transact)
              .invite(
                adminId: admin,
                adminSessionId: adminSession.sessionId,
                address: 'new@example.org',
                role: PersonRole.viewer,
              );
          await bench.waitForLockWaiter('FROM person WHERE id IN');
          final waiting = await rows('''
            SELECT count(*) FROM pg_locks l
            JOIN pg_stat_activity a ON a.pid = l.pid
            WHERE NOT l.granted AND a.datname = current_database()
              AND position('FROM person WHERE id IN' in a.query) > 0
          ''');
          expect(waiting.single[0], greaterThan(0));
          final result = await invitation;
          await release();
          expect(result, isA<SessionChangeUnavailable>());
          expect(await invited(), isEmpty);
        });
      });

      test('AC10d two sessions end each other', () async {
        final ana = await active(_ana, 'operator');
        final one = await bench.signIn(ana, _ana);
        final two = await bench.signIn(ana, _ana);
        final mine = Completer<void>(), theirs = Completer<void>();
        final results = await Future.wait([
          bench
              .sessions(probe: barrier(mine, theirs.future))
              .endAllOthers(personId: ana, callerSessionId: one.sessionId),
          bench
              .sessions(probe: barrier(theirs, mine.future))
              .endAllOthers(personId: ana, callerSessionId: two.sessionId),
        ]);
        expect(results.whereType<SessionsEnded>(), hasLength(1));
        expect(
          [
            for (final r in results.whereType<SessionChangeRefused>())
              r.refusal,
          ],
          [SessionRefusal.signedOut],
        );
        expect(await bench.liveSessions(ana), 1);
      });

      test('AC11 lowering another admin when others remain', () async {
        final bea = await active('bea@example.org', 'admin');
        await active('cy@example.org', 'admin');
        expect(await changeRole(bea, PersonRole.viewer), isA<SessionsEnded>());
        expect(await activeAdmins(), 2);
        expect((await personRow(bea))['role'], 'viewer');
      });

      group('the people list', () {
        // 250 people with the admin among them: 96 addresses before `a_%`,
        // the `a_%` address, `abc` and the admin, then three `dup`
        // addresses across the first page boundary (two removed) and the
        // rest after them.
        Future<List<_Seeded>> seed() async {
          final people = <(String, String?, String)>[
            for (var i = 0; i < 96; i++)
              (
                'a${'$i'.padLeft(3, '0')}@example.test',
                i < 6 ? 'Mira ${'$i'.padLeft(2, '0')}' : 'Person $i',
                'active',
              ),
            ('a_%x@example.test', 'Mirabel', 'active'),
            ('abc@example.test', null, 'invited'),
            ('dup@example.test', 'Dup', 'removed'),
            ('dup@example.test', 'Dup', 'removed'),
            ('dup@example.test', 'Dup', 'active'),
            for (var i = 0; i < 148; i++)
              (
                'm${'$i'.padLeft(3, '0')}@example.test',
                i == 7 ? 'MIRA upper' : 'Name $i',
                'invited',
              ),
          ];
          final seeded = [
            (id: admin, email: _admin, name: null as String?),
          ];
          // Inserted in reverse, so id order differs from address order.
          for (final (email, name, state) in people.reversed) {
            final [row] = await rows(
              '''
              INSERT INTO person ("email","emailKey","emailSort",
                "displayName","nameSort","role","state","invitedAt",
                "codeChallenge","codeHourCount")
              VALUES (@email, @key, convert_to(lower(@email), 'UTF8'),
                @name, convert_to(lower(coalesce(@name, '')), 'UTF8'),
                'viewer', @state, correlia_now(), 0, 0)
              RETURNING id
              ''',
              {
                'email': email,
                'key': state == 'removed' ? null : email,
                'name': name,
                'state': state,
              },
            );
            seeded.add((id: row[0]! as int, email: email, name: name));
          }
          expect(seeded, hasLength(250));
          await bench.session.db.unsafeSimpleExecute('ANALYZE person');
          return seeded;
        }

        List<int> key(String? text) => utf8.encode((text ?? '').toLowerCase());

        int compare(List<int> a, int aId, List<int> b, int bId) {
          for (var i = 0; i < a.length && i < b.length; i++) {
            if (a[i] != b[i]) return a[i] - b[i];
          }
          if (a.length != b.length) return a.length - b.length;
          return aId - bId;
        }

        List<int> ordered(
          Iterable<_Seeded> people,
          String? Function(_Seeded person) field,
        ) {
          final sorted = [...people]
            ..sort(
              (a, b) => compare(key(field(a)), a.id, key(field(b)), b.id),
            );
          return [for (final x in sorted) x.id];
        }

        Future<PeoplePageRows> page(PeopleQuery query) =>
            readPeoplePage(query, (sql, parameters) => rows(sql, parameters));

        test('AC12 paging through many people', () async {
          final seeded = await seed();
          final removedDup = seeded
              .lastWhere((x) => x.email == 'dup@example.test')
              .id;
          await rows(
            'UPDATE person SET "lastSignInAt" = correlia_now() '
            'WHERE id = @id',
            {'id': removedDup},
          );
          final pages = <PeoplePageRows>[];
          String? cursor;
          do {
            pages.add(await page(PeopleQuery.parse(100, cursor: cursor)!));
            cursor = pages.last.next;
          } while (cursor != null);
          expect([for (final p in pages) p.people.length], [100, 100, 50]);
          final listed = [for (final p in pages) ...p.people];
          expect([
            for (final x in listed) x.personId,
          ], ordered(seeded, (x) => x.email));
          expect(
            [
              for (var i = 0; i < listed.length; i++)
                if (listed[i].email == 'dup@example.test') i,
            ],
            [99, 100, 101],
          );
          final removed = listed.singleWhere((x) => x.personId == removedDup);
          expect(removed.state, 'removed');
          expect(removed.lastSignInAt, isNotNull);
          expect(
            listed.singleWhere((x) => x.email == 'abc@example.test'),
            isA<ListedPerson>()
                .having((x) => x.state, 'state', 'invited')
                .having((x) => x.lastSignInAt, 'last sign-in', isNull),
          );

          final names = await page(PeopleQuery.parse(100, namePrefix: 'mIRA')!);
          expect(
            [for (final x in names.people) x.personId],
            ordered(
              seeded.where(
                (x) => (x.name ?? '').toLowerCase().startsWith('mira'),
              ),
              (x) => x.name,
            ),
          );
          expect(names.people, hasLength(8));
          final addresses = await page(
            PeopleQuery.parse(100, addressPrefix: 'M01')!,
          );
          expect(
            [for (final x in addresses.people) x.personId],
            ordered(
              seeded.where((x) => x.email.startsWith('m01')),
              (x) => x.email,
            ),
          );
          expect(addresses.people, hasLength(10));
          final literal = await page(
            PeopleQuery.parse(100, addressPrefix: 'a_%')!,
          );
          expect(
            [for (final x in literal.people) x.email],
            [
              'a_%x@example.test',
            ],
          );
          final nobody = PeopleQuery.parse(100, addressPrefix: 'zz')!;
          expect((await page(nobody)).people, isEmpty);
          final plan = [
            for (final r in await rows(
              'EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF) ${nobody.sql}',
              nobody.parameters,
            ))
              r[0]! as String,
          ].join('\n');
          expect(plan, isNot(contains('Seq Scan')), reason: plan);
          for (final match in RegExp(
            r'(?:rows=|Rows Removed by \w+: )(\d+)',
          ).allMatches(plan)) {
            expect(int.parse(match[1]!), lessThanOrEqualTo(101), reason: plan);
          }
          expect(
            PeopleQuery.parse(100, addressPrefix: 'a', namePrefix: 'm'),
            isNull,
          );
        });

        test('AC13 bad list parameters', () async {
          final nameCursor = PeopleQuery.parse(
            1,
            namePrefix: 'x',
          )!.cursorAfter(utf8.encode('x'), 1);
          expect(
            PeopleQuery.parse(1, namePrefix: 'x', cursor: nameCursor),
            isNotNull,
          );
          for (final (limit, cursor, address, name) in [
            (0, null, null, null),
            (101, null, null, null),
            (1, 'not a cursor', null, null),
            (1, 'a.!!.1', null, null),
            (1, 'a.YQ.x', null, null),
            (1, 'a.YQ.-1', null, null),
            (1, nameCursor, null, null),
            (1, null, 'a' * 101, null),
            (1, null, null, 'n' * 101),
          ]) {
            expect(
              PeopleQuery.parse(
                limit,
                cursor: cursor,
                addressPrefix: address,
                namePrefix: name,
              ),
              isNull,
              reason: '$limit $cursor ${address?.length} ${name?.length}',
            );
          }
          expect(PeopleQuery.parse(100, addressPrefix: 'a' * 100), isNotNull);
        });
      });
    },
    testGroupTagsOverride: ['db'],
    rollbackDatabase: RollbackDatabase.disabled,
  );
}

typedef _Seeded = ({int id, String email, String? name});

const _ana = 'ana@example.org';
const _admin = 'admin@example.org';
