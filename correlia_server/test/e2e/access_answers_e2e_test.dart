@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';
import '../support/queue_operator.dart';

/// Opens the wake-up stream as [person], with the session's own handle.
Future<StreamOpen> _wakeUps(ChildServer child, SeededPerson? person) =>
    openAccessStream(
      child,
      'alertConsole',
      'wakeUps',
      {'expectedSession': person?.handle ?? unknownHandle},
      cookie: person == null ? null : sessionCookie(person),
      origin: consoleOrigin(child),
    );

Matcher _refused(AccessRefusedReason reason) =>
    isA<AccessRefused>().having((e) => e.reason, 'reason', reason);

void main() {
  test(
    "MA18 each transport's refusal",
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      final admin = await seedPerson(pg, 'admin');
      final origin = consoleOrigin(api);

      final list = await accessRpc(
        api,
        'people',
        'list',
        const {'limit': 1},
        origin: origin,
        cookie: sessionCookie(viewer),
        handle: viewer.handle,
      );
      expect(list.status, 403);
      expect(list.body, isEmpty);

      final anonymous = await _wakeUps(api, null);
      expect(
        anonymous.response,
        OpenMethodStreamResponseType.authenticationFailed,
      );
      await anonymous.close();

      final open = await _wakeUps(api, viewer);
      try {
        expect(open.response, OpenMethodStreamResponseType.success);
        final ended = streamEnd(open);
        final end = await accessRpc(
          api,
          'people',
          'endSessions',
          {'personId': viewer.personId},
          origin: origin,
          cookie: sessionCookie(admin),
          handle: admin.handle,
        );
        expect(end.status, 200);
        expect(await ended, _refused(AccessRefusedReason.signedOut));
      } finally {
        await open.close();
      }
    }),
  );

  test(
    'MA18b a rule that stops allowing an open stream',
    () => withOperatorProcess((p) async {
      final rules = File('${p.environment['TEST_GATE_PATH']}-rules');
      await rules.writeAsString('');
      final api = await p.startAccess(
        overrides: {'CORRELIA_TEST_ACCESS_RULES': rules.path},
      );
      final pg = await p.connect();
      final operator = await seedPerson(pg, 'operator');
      final open = await _wakeUps(api, operator);
      try {
        expect(open.response, OpenMethodStreamResponseType.success);
        final ended = streamEnd(open);
        await rules.writeAsString('alertConsole.wakeUps=admin\n');
        expect(await ended, _refused(AccessRefusedReason.forbidden));
      } finally {
        await open.close();
      }
    }),
  );

  test(
    'MA18c a stored role that is not a role',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final person = await seedPerson(pg, 'operator');
      await pg.execute(
        Sql.named('UPDATE person SET "role"=@role WHERE id=@id'),
        parameters: {'role': 'superuser', 'id': person.personId},
      );
      final origin = consoleOrigin(api);
      final cookie = sessionCookie(person);
      final first = await operatorIncident(pg, group: 'person');
      final second = await operatorIncident(pg, group: 'machine');

      final read = await accessRpc(
        api,
        'alertConsole',
        'snapshot',
        const {},
        origin: origin,
        cookie: cookie,
        handle: person.handle,
      );
      expect(read.status, 403);
      final open = await _wakeUps(api, person);
      expect(
        open.response,
        OpenMethodStreamResponseType.authorizationDeclined,
      );
      await open.close();
      final ack = await accessRpc(
        api,
        'incidentOperator',
        'acknowledge',
        actionArgs(first, 1, 1),
        origin: origin,
        cookie: cookie,
        handle: person.handle,
      );
      expect(ack.status, 403);

      final machineAck = await accessRpc(
        api,
        'incidentOperator',
        'acknowledge',
        actionArgs(second, 1, 2),
        origin: origin,
        cookie: cookie,
        bearer: alphaToken,
      );
      expect(machineAck.status, 200);
      final failures = await accessRpc(
        api,
        'deadLetter',
        'list',
        const {
          'filter': {'kind': 'raw'},
          'limit': 1,
        },
        origin: origin,
        cookie: cookie,
        bearer: operatorToken,
      );
      expect(failures.status, 200);

      final pattern = RegExp('unknown role.*person ${person.personId}\\b');
      await api.waitForOutput(pattern);
      final lines = api.output.split('\n').where(pattern.hasMatch).toList();
      expect(lines, hasLength(1));
      expect(lines.single, isNot(contains(person.email)));
    }),
  );

  test(
    'MA18d machines do not depend on a failing lookup',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess(
        overrides: const {'CORRELIA_TEST_ACCESS_LOOKUP': 'fail'},
      );
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final viewer = await seedPerson(pg, 'viewer');
      final origin = consoleOrigin(api);
      final cookie = sessionCookie(viewer);
      final incident = await operatorIncident(pg);

      final read = await accessRpc(
        api,
        'alertConsole',
        'snapshot',
        const {},
        origin: origin,
        cookie: cookie,
        handle: viewer.handle,
      );
      expect(read.status, 503);
      expect(read.body, isEmpty);
      final ack = await accessRpc(
        api,
        'incidentOperator',
        'acknowledge',
        actionArgs(incident, 1, 1),
        origin: origin,
        cookie: cookie,
        bearer: alphaToken,
      );
      expect(ack.status, 200);
      final failures = await accessRpc(
        api,
        'deadLetter',
        'list',
        const {
          'filter': {'kind': 'raw'},
          'limit': 1,
        },
        origin: origin,
        cookie: cookie,
        bearer: operatorToken,
      );
      expect(failures.status, 200);
    }),
  );
}
