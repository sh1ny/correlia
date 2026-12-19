@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:convert';

import 'package:correlia_client/correlia_client.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';

void main() {
  test(
    'MA21 a header from another session',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final viewer = await seedPerson(pg, 'viewer');
      final other = await seedPerson(pg, 'viewer');
      final origin = consoleOrigin(api);

      final read = await accessRpc(
        api,
        'alertConsole',
        'snapshot',
        const {},
        origin: origin,
        cookie: sessionCookie(viewer),
        handle: other.handle,
      );
      expect(read.status, 401);
      expect(read.body, isEmpty);
      expect(
        api.output,
        contains(
          'access refused: alertConsole.snapshot reason=session_changed',
        ),
      );
      final who = await accessRpc(
        api,
        'me',
        'whoAmI',
        const {},
        origin: origin,
        cookie: sessionCookie(viewer),
        handle: other.handle,
      );
      expect(who.status, 200, reason: who.body);
      expect(jsonDecode(who.body), containsPair('personId', viewer.personId));

      final id = await operatorIncident(pg);
      final ack = await accessRpc(
        api,
        'incidentOperator',
        'acknowledge',
        actionArgs(id, 1, 1),
        bearer: alphaToken,
        handle: other.handle,
      );
      expect(ack.status, 200, reason: ack.body);
    }),
  );

  test(
    'MA21b a session secret in the Authorization header',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final viewer = await seedPerson(pg, 'viewer');
      expect(viewer.secret, startsWith('cs1.'));
      final used = await lastUse(pg, viewer.sessionId);

      for (final value in [viewer.secret, 'Bearer ${viewer.secret}']) {
        final read = await accessRpc(
          api,
          'alertConsole',
          'snapshot',
          const {},
          origin: consoleOrigin(api),
          authorization: [value],
          handle: viewer.handle,
        );
        expect(read.status, 401, reason: value);
      }
      expect(await lastUse(pg, viewer.sessionId), used);
    }),
  );

  test(
    'MA21c sign-out with an Authorization header',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final viewer = await seedPerson(pg, 'viewer');

      final reply = await accessRpc(
        api,
        'signIn',
        'signOut',
        {
          'expectedSession': viewer.handle,
          'expectedInstallation': await installationIdOf(pg),
        },
        origin: consoleOrigin(api),
        cookie: sessionCookie(viewer),
        bearer: alphaToken,
      );
      expect(reply.status, 200, reason: reply.body);
      expect(jsonDecode(reply.body), SignOutOutcome.notSignedIn.toJson());
      expect(reply.setCookie, isNull);
      final live = await pg.execute(
        'SELECT "endedAt" FROM person_session WHERE id = \$1',
        parameters: [viewer.sessionId],
      );
      expect(live.single[0], isNull);
    }),
  );

  test(
    'SI18g stream connections and handles',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final v = await seedPerson(pg, 'viewer');
      final w = await seedPerson(pg, 'viewer');
      final origin = consoleOrigin(api);

      for (final (cookie, handle, expected) in [
        (v, v, OpenMethodStreamResponseType.success),
        (w, w, OpenMethodStreamResponseType.success),
        (v, w, OpenMethodStreamResponseType.authenticationFailed),
        (w, v, OpenMethodStreamResponseType.authenticationFailed),
      ]) {
        final open = await openAccessStream(
          api,
          'alertConsole',
          'wakeUps',
          {'expectedSession': handle.handle},
          origin: origin,
          cookie: sessionCookie(cookie),
        );
        try {
          expect(open.upgradeStatus, 101);
          expect(open.response, expected);
        } finally {
          await open.close();
        }
      }
      expect(
        'access refused: alertConsole.wakeUps reason=session_changed'
            .allMatches(api.output)
            .length,
        2,
      );
    }),
  );
}
