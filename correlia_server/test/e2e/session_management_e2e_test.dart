@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';

/// Every access event, to show a call recorded none.
Future<List<String>> _events(Connection pg) async => [
  for (final row in await pg.execute(
    'SELECT to_jsonb(e)::text FROM access_event e ORDER BY id',
  ))
    row[0]! as String,
];

Future<int> _whoAmI(ChildServer api, String cookie, String handle) async =>
    (await accessRpc(
      api,
      'me',
      'whoAmI',
      const {},
      cookie: cookie,
      origin: consoleOrigin(api),
      handle: handle,
    )).status;

/// Moves [sessionId]'s last use five minutes back, so a recorded use shows.
Future<DateTime> _age(Connection pg, int sessionId) async {
  await pg.execute(
    Sql.named(
      'UPDATE person_session SET "lastUsedAt" = "lastUsedAt" - '
      "interval '5 minutes' WHERE id = @id",
    ),
    parameters: {'id': sessionId},
  );
  return lastUse(pg, sessionId);
}

void main() {
  test(
    'SI20 end another browser over HTTP',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final first = await seedPerson(pg, 'viewer');
      final other = await seedSession(pg, first.personId);

      final reply = await accessRpc(
        api,
        'sessions',
        'end',
        {'handle': other.handle},
        cookie: sessionCookie(first),
        origin: consoleOrigin(api),
        handle: first.handle,
      );
      expect(reply.status, 200, reason: reply.body);
      expect(
        (jsonDecode(reply.body) as Map<String, Object?>)['current'],
        isFalse,
      );
      expect(reply.setCookie, isNull);
      expect(await sessionStateOf(pg, other.sessionId), 'ended:ended');
      expect(
        await _whoAmI(
          api,
          '${sessionCookieName()}=${other.secret}',
          other.handle,
        ),
        401,
      );
      expect(await _whoAmI(api, sessionCookie(first), first.handle), 200);
    }),
  );

  test(
    'SI22c a person ends their current session over HTTP',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final viewer = await seedPerson(pg, 'viewer');

      Future<AccessReply> end() => accessRpc(
        api,
        'sessions',
        'end',
        {'handle': viewer.handle},
        cookie: sessionCookie(viewer),
        origin: consoleOrigin(api),
        handle: viewer.handle,
      );

      final first = await end();
      expect(first.status, 200, reason: first.body);
      expect(
        (jsonDecode(first.body) as Map<String, Object?>)['current'],
        isTrue,
      );
      expect(first.setCookie, startsWith('${sessionCookieName()}=;'));
      expect(first.setCookie, contains('Max-Age=0'));
      expect(await sessionStateOf(pg, viewer.sessionId), 'ended:signed out');
      final events = await _events(pg);
      expect(events, hasLength(1));

      final second = await end();
      expect([second.status, second.body], [401, '']);
      expect(await _events(pg), events);
    }),
  );

  test(
    'SI24 a non-admin tries',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final operator = await seedPerson(pg, 'operator');
      final target = await seedPerson(pg, 'viewer');
      final used = await _age(pg, operator.sessionId);

      final reply = await accessRpc(
        api,
        'people',
        'endSessions',
        {'personId': target.personId},
        cookie: sessionCookie(operator),
        origin: consoleOrigin(api),
        handle: operator.handle,
      );
      expect([reply.status, reply.body], [403, '']);
      expect(await sessionStateOf(pg, target.sessionId), 'live');
      expect(await lastUse(pg, operator.sessionId), used);
      expect(await _events(pg), isEmpty);
    }),
  );

  test(
    'SI24b an admin targets their own ID over HTTP',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final admin = await seedPerson(pg, 'admin');
      final second = await seedSession(pg, admin.personId);
      final target = await seedPerson(pg, 'viewer');

      final own = await accessRpc(
        api,
        'people',
        'endSessions',
        {'personId': admin.personId},
        cookie: sessionCookie(admin),
        origin: consoleOrigin(api),
        handle: admin.handle,
      );
      expect(own.status, 400, reason: own.body);
      expect(accessErrorCode(own), 'own_account');
      expect(await sessionStateOf(pg, admin.sessionId), 'live');
      expect(await sessionStateOf(pg, second.sessionId), 'live');
      expect(await _events(pg), isEmpty);

      // Control: the same call naming another person ends their session.
      final other = await accessRpc(
        api,
        'people',
        'endSessions',
        {'personId': target.personId},
        cookie: sessionCookie(admin),
        origin: consoleOrigin(api),
        handle: admin.handle,
      );
      expect(other.status, 200, reason: other.body);
      expect(await sessionStateOf(pg, target.sessionId), 'ended:admin');
    }),
  );
}
