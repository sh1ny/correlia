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
import '../support/sign_in_bench.dart' show expectedDigest;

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

/// Gives [personId] the live sign-in [code] under a new challenge, as a
/// code request would have stored it.
Future<void> _seedCode(Connection pg, int personId, String code) async {
  final challenge =
      (await pg.execute(
            Sql.named(
              'UPDATE person SET "codeChallenge" = "codeChallenge" + 1 '
              'WHERE id = @id RETURNING "codeChallenge"',
            ),
            parameters: {'id': personId},
          )).single[0]!
          as int;
  await pg.execute(
    Sql.named('''
      INSERT INTO sign_in_code ("personId", challenge, "codeHmac", "expiresAt",
        "wrongTries")
      VALUES (@id, @c, decode(@digest, 'hex'),
        (correlia_now() AT TIME ZONE 'UTC') + interval '10 minutes', 0)
      '''),
    parameters: {
      'id': personId,
      'c': challenge,
      'digest': expectedDigest(personId, challenge, code),
    },
  );
}

/// Every row of [table] as JSON, to search stored values.
Future<String> _rows(Connection pg, String table) async => [
  for (final row in await pg.execute(
    'SELECT to_jsonb(t)::text FROM $table t ORDER BY 1',
  ))
    row[0]! as String,
].join('\n');

void main() {
  test(
    'SI20b the browser label is derived',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final person = await seedPerson(pg, 'viewer');
      const sentinel = 'zq-sentinel-7781';
      final answers = <String>[];
      final labels = <String>[];
      for (final agent in [
        'Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 '
            'Firefox/140.0 $sentinel',
        'curl/8.5.0 $sentinel',
      ]) {
        await _seedCode(pg, person.personId, '424242');
        final entry = await accessRpc(
          api,
          'signIn',
          'enterCode',
          {'address': person.email, 'code': '424242'},
          origin: consoleOrigin(api),
          headers: {'User-Agent': agent},
        );
        expect(entry.status, 200, reason: entry.body);
        answers.add('${entry.body}\n${entry.setCookie}');
        final cookie = entry.setCookie!.split(';').first;
        final list = await accessRpc(
          api,
          'sessions',
          'listMine',
          const {},
          cookie: cookie,
          origin: consoleOrigin(api),
          headers: {'User-Agent': agent},
        );
        expect(list.status, 200, reason: list.body);
        answers.add(list.body);
        labels.add(
          [
            for (final row in jsonDecode(list.body) as List<Object?>)
              if (row case {'current': true, 'browser': final String label})
                label,
          ].single,
        );
      }
      expect(labels, ['Firefox on Linux', 'Other on Other']);
      // A refused entry's error carries no header either.
      final refused = await accessRpc(
        api,
        'signIn',
        'enterCode',
        {'address': person.email, 'code': '000000'},
        origin: consoleOrigin(api),
        headers: {'User-Agent': 'curl/8.5.0 $sentinel'},
      );
      expect(refused.status, isNot(200));
      answers.add(refused.body);
      for (final text in [
        ...answers,
        api.fullLog,
        await _rows(pg, 'person_session'),
        await _rows(pg, 'access_event'),
      ]) {
        expect(text, isNot(contains(sentinel)));
      }
    }),
  );

  test(
    'SI20c the list holds live sessions only, before any sweep',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final person = await seedPerson(pg, 'viewer');
      final idle = await seedSession(pg, person.personId);
      final old = await seedSession(pg, person.personId);
      final live = await seedSession(pg, person.personId);
      // Past the 12-hour idle limit, and past the 7-day limit though used
      // just now; nothing has recorded either ending yet.
      await pg.execute(
        Sql.named(
          'UPDATE person_session SET "lastUsedAt" = "lastUsedAt" - '
          "interval '13 hours' WHERE id = @id",
        ),
        parameters: {'id': idle.sessionId},
      );
      await pg.execute(
        Sql.named(
          'UPDATE person_session SET "createdAt" = "createdAt" - '
          "interval '8 days' WHERE id = @id",
        ),
        parameters: {'id': old.sessionId},
      );

      final list = await accessRpc(
        api,
        'sessions',
        'listMine',
        const {},
        cookie: sessionCookie(person),
        origin: consoleOrigin(api),
        handle: person.handle,
      );
      expect(list.status, 200, reason: list.body);
      final handles = [
        for (final row in jsonDecode(list.body) as List<Object?>)
          if (row case {'handle': final String handle}) handle,
      ];
      expect(handles, unorderedEquals([person.handle, live.handle]));
    }),
  );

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
