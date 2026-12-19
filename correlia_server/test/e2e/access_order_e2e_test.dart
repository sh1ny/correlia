@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';

/// A well-formed incident bearer that no credential file lists.
final _unknownBearer = base64Url
    .encode(List<int>.filled(32, 9))
    .replaceAll('=', '');

Future<int> _version(Connection pg, int incident) async =>
    (await pg.execute(
          Sql.named('SELECT version FROM incidents WHERE id=@id'),
          parameters: {'id': incident},
        )).single[0]!
        as int;

Future<List<String>> _actors(Connection pg) async => [
  for (final row in await pg.execute(
    'SELECT actor_ref FROM incident_operator_requests ORDER BY created_at, request_id',
  ))
    row[0]! as String,
];

/// Counts the rows an operator action or a read could change.
Future<Map<String, int>> _incidentRows(Connection pg) async => {
  for (final table in [
    'incidents',
    'incident_operator_requests',
    'incident_notes',
    'activity',
    'outbox',
  ])
    table: await countRows(pg, table),
};

void main() {
  test(
    'MA3b requests that fail two stages',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final origin = consoleOrigin(api);
      final replies = [
        await accessRpc(
          api,
          'signIn',
          'requestCode',
          const {},
          hostHeader: 'evil.example:${api.apiPort}',
          origin: origin,
          rawBody: '{"address": "BODYMARK',
        ),
        await accessRpc(
          api,
          'incidentOperator',
          'acknowledge',
          const {},
          origin: 'http://evil.example',
          authorization: const ['Bearer HEADERMARK!!'],
        ),
        await accessRpc(
          api,
          'signIn',
          'enterCode',
          const {},
          origin: origin,
          httpMethod: 'GET',
          query: const {'code': 'QUERYMARK'},
        ),
        await accessRpc(
          api,
          'signIn',
          'enterCode',
          const {},
          origin: origin,
          query: const {'code': 'QUERYMARK'},
          rawBody: '{"code": "BODYMARK',
        ),
        await accessRpc(api, 'signIn', 'requestCode', const {
          'address': 987654321,
        }, origin: origin),
      ];
      expect(
        [for (final reply in replies) reply.status],
        [403, 403, 405, 400, 400],
      );
      expect(
        [for (final reply in replies.take(4)) reply.body],
        everyElement(isEmpty),
      );
      expect(replies[3].stage, 'filter', reason: 'refused before decoding');
      expect(replies[4].stage, 'decode');
      expect(replies[4].body, isNot(contains('987654321')));
      expect(
        [for (final reply in replies) reply.lookup],
        everyElement('none'),
      );
      await api.waitForOutput(RegExp('access refused: filter reason=query'));
      expect(api.output, isNot(matches('BODYMARK|QUERYMARK|HEADERMARK')));
    }),
  );

  test(
    'MA3c the incident header filter across bodies, methods and credentials',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess(
        overrides: const {'CORRELIA_TEST_UNLISTED_METHODS': '1'},
      );
      final pg = await p.connect();
      await pg.execute('CREATE TABLE access_probe_marker(name text)');
      await fixOperatorClock(pg);
      final origin = consoleOrigin(api);
      final viewer = await seedPerson(pg, 'viewer');
      final operator = await seedPerson(pg, 'operator');
      final probe = await operatorIncident(pg, group: 'probe');
      final args = actionArgs(probe, 9, 90);
      const bodies = {'malformed': '{"incidentId": ', 'valid': null};
      final headers = <String, List<String>>{
        'absent': const [],
        'well-formed': ['Bearer $_unknownBearer'],
        'repeated': ['Bearer $alphaToken', 'Bearer $bravoToken'],
        'malformed': const ['Bearer not a token'],
      };

      for (final (method, viaBody) in [
        ('acknowledge', false),
        ('unlistedProbe', false),
        ('unlistedProbe', true),
      ]) {
        for (final MapEntry(key: bodyName, value: raw) in bodies.entries) {
          for (final MapEntry(key: headerName, value: header)
              in headers.entries) {
            final label =
                '$method via ${viaBody ? 'body' : 'path'}, '
                '$bodyName body, $headerName header';
            final reply = await accessRpc(
              api,
              'incidentOperator',
              viaBody ? '' : method,
              {...args, if (viaBody) 'method': method},
              origin: origin,
              authorization: header,
              rawBody: raw,
            );
            switch (headerName) {
              case 'repeated' || 'malformed':
                expect(reply.status, 400, reason: label);
                expect(
                  accessErrorCode(reply),
                  'operator_access_denied',
                  reason: label,
                );
                expect(reply.stage, 'incident-header', reason: label);
              case _ when raw != null:
                expect(reply.status, 400, reason: label);
                expect(reply.stage, 'decode', reason: label);
                expect(reply.body, isNot(contains('incidentId')));
              case _ when method == 'unlistedProbe':
                expect(reply.status, 403, reason: label);
                expect(reply.body, isEmpty, reason: label);
                expect(reply.stage, 'rule', reason: label);
              case _:
                // The listed method with a valid body: the person and machine
                // paths below judge it.
                continue;
            }
            expect(reply.lookup, 'none', reason: label);
          }
        }
      }

      // The person path: no Authorization header.
      final personIncident = await operatorIncident(pg, group: 'person');
      final before = await _version(pg, personIncident);
      final cookieName = sessionCookieName();
      final personCases = <(String, String?, int, String)>[
        ('no cookie', null, 401, 'none'),
        ('malformed cookie', '$cookieName=garbage', 401, 'none'),
        ('unknown session', '$cookieName=${unknownSecret()}', 401, 'session'),
        ('viewer', sessionCookie(viewer), 403, 'session+person'),
        ('operator', sessionCookie(operator), 200, 'session+person'),
      ];
      for (final (index, (label, cookie, status, lookup))
          in personCases.indexed) {
        final reply = await accessRpc(
          api,
          'incidentOperator',
          'acknowledge',
          actionArgs(personIncident, before, 100 + index),
          origin: origin,
          cookie: cookie,
          handle: switch (label) {
            'viewer' => viewer.handle,
            'operator' => operator.handle,
            _ => null,
          },
        );
        expect(reply.status, status, reason: label);
        expect(reply.lookup, lookup, reason: label);
        expect(reply.stage == 'method', status == 200, reason: label);
      }
      expect(await _version(pg, personIncident), before + 1);

      // The machine path: the header wins over any cookie.
      final actorsBefore = (await _actors(pg)).length;
      for (final (label, cookie) in [
        ('no cookie', null),
        ('viewer cookie', sessionCookie(viewer)),
        ('operator cookie', sessionCookie(operator)),
      ]) {
        final incident = await operatorIncident(pg, group: 'machine $label');
        final valid = await accessRpc(
          api,
          'incidentOperator',
          'acknowledge',
          actionArgs(incident, 1, 200 + label.length),
          origin: origin,
          cookie: cookie,
          bearer: alphaToken,
        );
        expect(valid.status, 200, reason: label);
        expect(valid.stage, 'method', reason: label);
        expect(valid.lookup, 'none', reason: label);
        expect(await _version(pg, incident), 2, reason: label);
        final unknown = await accessRpc(
          api,
          'incidentOperator',
          'acknowledge',
          actionArgs(incident, 2, 300 + label.length),
          origin: origin,
          cookie: cookie,
          bearer: _unknownBearer,
        );
        expect(accessErrorCode(unknown), 'operator_access_denied');
        expect(unknown.lookup, 'none', reason: label);
      }
      final machineActors = (await _actors(pg)).skip(actorsBefore).toSet();
      expect(machineActors, hasLength(1));
      expect(machineActors.single, isNot(contains('person')));
      expect(await countRows(pg, 'access_probe_marker'), 0);
    }),
  );

  test(
    'MA3 SEC-4 a viewer calls an operator action',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final viewer = await seedPerson(pg, 'viewer');
      final incident = await operatorIncident(pg);
      final before = await _incidentRows(pg);
      final replies = [
        for (final (target, serial) in [(incident, 1), (999999, 2)])
          await accessRpc(
            api,
            'incidentOperator',
            'acknowledge',
            actionArgs(target, 1, serial),
            origin: consoleOrigin(api),
            cookie: sessionCookie(viewer),
            handle: viewer.handle,
          ),
      ];
      expect([for (final reply in replies) reply.status], [403, 403]);
      expect(replies.first.body, replies.last.body);
      expect(replies.first.body, isEmpty);
      expect(await _version(pg, incident), 1);
      expect(await _incidentRows(pg), before);
    }),
  );

  test(
    'MA4 no session',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final reply = await accessRpc(
        api,
        'incidentConsole',
        'feed',
        const {'cursor': 'not a cursor', 'limit': 1},
        origin: consoleOrigin(api),
      );
      expect(reply.status, 401);
      expect(reply.body, isNot(contains('invalid_input')));
      expect(reply.stage, 'credential');
      expect(reply.lookup, 'none');
    }),
  );

  test(
    'MA4d a stale handle is judged before the role',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      final admin = await seedPerson(pg, 'admin');
      final viewer = await seedPerson(pg, 'viewer');
      final reply = await accessRpc(
        api,
        'people',
        'list',
        const {'limit': 1},
        origin: consoleOrigin(api),
        cookie: sessionCookie(viewer),
        handle: admin.handle,
      );
      expect(reply.status, 401);
      expect(reply.stage, 'rule');
      expect(reply.lookup, 'session+person');
      await api.waitForOutput(
        RegExp(r'access refused: people\.list reason=session_changed'),
      );
    }),
  );

  test(
    'MA4f a stale handle on an operator action',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final o = await seedPerson(pg, 'operator');
      final other = await seedPerson(pg, 'operator');
      final incident = await operatorIncident(pg);
      final before = await _incidentRows(pg);
      final reply = await accessRpc(
        api,
        'incidentOperator',
        'acknowledge',
        actionArgs(incident, 1, 1),
        origin: consoleOrigin(api),
        cookie: sessionCookie(other),
        handle: o.handle,
      );
      expect(reply.status, 401);
      expect(reply.stage, 'rule');
      expect(await _version(pg, incident), 1);
      expect(await _incidentRows(pg), before);
      await api.waitForOutput(
        RegExp(
          r'access refused: incidentOperator\.acknowledge '
          r'reason=session_changed',
        ),
      );
    }),
  );
}
