@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/queue_operator.dart';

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
  String method,
  int id,
  int version,
  int key, {
  String token = '',
  String? body,
}) => operatorRpc(child, method, {
  ...actionArgs(id, version, key),
  'body': ?body,
}, token: token.isEmpty ? alphaToken : token);

void main() {
  test(
    'An incident credential identifies the actor',
    () => withOperatorProcess((p) async {
      final child = await p.start(role: 'all');
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      expect(
        await _success(
          operatorRpc(child, 'acknowledge', {
            ...actionArgs(id, 1, 1),
            'actor': 'forged',
          }, token: alphaToken),
        ),
        containsPair('version', '2'),
      );
      final owner = await pg.execute(
        'SELECT owner_ref,status,version FROM incidents',
      );
      expect(owner.single.toList(), ['alpha', 'open', 2]);
      expect(await _effects(pg), [
        [2, 'acknowledged', 'alpha', operatorNow, null],
      ]);
      expect(await _count(pg, 'outbox'), 0);
    }),
  );

  test(
    'Access is denied before incident lookup',
    () => withOperatorProcess((p) async {
      final api = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final worker = await p.start(role: 'worker');
      final disabled = await p.start(enabled: false, webServer: false);
      final path = '${p.environment['TEST_GATE_PATH']}-unready';
      final gate = File(path).openSync(mode: FileMode.write);
      await gate.lock();
      try {
        final unready = await p.start(
          wait: false,
          webServer: false,
          overrides: {'CORRELIA_TEST_SUBSYSTEM_START_GATE': path},
        );
        await unready.waitForOutput(
          RegExp('test subsystem start gate: waiting'),
          timeout: null,
        );
        // Without a credential the call takes the person path: HTTP 401
        // with no body, as any signed-out person call (D19).
        for (final incident in ['$id', '99999']) {
          final missing = await operatorRpc(api, 'acknowledge', {
            ...actionArgs(id, 1, 1),
            'incidentId': incident,
          });
          expect(missing.status, 401, reason: incident);
          expect(missing.body, isEmpty, reason: incident);
        }
        for (final (server, token, second) in [
          (api, operatorToken, null),
          (api, 'bad', null),
          (api, alphaToken, bravoToken),
          (worker, alphaToken, null),
          (disabled, alphaToken, null),
          (unready, alphaToken, null),
        ]) {
          final args = actionArgs(id, 1, 1);
          final existing = operatorRpc(
            server,
            'acknowledge',
            args,
            token: token,
            secondToken: second,
          );
          await _refused(existing, 'operator_access_denied');
          await _refused(
            operatorRpc(
              server,
              'acknowledge',
              {...args, 'incidentId': '99999'},
              token: token,
              secondToken: second,
            ),
            'operator_access_denied',
          );
        }
        await _refused(
          operatorRpc(
            api,
            'status',
            {},
            endpoint: 'deadLetter',
            token: alphaToken,
          ),
          'operator_access_denied',
        );
      } finally {
        await gate.close();
      }
      expect(await _effects(pg), isEmpty);
      expect(await _count(pg, 'incident_operator_requests'), 0);
      expect(await _count(pg, 'outbox'), 0);
    }),
  );

  test(
    'Bad credential configuration fails closed',
    () => withOperatorProcess((p) async {
      const canary = 'sensitive-not-a-digest';
      final digest = '2' * 64;
      for (final (bad, mode) in [
        ('{"alpha":"$canary"}', '600'),
        ('{"alpha":"$digest"}', '644'),
        ('{"alpha":"$digest"}${' ' * 4097}', '600'),
        ('{"alpha":"$digest","alpha":"${'8' * 64}"}', '600'),
        (
          await File(
            p.environment['CORRELIA_DEAD_LETTER_CREDENTIALS_FILE']!,
          ).readAsString(),
          '600',
        ),
      ]) {
        await p.credentials(bad, mode: mode);
        final child = await p.start(wait: false);
        expect(await child.exitCode, isNot(0));
        expect(child.output, contains('incident operator'));
        expect(child.output, isNot(contains('Ready to serve')));
        expect(child.output, isNot(contains(canary)));
        expect(child.output, isNot(contains(digest)));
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
      for (final (method, token, version, owner) in [
        ('acknowledge', alphaToken, 1, 'alpha'),
        ('acknowledge', bravoToken, 2, 'bravo'),
        ('unacknowledge', bravoToken, 3, null),
      ]) {
        expect(
          await _success(
            _action(child, method, id, version, version, token: token),
          ),
          containsPair('version', '${version + 1}'),
        );
        final current = await pg.execute(
          'SELECT owner_ref,status,active_members,version FROM incidents',
        );
        expect(current.single.toList(), [owner, 'open', 0, version + 1]);
      }
      expect(await _effects(pg), [
        [2, 'acknowledged', 'alpha', operatorNow, null],
        [3, 'acknowledged', 'bravo', operatorNow, null],
        [4, 'unacknowledged', 'bravo', operatorNow, null],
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
          }, token: alphaToken),
          'invalid_input',
        );
      }
      await _refused(
        operatorRpc(child, 'link', {
          ...actionArgs(id, 1, 1),
          'relatedIncidentId': '$id',
          'relatedExpectedVersion': '1',
        }, token: alphaToken),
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
      final id = await operatorIncident(pg, state: 'closed');
      final valid = 'ø' * 2048;
      final result = await _success(
        _action(child, 'addNote', id, 1, 1, body: valid),
      );
      expect(result['noteId'], '2');
      expect(jsonEncode(result), isNot(contains(valid)));
      for (final (key, body) in [(2, ''), (3, 'a\u0000b'), (4, '${valid}x')]) {
        await _refused(
          _action(child, 'addNote', id, 2, key, body: body),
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
          token: alphaToken,
          requestBody: invalid,
        ),
        'invalid_input',
      );
      await _refused(
        operatorRpc(
          child,
          'addNote',
          actionArgs(id, 2, 6),
          token: alphaToken,
          query: {'body': 'never accepted via URL'},
        ),
        'invalid_input',
      );
      expect(
        (await pg.execute('SELECT body FROM incident_notes')).single[0],
        valid,
      );
      expect(await _effects(pg), [
        [2, 'note_added', 'alpha', operatorNow, null],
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
      final id = await operatorIncident(pg, state: 'resolved');
      for (var n = 1; n <= 3; n++) {
        await _success(
          _action(
            child,
            'addNote',
            id,
            n,
            n,
            body: 'private-$n',
            token: n == 2 ? bravoToken : alphaToken,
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
          }, token: bravoToken),
        );
        notes.addAll(
          (page['notes'] as List<Object?>).cast<Map<String, Object?>>(),
        );
        cursor = page['nextVersion'] as String?;
        expect(notes.length, lessThanOrEqualTo(3));
      } while (cursor != null);
      expect(notes.map((n) => (n['version'], n['body'], n['actor'])), [
        ('2', 'private-1', 'alpha'),
        ('3', 'private-2', 'bravo'),
        ('4', 'private-3', 'alpha'),
      ]);
      final denied = await operatorRpc(child, 'listNotes', {
        'incidentId': '$id',
      }, token: operatorToken);
      expect(denied.body, isNot(contains('private-')));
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
      final id = await operatorIncident(pg);
      await _success(
        _action(child, 'addNote', id, 1, 1, body: 'secret-canary'),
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
          token: alphaToken,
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
        webServer: false,
        overrides: {'CORRELIA_TEST_INCIDENT_RACE': 'true'},
      );
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      Future<OperatorWireReply> send(ChildServer child) =>
          _action(child, 'addNote', id, 1, 1, body: 'once');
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
        [2, 'note_added', 'alpha', operatorNow, null],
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
      final id = await operatorIncident(pg);
      final other = await operatorIncident(pg, group: 'b');
      final result = await _success(
        _action(child, 'addNote', id, 1, 1, body: 'one'),
      );
      for (final call in [
        () => _action(child, 'addNote', id, 1, 1, body: 'two'),
        () => _action(child, 'addNote', id, 2, 1, body: 'one'),
        () => _action(child, 'addNote', other, 1, 1, body: 'one'),
        () => _action(child, 'acknowledge', id, 2, 1),
      ]) {
        await _refused(call(), 'idempotency_conflict');
      }
      await _success(
        _action(child, 'addNote', id, 2, 1, body: 'two', token: bravoToken),
      );
      expect(
        await _success(_action(child, 'addNote', id, 1, 1, body: 'one')),
        result,
      );
      expect(await _count(pg, 'incident_notes'), 2);
      expect(await _effects(pg), [
        [2, 'note_added', 'alpha', operatorNow, null],
        [3, 'note_added', 'bravo', operatorNow, null],
      ]);
      expect(await _count(pg, 'outbox'), 0);
    }),
  );
}
