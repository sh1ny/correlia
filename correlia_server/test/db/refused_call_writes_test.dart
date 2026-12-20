/// MA22, MA22b and MA22c: what a refused or failed call may write.
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/src/access/access.dart';
import 'package:correlia_server/src/access/access_pools.dart';
import 'package:correlia_server/src/access/pg_places.dart';
import 'package:correlia_server/src/access/session_manager.dart';
import 'package:correlia_server/src/access/session_store.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/access/sign_in_runtime.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/incident/incident_operator_repository.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:correlia_server/src/incident/operator_input.dart';
import 'package:correlia_server/src/ingest/icinga2/stream/database.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/ingest_schema.dart';
import '../support/pg_wire_proxy.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

const _admin = 'admin@example.org';
const _vera = 'vera@example.org';
const _otto = 'otto@example.org';
const _olga = 'olga@example.org';

/// One past the touch interval: every session is due for a recorded use.
const _due = Duration(minutes: 5);

/// The state a refused or failed call may not change: everything but the
/// sessions' last use.
Future<List<String>> _world(SignInBench bench) async {
  Future<List<String>> dump(String label, String sql) async => [
    for (final row in await bench.session.db.unsafeQuery(sql))
      '$label ${row.toList().join(' ')}',
  ];
  return [
    ...await dump(
      'person',
      'SELECT id, email, "emailKey", role, state FROM person ORDER BY id',
    ),
    ...await dump(
      'session',
      'SELECT id, "endedAt", "endReason" FROM person_session ORDER BY id',
    ),
    ...await dump(
      'code',
      'SELECT "personId", challenge, "wrongTries" FROM sign_in_code '
          'ORDER BY "personId"',
    ),
    ...await dump(
      'event',
      'SELECT id, kind, "actorRef", detail FROM access_event ORDER BY id',
    ),
    ...await dump(
      'receipt',
      'SELECT actor_ref, request_id, result::text '
          'FROM incident_operator_requests ORDER BY actor_ref, request_id',
    ),
    ...await dump('ledger', 'SELECT id FROM activity ORDER BY id'),
    ...await dump(
      'note',
      'SELECT incident_id, note_version FROM incident_notes '
          'ORDER BY incident_id, note_version',
    ),
    ...await dump(
      'incident',
      'SELECT id, version, status, acknowledged_by FROM incidents ORDER BY id',
    ),
  ];
}

