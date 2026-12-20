import 'dart:io';

import 'package:correlia_server/src/access/access_check.dart';
import 'package:correlia_server/src/access/access.dart';
import 'package:correlia_server/src/access/key_watch.dart' show Transact;
import 'package:correlia_server/src/access/people_list.dart';
import 'package:correlia_server/src/access/session_manager.dart';
import 'package:correlia_server/src/access/sign_in_address.dart';
import 'package:correlia_server/src/db/sql_tx.dart';
import 'package:correlia_server/src/console/incident_console_reader.dart';
import 'package:correlia_server/src/console/incident_read_budget.dart';
import 'package:correlia_server/src/feed/feed_cursor.dart';
import 'package:correlia_server/src/feed/feed_reader.dart';
import 'package:path/path.dart' as p;
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

const _admin = 'admin@example.org';

/// The column names of an access event; no response may carry them.
const _eventFields = ['actorRef', 'subjectPersonId', 'subjectSessionId'];

void main() {
  withServerpod(
    'the access log',
    (builder, _) {
      late SignInBench bench;
      late int admin;
      late BenchSession adminSession;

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

      // Every access event after [after], as its columns but the time.
      Future<List<List<Object?>>> events({int after = 0}) => rows(
        'SELECT kind, "actorRef", "subjectPersonId", "subjectSessionId", '
        '"eventCount", detail FROM access_event WHERE id > @after ORDER BY id',
        {'after': after},
      );

      Future<int> lastEvent() async =>
          (await rows(
                'SELECT coalesce(max(id), 0) FROM access_event',
              )).single[0]!
              as int;

      Future<int> active(String email, String role) =>
          bench.person(email, state: 'active', role: role);

      Future<SessionChange> invite(String address, String role) {
        final invitation = parseInvitation(address, role, null);
        if (invitation == null) fail('not an invitation: $address $role');
        return bench.sessions().invite(
          adminId: admin,
          adminSessionId: adminSession.sessionId,
          address: invitation.address,
          role: invitation.role,
          displayName: invitation.displayName,
        );
      }

      Future<SessionChange> changeRole(int target, PersonRole role) =>
          bench.sessions().changeRole(
            adminId: admin,
            adminSessionId: adminSession.sessionId,
            targetId: target,
            role: role,
          );

      Future<SessionChange> remove(int target, {Transact? transact}) => bench
          .sessions(transact: transact)
          .remove(
            adminId: admin,
            adminSessionId: adminSession.sessionId,
            targetId: target,
          );

      test('AC22 a removal and its sessions are recorded', () async {
        final otto = await active('otto@example.org', 'operator');
        final first = await bench.signIn(otto, 'otto@example.org');
        final second = await bench.signIn(otto, 'otto@example.org');
        await bench.seedCode(otto, '848484', challenge: 5);
        final digests = [
          for (final r in await rows(
            'SELECT "tokenDigest" FROM person_session WHERE "personId" = @id',
            {'id': otto},
          ))
            '${r[0]}',
        ];
        final before = await lastEvent();

        expect(
          await remove(otto),
          isA<SessionsEnded>().having((e) => e.ended, 'ended', [
            first.sessionId,
            second.sessionId,
          ]),
        );

        expect(await events(after: before), [
          ['person_removed', 'person:$admin', otto, null, 1, null],
          [
            'session_ended',
            'person:$admin',
            otto,
            first.sessionId,
            1,
            endedByRemovalReason,
          ],
          [
            'session_ended',
            'person:$admin',
            otto,
            second.sessionId,
            1,
            endedByRemovalReason,
          ],
        ]);
        // No record holds a code, a session token, its digest or a cookie.
        final text = [
          for (final r in await rows(
            'SELECT access_event::text FROM access_event ORDER BY id',
          ))
            r[0]! as String,
        ].join('\n');
        for (final secret in [
          '848484',
          '424242',
          first.secret,
          second.secret,
          adminSession.secret,
          ...digests,
        ]) {
          expect(text, isNot(contains(secret)));
        }
      });

      test('AC23 a refused change records nothing', () async {
        final before = await lastEvent();
        expect(
          await changeRole(admin, PersonRole.viewer),
          isA<SessionChangeRefused>().having(
            (r) => r.refusal,
            'refusal',
            SessionRefusal.ownRole,
          ),
        );
        expect(await events(after: before), isEmpty);
      });

      test('AC23b account changes stay private', () async {
        final session = builder.build();
        addTearDown(session.close);
        final vera = await active('vera@example.org', 'viewer');
        final viewer = await bench.signIn(vera, 'vera@example.org');
        expect(
          await bench.call(
            bench.lookup(),
            viewer.secret,
            method: 'alertConsole.feed',
          ),
          isA<Proceed>(),
        );
        final incidents = IncidentReadBudget(
          elapsedForTest: () => Duration.zero,
        );
        Future<T> read<T>(Future<T> Function(IncidentConsoleReader) run) =>
            incidents.run(
              session,
              (sql) => run(IncidentConsoleReader(sql, ResourceScope.all)),
            );
        final alertCursor = (await FeedReader(
          session,
          ResourceScope.all,
        ).snapshot()).cursor;
        final incidentCursor = (await read((r) => r.snapshot())).cursor;
        final lastActivity = (await rows(
          'SELECT coalesce(max(id), 0) FROM activity',
        )).single[0];

        final mira = switch (await invite('mira@example.org', 'operator')) {
          PersonInvited(:final personId) => personId,
          final other => fail('invitation: $other'),
        };
        expect(
          await changeRole(mira, PersonRole.viewer),
          isA<SessionsEnded>(),
        );
        expect(
          await changeRole(vera, PersonRole.operator),
          isA<SessionsEnded>(),
        );
        expect(await remove(mira), isA<SessionsEnded>());
        expect(
          [for (final r in await events()) r[0]],
          containsAllInOrder([
            'person_invited',
            'role_changed',
            'role_changed',
            'person_removed',
          ]),
        );

        expect(
          (await rows('SELECT coalesce(max(id), 0) FROM activity')).single[0],
          lastActivity,
        );
        final alerts = await FeedReader(
          session,
          ResourceScope.all,
        ).feed(alertCursor, 100);
        expect(alerts.entries, isEmpty);
        final changes = await read(
          (r) => r.feed(FeedCursor.parse(incidentCursor), 100),
        );
        expect(changes.entries, isEmpty);

        // The people list shows the people's own fields and nothing else.
        final page = await readPeoplePage(
          PeopleQuery.parse(10)!,
          (sql, parameters) => rows(sql, parameters),
        );
        final listed = {
          for (final person in page.people)
            person.email: (person.displayName, person.role, person.state),
        };
        expect(listed, {
          _admin: (null, 'admin', 'active'),
          'mira@example.org': (null, 'viewer', 'removed'),
          'vera@example.org': (null, 'operator', 'active'),
        });
        // No shipped protocol type carries an access-event field, so no
        // method's response can.
        for (final dir in [
          p.join('lib', 'src', 'generated'),
          p.join('..', 'correlia_client', 'lib', 'src', 'protocol'),
        ]) {
          for (final file in Directory(dir).listSync(recursive: true)) {
            if (file is! File || !file.path.endsWith('.dart')) continue;
            final source = file.readAsStringSync();
            if (file.path.endsWith(p.join('generated', 'protocol.dart')) ||
                file.path.endsWith('access_event.dart')) {
              // The server's table class is server-only; it is never sent.
              continue;
            }
            for (final field in _eventFields) {
              expect(source, isNot(contains(field)), reason: file.path);
            }
            expect(source, isNot(contains('AccessEvent')), reason: file.path);
          }
        }
        expect(
          File(
            p.join(
              '..',
              'correlia_client',
              'lib',
              'src',
              'protocol',
              'access_event.dart',
            ),
          ).existsSync(),
          isFalse,
        );

        // No server statement reads the access log.
        for (final file in Directory('lib').listSync(recursive: true)) {
          if (file is! File || !file.path.endsWith('.dart')) continue;
          expect(
            file.readAsStringSync(),
            isNot(matches(RegExp(r'(FROM|JOIN)\s+access_event\b'))),
            reason: file.path,
          );
        }
      });

      test('AC23c a rolled-back change leaves no event', () async {
        final otto = await active('otto@example.org', 'operator');
        final s = await bench.signIn(otto, 'otto@example.org');
        final before = await lastEvent();
        final person = await rows(
          'SELECT role, state, "emailKey" FROM person WHERE id = @id',
          {'id': otto},
        );
        var written = <List<Object?>>[];
        final inner = bench.transact();
        Transact failing() =>
            <T>(Future<T> Function(SqlTx tx) body) => inner<T>((tx) async {
              await body(tx);
              written = await tx.query(
                'SELECT kind FROM access_event WHERE id > @after ORDER BY id',
                {'after': before},
              );
              throw StateError('the removal fails after its events');
            });

        expect(
          await remove(otto, transact: failing()),
          isA<SessionChangeUnavailable>(),
        );
        expect(written, [
          ['person_removed'],
          ['session_ended'],
        ]);
        expect(await events(after: before), isEmpty);
        expect(
          await rows(
            'SELECT role, state, "emailKey" FROM person WHERE id = @id',
            {'id': otto},
          ),
          person,
        );
        expect(await bench.call(bench.lookup(), s.secret), isA<Proceed>());
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
