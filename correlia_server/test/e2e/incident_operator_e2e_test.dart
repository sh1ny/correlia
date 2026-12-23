@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';

import 'package:correlia_client/correlia_client.dart' show PersonRole;
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/denied_callers.dart';
import '../support/incident_operator_process.dart';
import '../support/retired_operators.dart';
import '../support/test_people.dart';

Future<Map<String, Object?>> _success(Future<OperatorWireReply> call) async {
  final response = await call;
  expect(response.status, 200, reason: response.body);
  return jsonDecode(response.body) as Map<String, Object?>;
}

Future<void> _refused(Future<OperatorWireReply> call, String code) async {
  final response = await call;
  expect(response.status, isNot(200), reason: response.body);
  expect(operatorError(response), code);
}

Future<List<List<Object?>>> _effects(Connection pg) async =>
    (await pg.execute('''
  SELECT entity_version,change_kind,actor_ref,occurred_at,related_incident_id
  FROM activity WHERE entity_kind='incident' ORDER BY id
''')).map((row) => row.toList()).toList();

Future<int> _count(Connection pg, String table) async =>
    (await pg.execute('SELECT count(*) FROM $table')).single[0] as int;

Future<void> _receiptWait(
  Connection pg,
  Future<OperatorWireReply> duplicate,
) async {
  var returned = false;
  duplicate
      .then<void>(
        (_) => returned = true,
        onError: (Object _) => returned = true,
      )
      .ignore();
  while (!returned) {
    final waiting = (await pg.execute('''
      SELECT EXISTS (
        SELECT 1 FROM pg_stat_activity w
        JOIN pg_stat_activity b ON w.datname=b.datname
        WHERE w.datname=current_database() AND w.pid<>pg_backend_pid()
          AND w.query LIKE '%INSERT INTO incident_operator_requests%'
          AND b.query LIKE '%UPDATE incident_operator_requests SET result%'
          AND b.pid=ANY(pg_blocking_pids(w.pid))
      )
    ''')).single[0];
    if (waiting == true) return;
  }
  fail('The duplicate completed before PostgreSQL reported its receipt lock');
}

Future<OperatorWireReply> _action(
  ChildServer child,
  TestPerson person,
  String method,
  int id,
  int version,
  int key, {
  String? body,
}) => operatorRpc(child, method, {
  ...actionArgs(id, version, key),
  'body': ?body,
}, token: person.token);

/// All eight calls on [id], each with an action key of its own.
List<(String, Map<String, Object?>)> _calls(int id, int other, int alert) => [
  ('acknowledge', actionArgs(id, 1, 11)),
  ('unacknowledge', actionArgs(id, 1, 12)),
  ('close', actionArgs(id, 1, 13)),
  ('addNote', {...actionArgs(id, 1, 14), 'body': 'refused-note'}),
  (
    'merge',
    {
      ...actionArgs(id, 1, 15),
      'targetIncidentId': '$other',
      'targetExpectedVersion': '1',
    },
  ),
  (
    'link',
    {
      ...actionArgs(id, 1, 16),
      'relatedIncidentId': '$other',
      'relatedExpectedVersion': '1',
    },
  ),
  ('split', {...actionArgs(id, 1, 17), 'alertId': '$alert'}),
  ('listNotes', {'incidentId': '$id'}),
];

/// Everything an operator call can write.
Future<List<String>> _state(Connection pg) async => [
  for (final table in [
    'incidents',
    'incident_alerts',
    'incident_notes',
    'incident_links',
    'incident_operator_requests',
    'activity',
    'outbox',
  ])
    '${await pg.execute('SELECT t::text FROM $table t ORDER BY 1')}',
];