void main() {
  withServerpod(
    'what a refused or failed call may write',
    (builder, _) {
      late SignInBench bench;
      late IncidentHarness h;
      late int admin;
      late BenchSession adminSession;

      setUpAll(() => initializeIngestSchema(builder.build()));

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        admin = await bench.person(_admin, state: 'active', role: 'admin');
        adminSession = await bench.signIn(admin, _admin);
        h = IncidentHarness(bench.session);
        await IncidentHarness.reset(bench.session);
        addTearDown(() => IncidentHarness.reset(bench.session));
      });

      Future<int> active(String email, String role) =>
          bench.person(email, state: 'active', role: role);

      // Judges [method] for [s] after the clock moved past the touch
      // interval; returns whether its use was recorded.
      Future<bool> judgeDue(
        BenchSession s,
        String method, {
        required bool allowed,
      }) async {
        await bench.advance(_due);
        final before = (await bench.sessionRow(s.sessionId)).lastUsed;
        final outcome = await bench.call(
          bench.lookup(),
          s.secret,
          method: method,
        );
        expect(outcome, allowed ? isA<Proceed>() : isA<Refusal>());
        return (await bench.sessionRow(s.sessionId)).lastUsed != before;
      }

      Future<Object> acknowledge(
        int incident,
        String actor,
        String requestId, {
        int? version,
        Duration? Function()? elapsed,
        Future<void> Function(OperatorTransaction sql)? afterWrite,
        Duration? limit,
      }) async {
        final at = version ?? (await h.incident(incident))['version'] as int;
        try {
          return await IncidentOperatorRepository(
            bench.session,
            afterWriteForTest: afterWrite,
            elapsedForTest: elapsed,
            limitForTest: limit,
          ).mutate(
            inputs: [incident],
            actor,
            requestId,
            ['acknowledge', incident, at],
            (
              sql,
              now,
            ) async {
              final writer = IncidentWriter(
                bench.session,
                beforeQuery: sql.beforeQuery,
              );
              await writer.lockOperatorIncident(sql.tx, incident);
              await writer.acknowledge(
                sql.tx,
                incident,
                expectedVersion: at,
                actor: OperatorActor(actor),
                now: now,
              );
              return IncidentActionResult(
                incidentId: '$incident',
                version: '${at + 1}',
              );
            },
          );
        } on IncidentOperatorException catch (error) {
          return error.code;
        }
      }

      test('MA22 refusals and failures with a due use', () async {
        final vera = await active(_vera, 'viewer');
        final viewer = await bench.signIn(vera, _vera);
        final otto = await active(_otto, 'operator');
        final operator = await bench.signIn(otto, _otto);
        final gone = await bench.person(
          'gone@example.org',
          state: 'removed',
          role: 'viewer',
        );
        await h.fire('x', t: 0);
        final incident = (await h.incidentIds()).single;
        const request = '0b7e1c2d-3f4a-4b5c-8d6e-7f8091a2b3c4';
        expect(
          await acknowledge(incident, 'person:$otto', request),
          isA<IncidentActionResult>(),
        );
        final before = await _world(bench);

        // The viewer's acknowledgement is refused by its rule: no use.
        expect(
          await judgeDue(
            viewer,
            'incidentOperator.acknowledge',
            allowed: false,
          ),
          isFalse,
        );

        // The admin targets themselves and a stale person ID.
        final sessions = bench.sessions();
        expect(
          await judgeDue(adminSession, 'people.changeRole', allowed: true),
          isTrue,
        );
        expect(
          await sessions.changeRole(
            adminId: admin,
            adminSessionId: adminSession.sessionId,
            targetId: admin,
            role: PersonRole.viewer,
          ),
          isA<SessionChangeRefused>(),
        );
        expect(
          await judgeDue(adminSession, 'people.endSessions', allowed: true),
          isTrue,
        );
        expect(
          await sessions.endPersonSessions(
            adminId: admin,
            adminSessionId: adminSession.sessionId,
            targetId: admin,
          ),
          isA<SessionChangeRefused>(),
        );
        expect(
          await judgeDue(adminSession, 'people.remove', allowed: true),
          isTrue,
        );
        expect(
          await sessions.remove(
            adminId: admin,
            adminSessionId: adminSession.sessionId,
            targetId: gone,
          ),
          isA<SessionChangeRefused>(),
        );

        // The operator resends the request ID with changed inputs, sends a
        // stale version and an invalid input.
        final version = (await h.incident(incident))['version'] as int;
        for (final (label, attempt) in <(String, Future<Object> Function())>[
          (
            'changed inputs',
            () => acknowledge(
              incident,
              'person:$otto',
              request,
              version: version,
            ),
          ),
          (
            'stale version',
            () => acknowledge(
              incident,
              'person:$otto',
              '1c8f2d3e-4a5b-4c6d-9e7f-8091a2b3c4d5',
              version: version - 1,
            ),
          ),
          (
            'invalid input',
            () async {
              try {
                return operatorId('not-an-id');
              } on IncidentOperatorException catch (error) {
                return error.code;
              }
            },
          ),
        ]) {
          expect(
            await judgeDue(
              operator,
              'incidentOperator.acknowledge',
              allowed: true,
            ),
            isTrue,
            reason: label,
          );
          expect(
            await attempt(),
            switch (label) {
              'changed inputs' => 'idempotency_conflict',
              'stale version' => 'stale_version',
              _ => 'invalid_input',
            },
            reason: label,
          );
        }
        expect(await _world(bench), before);

        // The touch commits; the action is stopped after its incident
        // writes and before COMMIT, and its deadline passes.
        await h.fire('y', t: 1, labels: const {'grp': 'g2'});
        final second = (await h.incidentIds()).last;
        final beforeSecond = await _world(bench);
        expect(
          await judgeDue(
            operator,
            'incidentOperator.acknowledge',
            allowed: true,
          ),
          isTrue,
        );
        var elapsed = Duration.zero;
        var wrote = false;
        expect(
          await acknowledge(
            second,
            'person:$otto',
            '2d9f3e4f-5a6b-4c7d-8e9f-0a1b2c3d4e5f',
            limit: const Duration(seconds: 5),
            elapsed: () => elapsed,
            afterWrite: (sql) async {
              final [[by]] = await sql.query(
                'SELECT acknowledged_by FROM incidents WHERE id = @id',
                {'id': second},
              );
              wrote = by == 'person:$otto';
              elapsed = const Duration(seconds: 6);
            },
          ),
          'operator_deadline',
        );
        expect(wrote, isTrue, reason: 'the hook ran after the writes');
        expect(await _world(bench), beforeSecond);
      });

      test('MA22b accounting, upkeep and unknown commits', () async {
        // A wrong code entry is charged.
        final otto = await active(_otto, 'operator');
        await bench.seedCode(otto, '424242');
        final budget = await bench.session.db.unsafeQuery(
          'SELECT name, used FROM access_budget ORDER BY name',
        );
        expect(
          await bench.service().enterCode(_otto, '111111'),
          isA<EntryRefused>(),
        );
        expect(
          (await bench.session.db.unsafeQuery(
            'SELECT "wrongTries" FROM sign_in_code WHERE "personId" = $otto',
          )).single[0],
          1,
        );
        expect(
          [
            for (final r in await bench.session.db.unsafeQuery(
              'SELECT name, used FROM access_budget ORDER BY name',
            ))
              r.toList(),
          ],
          isNot([for (final r in budget) r.toList()]),
        );
        await bench.session.db.unsafeExecute(
          'DELETE FROM sign_in_code WHERE "personId" = $otto',
        );

        // A lookup that finds its session expired records the expiry.
        final vera = await active(_vera, 'viewer');
        final expired = await bench.signIn(vera, _vera);
        await bench.advance(sessionIdleLimit + const Duration(minutes: 1));
        expect(
          await bench.call(bench.lookup(), expired.secret),
          isA<Refusal>(),
        );
        expect((await bench.sessionRow(expired.sessionId)).reason, 'expired');
        expect(
          await bench.session.db.unsafeQuery(
            "SELECT 1 FROM access_event WHERE kind = '$sessionEndedEventKind' "
            "AND detail = 'expired' AND \"subjectSessionId\" = "
            '${expired.sessionId}',
          ),
          hasLength(1),
        );

        // A role change and an end of other sessions commit, then lose
        // their acknowledgement.
        adminSession = await bench.signIn(admin, _admin);
        final olga = await active(_olga, 'operator');
        final olgaSession = await bench.signIn(olga, _olga);
        final first = await bench.signIn(otto, _otto);
        final second = await bench.signIn(otto, _otto);
        final lowered = ArmedTransact(bench.transact(), CommitFault.applied);
        expect(
          await bench
              .sessions(
                transact: lowered.transact,
                probe: (_) async => lowered.arm(),
              )
              .changeRole(
                adminId: admin,
                adminSessionId: adminSession.sessionId,
                targetId: olga,
                role: PersonRole.viewer,
              ),
          isA<SessionChangeUnavailable>(),
        );
        expect(lowered.hits, 1);
        final others = ArmedTransact(bench.transact(), CommitFault.applied);
        others.arm();
        expect(
          await bench
              .sessions(transact: others.transact)
              .endAllOthers(personId: otto, callerSessionId: second.sessionId),
          isA<SessionChangeUnavailable>(),
        );
        expect(others.hits, 1);

        // An independent connection finds both committed.
        expect(
          (await bench.session.db.unsafeQuery(
            'SELECT role FROM person WHERE id = $olga',
          )).single[0],
          'viewer',
        );
        expect(
          (await bench.sessionRow(olgaSession.sessionId)).reason,
          endedByLoweredRoleReason,
        );
        expect(
          (await bench.sessionRow(first.sessionId)).reason,
          endedByPersonReason,
        );
        expect((await bench.sessionRow(second.sessionId)).ended, isNull);
        expect(
          [
            for (final r in await bench.session.db.unsafeQuery(
              'SELECT kind, "subjectPersonId", "subjectSessionId", detail '
              'FROM access_event WHERE kind IN '
              "('$roleChangedEventKind', '$sessionEndedEventKind') "
              "AND detail <> 'expired' ORDER BY id",
            ))
              r.toList(),
          ],
          [
            [roleChangedEventKind, olga, null, 'operator to viewer'],
            [
              sessionEndedEventKind,
              olga,
              olgaSession.sessionId,
              endedByLoweredRoleReason,
            ],
            [
              sessionEndedEventKind,
              otto,
              first.sessionId,
              endedByPersonReason,
            ],
          ],
        );
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );

  withServerpod(
    'an operator action that loses its acknowledgement',
    (builder, _) {
      late SignInBench bench;
      late IncidentHarness h;
      late PgWireProxy proxy;

      setUpAll(() => initializeIngestSchema(builder.build()));

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        h = IncidentHarness(bench.session);
        await IncidentHarness.reset(bench.session);
        addTearDown(() => IncidentHarness.reset(bench.session));
        final target = await StreamDatabaseEndpoint.resolve(
          bench.session.serverpod,
        );
        proxy = await PgWireProxy.start(target.endpoint);
        addTearDown(proxy.close);
        // The operator's actions run on Correlia's own places, through the
        // proxy, as an api process runs them (D28).
        SignInRuntime.attachPools(
          bench.session.serverpod,
          AccessPools(placeOpener(proxy.endpoint, target.sslMode)),
        );
      });

      Future<Object> acknowledge(
        int incident,
        String actor,
        String requestId,
        int version, {
        Future<void> Function(OperatorTransaction sql)? afterWrite,
      }) async {
        try {
          return await IncidentOperatorRepository(
            bench.session,
            afterWriteForTest: afterWrite,
            limitForTest: const Duration(seconds: 2),
          ).mutate(
            inputs: [incident],
            actor,
            requestId,
            ['acknowledge', incident, version],
            (
              sql,
              now,
            ) async {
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
        } on IncidentOperatorException catch (error) {
          return error.code;
        }
      }

      test('MA22c an operator action commits and loses its '
          'acknowledgement', () async {
        final otto = await bench.person(
          _otto,
          state: 'active',
          role: 'operator',
        );
        final operator = await bench.signIn(otto, _otto);
        final olga = await bench.person(
          _olga,
          state: 'active',
          role: 'operator',
        );
        await h.fire('x', t: 0);
        final incident = (await h.incidentIds()).single;
        final version = (await h.incident(incident))['version'] as int;
        const request = '3e0a4f5b-6c7d-4e8f-9a0b-1c2d3e4f5a6b';

        // The touch is due and commits.
        await bench.advance(_due);
        final touched = (await bench.sessionRow(operator.sessionId)).lastUsed;
        expect(
          await bench.call(
            bench.lookup(),
            operator.secret,
            method: 'incidentOperator.acknowledge',
          ),
          isA<Proceed>(),
        );
        expect(
          (await bench.sessionRow(operator.sessionId)).lastUsed,
          isNot(touched),
        );

        // The action's COMMIT applies; its reply is withheld past the
        // deadline, so the call answers unavailable.
        final release = Completer<void>();
        addTearDown(() {
          if (!release.isCompleted) release.complete();
        });
        expect(
          await acknowledge(
            incident,
            'person:$otto',
            request,
            version,
            afterWrite: (_) async =>
                proxy.rules.add(WithholdReply('COMMIT', release.future)),
          ),
          'operations_unavailable',
        );
        release.complete();

        Future<List<Object?>> committed() async => [
          (await h.incident(incident))['version'],
          (await h.incident(incident))['acknowledged_by'],
          for (final r in await bench.session.db.unsafeQuery(
            "SELECT actor_ref, result->>'incidentId', result->>'version' "
            'FROM incident_operator_requests '
            'ORDER BY actor_ref',
          ))
            r.toList().join(' '),
          (await bench.session.db.unsafeQuery(
            "SELECT count(*) FROM activity WHERE entity_kind = 'incident' "
            "AND entity_id = $incident AND actor_kind = 'operator'",
          )).single[0],
        ];
        final once = await committed();
        expect(once, [
          version + 1,
          'person:$otto',
          'person:$otto $incident ${version + 1}',
          1,
        ]);

        // The original request, sent as the endpoint dispatches it: the
        // call is judged first, and only a call that may proceed reaches
        // the receipt path, as the caller it judged.
        var reachedBody = 0;
        Future<Object> dispatch() async {
          switch (await bench.call(
            bench.lookup(),
            operator.secret,
            method: 'incidentOperator.acknowledge',
          )) {
            case Refusal() && final refusal:
              return refusal;
            case Proceed(caller: PersonCaller(:final personId)):
              reachedBody++;
              return acknowledge(
                incident,
                'person:$personId',
                request,
                version,
              );
            case final other:
              fail('unexpected outcome $other');
          }
        }

        // The same operator repeats it: the original receipt, nothing new.
        final repeat = await dispatch();
        expect(reachedBody, 1);
        expect(
          repeat,
          isA<IncidentActionResult>().having(
            (r) => r.version,
            'version',
            '${version + 1}',
          ),
        );
        expect(await committed(), once);

        // Another person with the same request ID and inputs is judged as
        // a new request: the version moved on.
        expect(
          await acknowledge(incident, 'person:$olga', request, version),
          'stale_version',
        );
        expect(await committed(), once);

        // Lowered to viewer, the first operator's repeat of the original
        // request is refused by its rule: it never reaches the receipt, so
        // it gets no stored result, and nothing changes.
        await bench.session.db.unsafeExecute(
          "UPDATE person SET role = 'viewer' WHERE id = $otto",
        );
        expect(
          await dispatch(),
          isA<Refusal>().having((r) => r.stage, 'stage', 'rule'),
        );
        expect(reachedBody, 1);
        expect(await committed(), once);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
