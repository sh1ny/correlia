@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/readable_feed.dart';
import '../support/retired_operators.dart';
import '../support/test_people.dart';

Future<OperatorWireReply> _read(
  ChildServer child,
  String method,
  Map<String, Object?> data, {
  required String? token,
  String host = '127.0.0.1',
  String origin = 'http://localhost:9000',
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
    request.headers.set('Origin', origin);
    request.headers.set('X-Forwarded-For', '127.0.0.1');
    if (token != null) request.headers.set('Authorization', 'Bearer $token');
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

/// Lists [incident] in the console, owned by the stored [owner].
Future<void> _list(Connection pg, int incident, {String? owner}) => pg.execute(
  Sql.named('''
    UPDATE incidents SET crossed_seconds=opened_seconds,crossed_nanos=opened_nanos,
      crossed_version=1,owner_ref=@owner WHERE id=@id
  '''),
  parameters: {'id': incident, 'owner': owner},
);

void main() {
  test(
    'Incident readers see the people who acted',
    () => withOperatorProcess((p) async {
      final api = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      await _list(pg, id);
      final operator = await p.join(api, 'operator');
      final viewer = await p.reader(api);
      final cursor = (await viewer.alertConsole.snapshot()).cursor;
      final reply = await operatorRpc(
        api,
        'acknowledge',
        actionArgs(id, 1, 1),
        token: operator.token,
      );
      expect(reply.status, HttpStatus.ok, reason: reply.body);
      await readableFeed(viewer, cursor);
      final snapshot = await viewer.incidentConsole.snapshot();
      final page = await viewer.incidentConsole.feed(cursor, 100);
      for (final row in [
        snapshot.rows.single,
        page.window.rows.single,
        page.updates.single,
      ]) {
        expect(
          (row.owner, row.ownerRemoved),
          ('operator@example.test', false),
        );
      }
      final entry = page.entries.single;
      expect(entry.kind, 'acknowledged');
      expect(
        jsonEncode(entry),
        isNot(anyOf(contains('operator@'), contains('${operator.id}'))),
      );
      final stored = await pg.execute('SELECT owner_ref FROM incidents');
      expect(stored.single.single, operator.actor);
    }),
  );

  test(
    'cf1_local_reads_are_separate_from_operator_access',
    () => withOperatorProcess((p) async {
      final api = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final (:token, id: _) = await p.join(api, 'reader', PersonRole.viewer);
      final state = await _read(api, 'snapshot', {}, token: token);
      expect(state.status, 200);
      expect(jsonDecode(state.body), containsPair('openTotal', 0));
      for (final (method, args) in [
        ('acknowledge', actionArgs(id, 1, 1)),
        ('listNotes', {'incidentId': '$id', 'limit': 10}),
      ]) {
        final reply = await operatorRpc(api, method, args, token: token);
        expect(reply.status, isNot(HttpStatus.ok));
        expect(operatorError(reply), 'operator_access_denied');
        expect(reply.body, isNot(contains('version')));
      }
      final incident = await pg.execute('SELECT version FROM incidents');
      expect(incident.single[0], 1);
    }),
  );

  test(
    'cf2_denied_requests_do_not_inspect_incidents',
    () => withOperatorProcess((p) async {
      final api = await p.start();
      final viewer = await p.join(api, 'reader', PersonRole.viewer);
      final removed = await p.join(api, 'removed', PersonRole.viewer);
      await (await p.admin(api)).remove('removed@example.test');
      final pg = await p.connect();
      await _list(pg, await operatorIncident(pg), owner: removed.actor);
      final worker = await p.start(role: 'worker');
      for (final (target, host, origin, token, admitted) in [
        (api, 'bad.example', 'http://localhost', viewer.token, true),
        (api, 'localhost', 'https://bad.example', viewer.token, true),
        (worker, 'localhost', 'http://localhost', viewer.token, true),
        (api, 'localhost', 'http://localhost', null, false),
        (api, 'localhost', 'http://localhost', removed.token, false),
      ]) {
        for (final (method, args) in <(String, Map<String, Object?>)>[
          ('snapshot', {}),
          ('feed', {'cursor': 'not-valid', 'limit': 10}),
          ('feed', {'cursor': 'v1.0.0', 'limit': 10}),
          ('members', {'incidentId': 'not-valid'}),
          (
            'refresh',
            {
              'incidentId': 'not-valid',
              'alertIds': ['not-valid'],
              'includeRelated': true,
            },
          ),
        ]) {
          final reply = await _read(
            target,
            method,
            args,
            token: token,
            host: host,
            origin: origin,
          );
          final reason =
              '$method at ${target.apiPort}, Host $host, Origin $origin';
          if (admitted) {
            expect(reply.status, isNot(200), reason: reason);
            expect(
              _exception(reply),
              endsWith('ConsoleAccessDeniedException'),
              reason: reason,
            );
          } else {
            expect(reply.status, HttpStatus.unauthorized, reason: reason);
          }
          expect(
            reply.body,
            isNot(
              anyOf(
                contains('not-valid'),
                contains('removed@example.test'),
                contains('ownerRemoved'),
              ),
            ),
            reason: reason,
          );
        }
      }
    }),
  );

  test(
    'cf3_sensitive_fields_stay_inside_their_boundaries',
    () => withOperatorProcess((p) async {
      final api = await p.start();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      const group = 'console-display-731';
      const note = 'private-note-263';
      const digest = 'group-digest-142';
      const address = 'departed-owner-841@example.test';
      final person = await pg.execute("""
        INSERT INTO person("authUserId",email,role,active)
        VALUES (gen_random_uuid(),'$address','viewer',false) RETURNING id::text
      """);
      final id = await operatorIncident(pg, group: digest);
      await pg.execute(
        Sql.named('''
      UPDATE incidents SET display_parts='[{"selector":"labels.grp","value":"$group","truncated":false,"digest":false}]',
        crossed_seconds=opened_seconds,crossed_nanos=opened_nanos,crossed_version=1,
        owner_ref=@owner WHERE id=@id
    '''),
        parameters: {'id': id, 'owner': 'person:${person.single.single}'},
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
      final (:token, id: _) = await p.join(api, 'reader', PersonRole.viewer);
      final reply = await _read(api, 'snapshot', {}, token: token);
      expect(reply.status, 200);
      expect(reply.body, contains(group));
      expect(
        reply.body,
        allOf(contains('"owner":"$address"'), contains('"ownerRemoved":true')),
      );
      expect(
        reply.body,
        isNot(
          anyOf(
            contains(note),
            contains(digest),
            contains(retiredIncidentToken),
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
        isNot(
          anyOf(
            contains(group),
            contains(note),
            contains(digest),
            contains(address),
          ),
        ),
      );
      expect(api.output, contains('Run mode: test'));
      expect(await recordedCalls(pg), isNot(contains(address)));
    }),
  );

  test(
    'cf16_input_bounds_and_incident_binding',
    () => withOperatorProcess((p) async {
      final api = await p.start();
      final (:token, id: _) = await p.join(api, 'reader', PersonRole.viewer);
      for (final cursor in [
        'xyz',
        'v1.001.0',
        'v1.18446744073709551616.0',
        'x' * 257,
      ]) {
        final reply = await _read(api, 'feed', {
          'cursor': cursor,
          'limit': 10,
        }, token: token);
        expect(reply.status, isNot(200));
        expect(_exception(reply), endsWith('InvalidCursorException'));
        expect(
          reply.body,
          isNot(anyOf(contains(cursor), contains('SQLSTATE'))),
        );
      }
      final pg = await p.connect();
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
        final reply = await _read(api, method, data, token: token);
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
