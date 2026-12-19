@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';
import '../support/queue_operator.dart';

const _deadLetterList = {
  'filter': {'kind': 'raw'},
  'limit': 1,
};

Future<List<Object?>> _incident(Connection pg, int id) async =>
    (await pg.execute(
      Sql.named('SELECT owner_ref, version FROM incidents WHERE id=@id'),
      parameters: {'id': id},
    )).single.toList();

Future<List<List<Object?>>> _activity(Connection pg) async => (await pg.execute(
  "SELECT change_kind, actor_ref FROM activity WHERE entity_kind='incident' "
  'ORDER BY id',
)).map((row) => row.toList()).toList();

/// An acknowledgement of [incident] with the session of [person], sent from
/// the console origin with any raw [authorization] values.
Future<AccessReply> _personAcknowledge(
  ChildServer api,
  SeededPerson person,
  int incident, {
  List<String>? authorization,
  int serial = 1,
}) => accessRpc(
  api,
  'incidentOperator',
  'acknowledge',
  actionArgs(incident, 1, serial),
  origin: consoleOrigin(api),
  cookie: sessionCookie(person),
  handle: person.handle,
  authorization: authorization,
);

void main() {
  test(
    'MA11 machine credentials still work',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);

      final ack = await accessRpc(
        api,
        'incidentOperator',
        'acknowledge',
        actionArgs(id, 1, 1),
        bearer: alphaToken,
      );
      expect(ack.status, 200, reason: ack.body);
      expect(await _incident(pg, id), ['alpha', 2]);
      expect(await _activity(pg), [
        ['acknowledged', 'alpha'],
      ]);
      final list = await accessRpc(
        api,
        'deadLetter',
        'list',
        _deadLetterList,
        bearer: operatorToken,
      );
      expect(list.status, 200, reason: list.body);
    }),
  );

  test(
    'MA11b a bad header never falls back to the cookie',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final operator = await seedPerson(pg, 'operator');

      for (final (label, values) in [
        ('malformed', ['Bearer']),
        ('repeated', ['Bearer $alphaToken', 'Bearer $alphaToken']),
        ('unknown', ['Bearer ${'A' * 43}']),
        ('dead-letter', ['Bearer $operatorToken']),
      ]) {
        final reply = await _personAcknowledge(
          api,
          operator,
          id,
          authorization: values,
        );
        expect(reply.status, isNot(200), reason: label);
        expect(accessErrorCode(reply), 'operator_access_denied', reason: label);
      }
      expect(await _incident(pg, id), [null, 1]);
      expect(await _activity(pg), isEmpty);
      expect(await countRows(pg, 'incident_operator_requests'), 0);
    }),
  );

  test(
    'MA11c a signed-in operator without machine files',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess(
        overrides: {
          'CORRELIA_INCIDENT_OPERATOR_CREDENTIALS_FILE': '',
          'CORRELIA_DEAD_LETTER_CREDENTIALS_FILE': '',
        },
      );
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final operator = await seedPerson(pg, 'operator');

      final reply = await _personAcknowledge(api, operator, id);
      expect(reply.status, 200, reason: reply.body);
      final person = 'person:${operator.personId}';
      expect(await _incident(pg, id), [person, 2]);
      expect(await _activity(pg), [
        ['acknowledged', person],
      ]);
    }),
  );

  test(
    "MA11d a machine's own errors are not access errors",
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);

      final missing = await accessRpc(
        api,
        'incidentOperator',
        'acknowledge',
        actionArgs(999999, 1, 1),
        bearer: alphaToken,
      );
      expect(accessErrorCode(missing), 'not_found', reason: missing.body);
      final id = await operatorIncident(pg);
      final malformed = await accessRpc(
        api,
        'incidentOperator',
        'acknowledge',
        {...actionArgs(id, 1, 1), 'requestId': 'not a request id'},
        bearer: alphaToken,
      );
      expect(
        accessErrorCode(malformed),
        'invalid_input',
        reason: malformed.body,
      );
      expect(await _incident(pg, id), [null, 1]);
    }),
  );

  test(
    'MA12 a person cannot use the dead-letter methods',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final admin = await seedPerson(pg, 'admin');

      final person = await accessRpc(
        api,
        'deadLetter',
        'list',
        _deadLetterList,
        origin: consoleOrigin(api),
        cookie: sessionCookie(admin),
        handle: admin.handle,
      );
      final machine = await accessRpc(
        api,
        'deadLetter',
        'list',
        _deadLetterList,
        bearer: alphaToken,
      );
      for (final (label, reply) in [('admin', person), ('machine', machine)]) {
        expect(reply.status, isNot(200), reason: label);
        expect(accessErrorCode(reply), 'operator_access_denied', reason: label);
        expect(reply.stage, isNot('method'), reason: label);
      }
    }),
  );
}
