@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';

/// Reads `incidentConsole/<method>` over HTTP, signed in as [person] when
/// one is given, with the console's origin unless [origin] replaces it.
Future<OperatorWireReply> _read(
  ChildServer child,
  String method,
  Map<String, Object?> data, {
  SeededPerson? person,
  String host = '127.0.0.1',
  String? origin,
}) async {
  final http = HttpClient();
  try {
    final request = await http.postUrl(
      Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: child.apiPort,
        path: '/incidentConsole/$method',
      ),
    );
    request.headers
      ..host = host
      ..contentType = ContentType.json;
    request.headers.set('Origin', origin ?? consoleOrigin(child));
    if (person != null) {
      request.headers
        ..set('cookie', sessionCookie(person))
        ..set('x-serverpod-auth-mode', 'cookie')
        ..set('correlia-session', person.handle);
    }
    request.headers.set('X-Forwarded-For', '127.0.0.1');
    request.write(jsonEncode(data));
    final response = await request.close();
    return (
      status: response.statusCode,
      body: await response.transform(utf8.decoder).join(),
    );
  } finally {
    http.close(force: true);
  }
}

String? _exception(OperatorWireReply reply) => switch (jsonDecode(reply.body)) {
  {'data': {'__className__': final String className}} => className,
  _ => null,
};