void main() {
  test(
    'The person takes responsibility',
    () => withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final operator = await p.join(child, 'alpha');
      final admin = await p.join(child, 'bravo', PersonRole.admin);
      final id = await operatorIncident(pg);
      final target = await operatorIncident(pg, group: 'b');
      final alert = await operatorMember(pg, id, 'one');
      await operatorMember(pg, id, 'two');
      for (final (person, method, args) in [
        (operator, 'acknowledge', actionArgs(id, 1, 1)),
        (admin, 'addNote', {...actionArgs(id, 2, 2), 'body': 'on it'}),
        (operator, 'unacknowledge', actionArgs(id, 3, 3)),
        (admin, 'acknowledge', actionArgs(id, 4, 4)),
        (operator, 'split', {...actionArgs(id, 5, 5), 'alertId': '$alert'}),
        (
          admin,
          'link',
          {
            ...actionArgs(id, 6, 6),
            'relatedIncidentId': '$target',
            'relatedExpectedVersion': '1',
          },
        ),
        (
          operator,
          'merge',
          {
            ...actionArgs(id, 7, 7),
            'targetIncidentId': '$target',
            'targetExpectedVersion': '2',
          },
        ),
        (admin, 'close', actionArgs(target, 3, 8)),
      ]) {
        await _success(
          operatorRpc(
            child,
            method,
            {
              ...args,
              'actor': 'forged',
              'actorRef': 'forged',
              'role': 'admin',
            },
            token: person.token,
            headers: {'x-actor': 'forged'},
          ),
        );
      }
      final page = await _success(
        operatorRpc(child, 'listNotes', {
          'incidentId': '$id',
          'actor': 'forged',
        }, token: operator.token),
      );
      expect(page['notes'], [containsPair('actor', admin.actor)]);
      final incidents = await pg.execute(
        'SELECT owner_ref,acknowledged_by,closed_by,status FROM incidents ORDER BY id',
      );
      expect(incidents.map((row) => row.toList()), [
        [admin.actor, admin.actor, operator.actor, 'closed'],
        [null, null, admin.actor, 'closed'],
        [null, null, null, 'open'],
      ]);
      final activity = await pg.execute(
        'SELECT change_kind,actor_kind,actor_ref FROM activity '
        "WHERE entity_kind='incident' AND actor_kind<>'pipeline' ORDER BY id",
      );
      expect(activity.map((row) => row.toList()), [
        ['acknowledged', 'operator', operator.actor],
        ['note_added', 'operator', admin.actor],
        ['unacknowledged', 'operator', operator.actor],
        ['acknowledged', 'operator', admin.actor],
        ['split_out', 'operator', operator.actor],
        ['split_opened', 'operator', operator.actor],
        ['linked', 'operator', admin.actor],
        ['linked', 'operator', admin.actor],
        ['merged_out', 'operator', operator.actor],
        ['merged_in', 'operator', operator.actor],
        ['closed', 'operator', admin.actor],
      ]);
      final receipts = await pg.execute(
        'SELECT actor_ref FROM incident_operator_requests ORDER BY request_id',
      );
      expect(receipts.map((row) => row[0]), [
        for (var i = 0; i < 4; i++) ...[operator.actor, admin.actor],
      ]);
      final stored = '${await _state(pg)}';
      expect(stored, isNot(contains('forged')));
      expect(stored, isNot(contains('@example.test')));
    }),
  );

  test(
    'Denial precedes lookup',
    () => withOperatorProcess((p) async {
      final retired = await retiredOperatorFiles(
        '${p.environment['TEST_GATE_PATH']}-old',
      );
      final api = await p.start(overrides: retired);
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final other = await operatorIncident(pg, group: 'b');
      final alert = await operatorMember(pg, id, 'one');
      await operatorMember(pg, id, 'two');
      await pg.execute(
        'INSERT INTO incident_notes(incident_id,note_version,actor_ref,created_at,body) '
        "VALUES ($id,1,'alpha',correlia_now(),'private-note')",
      );
      final before = await _state(pg);
      final unknown = _calls(99999, 88888, 77777);
      await forEachDeniedCaller(p, api, retired, (who, call) async {
        for (final (index, (method, args)) in _calls(
          id,
          other,
          alert,
        ).indexed) {
          final reply = await call('incidentOperator', method, args);
          expect(
            await call('incidentOperator', method, unknown[index].$2),
            reply,
            reason: '$who $method',
          );
          expect(reply.body, isNot(contains('-note')));
        }
      });
      expect(await _state(pg), before);
    }),
  );

  test(
    'A retry needs current authority',
    () => withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final person = await p.join(child, 'alpha');
      final admin = await p.admin(child);
      final id = await operatorIncident(pg);
      Future<OperatorWireReply> retry() =>
          _action(child, person, 'addNote', id, 1, 1, body: 'private-note');
      final saved = await _success(retry());
      final before = await _state(pg);

      await admin.changeRole('alpha@example.test', PersonRole.viewer);
      for (final call in [
        retry,
        () => operatorRpc(child, 'listNotes', {
          'incidentId': '$id',
        }, token: person.token),
        () => _action(child, person, 'acknowledge', id, 2, 2),
      ]) {
        final reply = await call();
        expect(operatorError(reply), 'operator_access_denied');
        expect(reply.body, isNot(contains('private-note')));
        expect(reply.body, isNot(contains('noteId')));
      }
      expect(await _state(pg), before);

      await admin.changeRole(
        'alpha@example.test',
        PersonRole.incidentOperator,
      );
      expect(await _success(retry()), saved);
      expect(await _state(pg), before);
    }),
  );

  test(
    'People and machines never share receipts',
    () => withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final joined = await p.join(child, 'alpha');
      final bravo = await p.join(child, 'bravo');
      // A machine could be called exactly like a person's ID.
      const machine = 'ab12cd34-0825-4141-9c44-0123456789ab';
      await pg.execute(
        Sql.named('UPDATE person SET id=@machine::uuid WHERE id=@id::uuid'),
        parameters: {'machine': machine, 'id': '${joined.id}'},
      );
      final id = await operatorIncident(pg);
      Future<OperatorWireReply> note(TestPerson person, int version) =>
          _action(child, person, 'addNote', id, version, 1, body: 'from then');
      // What a machine's call stored, with the name it had.
      await _success(note(joined, 1));
      for (final (table, column) in [
        ('incident_notes', 'actor_ref'),
        ('incident_operator_requests', 'actor_ref'),
        ('activity', 'actor_ref'),
        ('incidents', 'owner_ref'),
        ('incidents', 'acknowledged_by'),
      ]) {
        await pg.execute("UPDATE $table SET $column='$machine'");
      }
      final before = await _state(pg);

      for (final person in [joined, bravo]) {
        await _refused(note(person, 1), 'stale_version');
      }
      expect(await _state(pg), before);

      final result = await _success(note(joined, 2));
      final again = (
        token: await p.signIn(child, 'alpha@example.test'),
        id: joined.id,
      );
      expect(await _success(note(again, 2)), result);
      await _refused(note(bravo, 2), 'stale_version');
      expect(
        (await pg.execute('SELECT owner_ref FROM incidents')).single[0],
        machine,
      );
      for (final table in [
        'incident_notes',
        'incident_operator_requests',
        'activity',
      ]) {
        final actors = await pg.execute(
          'SELECT actor_ref FROM $table ORDER BY actor_ref',
        );
        expect(
          actors.map((row) => row[0]),
          [machine, 'person:$machine'],
          reason: table,
        );
      }
    }),
  );

  test(
    'Another operator claims ownership',
    () => withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final alpha = await p.join(child, 'alpha');
      final bravo = await p.join(child, 'bravo');
      for (final (method, person, version, owner) in [
        ('acknowledge', alpha, 1, alpha.actor),
        ('acknowledge', bravo, 2, bravo.actor),
        ('unacknowledge', bravo, 3, null),
      ]) {
        expect(
          await _success(
            _action(child, person, method, id, version, version),
          ),
          containsPair('version', '${version + 1}'),
        );
        final current = await pg.execute(
          'SELECT owner_ref,status,active_members,version FROM incidents',
        );
        expect(current.single.toList(), [owner, 'open', 0, version + 1]);
      }
      expect(await _effects(pg), [
        [2, 'acknowledged', alpha.actor, operatorNow, null],
        [3, 'acknowledged', bravo.actor, operatorNow, null],
        [4, 'unacknowledged', bravo.actor, operatorNow, null],
      ]);
      expect(await _count(pg, 'outbox'), 0);
    }),
  );

  test(
    'Invalid action parameters are refused',
    () => withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final alpha = await p.join(child, 'alpha');
      final id = await operatorIncident(pg);
      for (final patch in [
        {'incidentId': '01'},
        {'incidentId': '9223372036854775808'},
        {'incidentId': '-1'},
        {'expectedVersion': '0'},
        {'expectedVersion': '1\n'},
        {'requestId': 'bad'},
        {'requestId': '00000000-0000-0000-0000-000000000000'},
      ]) {
        await _refused(
          operatorRpc(child, 'acknowledge', {
            ...actionArgs(id, 1, 1),
            ...patch,
          }, token: alpha.token),
          'invalid_input',
        );
      }
      await _refused(
        operatorRpc(child, 'link', {
          ...actionArgs(id, 1, 1),
          'relatedIncidentId': '$id',
          'relatedExpectedVersion': '1',
        }, token: alpha.token),
        'invalid_input',
      );
      expect(await _effects(pg), isEmpty);
      expect(await _count(pg, 'incident_operator_requests'), 0);
      expect(await _count(pg, 'outbox'), 0);
    }),
  );

  test(
    'Exact byte bound and invalid text',
    () => withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final alpha = await p.join(child, 'alpha');
      final id = await operatorIncident(pg, state: 'closed');
      final valid = 'ø' * 2048;
      final result = await _success(
        _action(child, alpha, 'addNote', id, 1, 1, body: valid),
      );
      expect(result['noteId'], '2');
      expect(jsonEncode(result), isNot(contains(valid)));
      for (final (key, body) in [(2, ''), (3, 'a\u0000b'), (4, '${valid}x')]) {
        await _refused(
          _action(child, alpha, 'addNote', id, 2, key, body: body),
          'invalid_input',
        );
      }
      final invalid = jsonEncode({
        ...actionArgs(id, 2, 5),
        'body': 'invalid-surrogate',
      }).replaceFirst('invalid-surrogate', r'\ud800');
      await _refused(
        operatorRpc(
          child,
          'addNote',
          {},
          token: alpha.token,
          requestBody: invalid,
        ),
        'invalid_input',
      );
      await _refused(
        operatorRpc(
          child,
          'addNote',
          actionArgs(id, 2, 6),
          token: alpha.token,
          query: {'body': 'never accepted via URL'},
        ),
        'invalid_input',
      );
      expect(
        (await pg.execute('SELECT body FROM incident_notes')).single[0],
        valid,
      );
      expect(await _effects(pg), [
        [2, 'note_added', alpha.actor, operatorNow, null],
      ]);
      expect(await _count(pg, 'incident_operator_requests'), 1);
      expect(await _count(pg, 'outbox'), 0);
    }),
  );

  test(
    'Note paging and denied reads',
    () => withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final alpha = await p.join(child, 'alpha');
      final bravo = await p.join(child, 'bravo');
      final viewer = await p.join(child, 'viewer', PersonRole.viewer);
      final id = await operatorIncident(pg, state: 'resolved');
      for (var n = 1; n <= 3; n++) {
        await _success(
          _action(
            child,
            n == 2 ? bravo : alpha,
            'addNote',
            id,
            n,
            n,
            body: 'private-$n',
          ),
        );
      }
      final notes = <Map<String, Object?>>[];
      String? cursor;
      do {
        final page = await _success(
          operatorRpc(child, 'listNotes', {
            'incidentId': '$id',
            'limit': 1,
            'afterVersion': ?cursor,
          }, token: bravo.token),
        );
        notes.addAll(
          (page['notes'] as List<Object?>).cast<Map<String, Object?>>(),
        );
        cursor = page['nextVersion'] as String?;
        expect(notes.length, lessThanOrEqualTo(3));
      } while (cursor != null);
      expect(notes.map((n) => (n['version'], n['body'], n['actor'])), [
        ('2', 'private-1', alpha.actor),
        ('3', 'private-2', bravo.actor),
        ('4', 'private-3', alpha.actor),
      ]);
      final denied = await operatorRpc(child, 'listNotes', {
        'incidentId': '$id',
      }, token: viewer.token);
      expect(denied.body, isNot(contains('private-')));
      expect(denied.body, isNot(contains('person:')));
      expect(operatorError(denied), 'operator_access_denied');
      final logs = (await pg.execute('''
      SELECT row_to_json(s)::text FROM serverpod_session_log s
      UNION ALL SELECT row_to_json(l)::text FROM serverpod_log l
      UNION ALL SELECT row_to_json(q)::text FROM serverpod_query_log q
    ''')).map((row) => row[0]).join('\n');
      expect('$logs\n${child.output}', isNot(contains('private-')));
      expect(await _count(pg, 'outbox'), 0);
    }),
  );

  test(
    'Invalid note list parameters do not expose notes',
    () => withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final alpha = await p.join(child, 'alpha');
      final id = await operatorIncident(pg);
      await _success(
        _action(child, alpha, 'addNote', id, 1, 1, body: 'secret-canary'),
      );
      for (final (args, code) in [
        ({'incidentId': '$id', 'limit': 0}, 'invalid_input'),
        ({'incidentId': '$id', 'limit': 101}, 'invalid_input'),
        ({'incidentId': '$id', 'afterVersion': '01'}, 'invalid_input'),
        ({'incidentId': '99999'}, 'not_found'),
      ]) {
        final result = await operatorRpc(
          child,
          'listNotes',
          args,
          token: alpha.token,
        );
        expect(operatorError(result), code);
        expect(result.body, isNot(contains('secret-canary')));
        expect(jsonDecode(result.body), isNot(contains('notes')));
      }
    }),
  );

  test(
    'Concurrent use of the same key',
    () => withOperatorProcess((p) async {
      final gate = '${p.environment['TEST_GATE_PATH']}-same-key';
      final first = await p.start(
        overrides: {
          'CORRELIA_TEST_INCIDENT_AFTER_WRITE_GATE': gate,
          'CORRELIA_TEST_INCIDENT_RACE': 'true',
        },
      );
      final second = await p.start(
        overrides: {'CORRELIA_TEST_INCIDENT_RACE': 'true'},
      );
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final alpha = await p.join(second, 'alpha');
      final id = await operatorIncident(pg);
      Future<OperatorWireReply> send(ChildServer child) =>
          _action(child, alpha, 'addNote', id, 1, 1, body: 'once');
      final writing = send(first);
      late final Future<OperatorWireReply> overlapping;
      try {
        await waitForOperatorWrite(gate, writing);
        overlapping = send(second);
        final observed = _receiptWait(pg, overlapping);
        await observed.timeout(const Duration(minutes: 2));
      } finally {
        await signalOperatorGate(gate, 'continue');
      }
      final one = await _success(writing);
      expect(await _success(overlapping), one);
      expect(await _count(pg, 'incident_notes'), 1);
      expect(await _count(pg, 'incident_operator_requests'), 1);
      expect(await _effects(pg), [
        [2, 'note_added', alpha.actor, operatorNow, null],
      ]);
      expect(await _count(pg, 'outbox'), 0);
    }),
  );

  test(
    'Reusing a committed key with different inputs',
    () => withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final alpha = await p.join(child, 'alpha');
      final bravo = await p.join(child, 'bravo');
      final id = await operatorIncident(pg);
      final other = await operatorIncident(pg, group: 'b');
      final result = await _success(
        _action(child, alpha, 'addNote', id, 1, 1, body: 'one'),
      );
      for (final call in [
        () => _action(child, alpha, 'addNote', id, 1, 1, body: 'two'),
        () => _action(child, alpha, 'addNote', id, 2, 1, body: 'one'),
        () => _action(child, alpha, 'addNote', other, 1, 1, body: 'one'),
        () => _action(child, alpha, 'acknowledge', id, 2, 1),
      ]) {
        await _refused(call(), 'idempotency_conflict');
      }
      await _success(
        _action(child, bravo, 'addNote', id, 2, 1, body: 'two'),
      );
      expect(
        await _success(_action(child, alpha, 'addNote', id, 1, 1, body: 'one')),
        result,
      );
      expect(await _count(pg, 'incident_notes'), 2);
      expect(await _effects(pg), [
        [2, 'note_added', alpha.actor, operatorNow, null],
        [3, 'note_added', bravo.actor, operatorNow, null],
      ]);
      expect(await _count(pg, 'outbox'), 0);
    }),
  );
}