void main() {
  test(
    'CF1 local reads are separate from operator access',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final viewer = await seedPerson(pg, 'viewer');
      final state = await _read(api, 'snapshot', {}, person: viewer);
      expect(state.status, 200);
      expect(jsonDecode(state.body), containsPair('openTotal', 0));
      // Without a session a read is signed out, with an empty body (D31).
      final anonymous = await _read(api, 'snapshot', {});
      expect(anonymous.status, 401);
      expect(anonymous.body, isEmpty);
      for (final (method, args) in [
        ('acknowledge', actionArgs(id, 1, 1)),
        ('listNotes', {'incidentId': '$id', 'limit': 10}),
      ]) {
        // A viewer who may read may not act: 403, with no body.
        final viewing = await accessRpc(
          api,
          'incidentOperator',
          method,
          args,
          origin: consoleOrigin(api),
          cookie: sessionCookie(viewer),
          handle: viewer.handle,
        );
        expect(viewing.status, 403, reason: method);
        expect(viewing.body, isEmpty, reason: method);
        // A bearer takes the machine path, which keeps its typed refusal.
        final machine = await operatorRpc(api, method, args, token: 'AAAA');
        expect(machine.status, isNot(200), reason: method);
        expect(operatorError(machine), 'operator_access_denied');
      }
    }),
  );

  test(
    'CF2 denied requests do not inspect incidents',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final worker = await p.startAccess(role: 'worker');
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final viewer = await seedPerson(pg, 'viewer');
      final ended = await seedPerson(pg, 'viewer');
      await pg.execute(
        Sql.named(
          'UPDATE person_session SET "endedAt"=now(), "endReason"=@r '
          'WHERE id=@id',
        ),
        parameters: {'r': 'signedOut', 'id': ended.sessionId},
      );
      final origin = consoleOrigin(api);
      // Each case and its answer (D31): signed out 401, a refused Host or
      // Origin 403, a worker 404, all with an empty body.
      final cases =
          <(String, ChildServer, SeededPerson?, String?, String?, int)>[
            ('no session', api, null, null, origin, 401),
            ('ended session', api, ended, null, origin, 401),
            ('refused origin', api, viewer, null, 'https://bad.example', 403),
            ('non-loopback Host', api, viewer, 'bad.example', origin, 403),
            ('worker', worker, viewer, null, origin, 404),
          ];
      final reads = <(String, String, Map<String, Object?>)>[
        ('incidentConsole', 'snapshot', {}),
        ('incidentConsole', 'feed', {'cursor': 'not-valid', 'limit': 10}),
        ('incidentConsole', 'members', {'incidentId': '$id'}),
        (
          'incidentConsole',
          'refresh',
          {
            'incidentId': '$id',
            'alertIds': ['not-valid'],
            'includeRelated': true,
          },
        ),
        ('alertConsole', 'snapshot', {}),
        ('alertConsole', 'feed', {'cursor': 'not-valid', 'limit': 10}),
      ];
      for (final (label, target, person, host, from, status) in cases) {
        for (final (endpoint, method, args) in reads) {
          final answers = <String>{};
          for (final forwarded in [null, '127.0.0.1', '203.0.113.9']) {
            final reason = '$label, $endpoint.$method, forwarded $forwarded';
            final reply = await accessRpc(
              target,
              endpoint,
              method,
              args,
              cookie: person == null ? null : sessionCookie(person),
              handle: person?.handle,
              origin: from,
              hostHeader: host,
              headers: {'X-Forwarded-For': ?forwarded},
            );
            expect((reply.status, reply.body), (status, ''), reason: reason);
            // The method never ran, so it read no incident, alert or feed
            // row and looked at no identifier.
            expect(reply.stage, isNot('method'), reason: reason);
            answers.add('${reply.status} ${reply.stage} ${reply.lookup}');
          }
          expect(answers, hasLength(1), reason: '$label, $endpoint.$method');
        }
      }
    }),
  );

  test(
    'CF3 sensitive fields stay inside their boundaries',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      const group = 'console-display-731';
      const note = 'private-note-263';
      const digest = 'group-digest-142';
      final id = await operatorIncident(pg, group: digest);
      await pg.execute(
        Sql.named('''
      UPDATE incidents SET display_parts='[{"selector":"labels.grp","value":"$group","truncated":false,"digest":false}]',
        crossed_seconds=opened_seconds,crossed_nanos=opened_nanos,crossed_version=1 WHERE id=@id
    '''),
        parameters: {'id': id},
      );
      await pg.execute(
        Sql.named('''
      INSERT INTO incident_notes(incident_id,note_version,actor_ref,created_at,body)
      VALUES (@id,1,'alpha',correlia_now(),@body)
    '''),
        parameters: {'id': id, 'body': note},
      );
      final before = (await pg.execute(
        'SELECT count(*) FROM outbox',
      )).single[0];
      final viewer = await seedPerson(pg, 'viewer');
      final reply = await _read(api, 'snapshot', {}, person: viewer);
      expect(reply.status, 200);
      expect(reply.body, contains(group));
      expect(
        reply.body,
        isNot(
          anyOf(
            contains(note),
            contains(digest),
            contains(alphaToken),
            contains('snapshot_id'),
          ),
        ),
      );
      expect(
        (await pg.execute('SELECT count(*) FROM outbox')).single[0],
        before,
      );
      // The response guarantees this read has returned, including its log
      // boundary. A stopped child gives the complete captured output.
      await api.stop();
      expect(
        api.output,
        isNot(anyOf(contains(group), contains(note), contains(digest))),
      );
    }),
  );

  test(
    'cf16_input_bounds_and_incident_binding',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      for (final token in [
        'xyz',
        'v1.001.0',
        'v1.18446744073709551616.0',
        'x' * 257,
      ]) {
        final reply = await _read(api, 'feed', {
          'cursor': token,
          'limit': 10,
        }, person: viewer);
        expect(reply.status, isNot(200));
        expect(_exception(reply), endsWith('InvalidCursorException'));
        expect(reply.body, isNot(anyOf(contains(token), contains('SQLSTATE'))));
      }
      await fixOperatorClock(pg);
      final visible = await operatorIncident(pg);
      final hidden = await operatorIncident(pg, group: 'hidden');
      await pg.execute(
        Sql.named('''
        UPDATE incidents SET crossed_seconds=opened_seconds,crossed_nanos=0,crossed_version=1 WHERE id=@id
      '''),
        parameters: {'id': visible},
      );
      Future<String?> error(String method, Map<String, Object?> data) async {
        final reply = await _read(api, method, data, person: viewer);
        expect(reply.status, isNot(200));
        expect(reply.body, isNot(contains('SQLSTATE')));
        return operatorError(reply);
      }

      for (final fields in <Map<String, Object?>>[
        {'incidentId': '0$visible'},
        {'incidentId': '9223372036854775808'},
        {
          'incidentId': '$visible',
          'cursor': 'm1.${visible + 1}.-.1.0.0.2.0.0.1',
        },
        {'incidentId': '$visible', 'cursor': 'm1.$visible.-.1.0.0.2.0.0.1'},
        {'incidentId': '$visible', 'cursor': 'x' * 257},
        {'incidentId': '$visible', 'limit': 201},
      ]) {
        expect(await error('members', fields), 'invalid_member_request');
      }
      expect(
        await error('refresh', {
          'incidentId': '$visible',
          'alertIds': List.generate(201, (i) => '${i + 1}'),
          'includeRelated': false,
        }),
        'invalid_member_request',
      );
      for (final id in [hidden, 9901]) {
        expect(await error('members', {'incidentId': '$id'}), 'not_found');
      }
    }),
  );
}
