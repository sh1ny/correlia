@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';

/// Moves [sessionId]'s last use past the 12-hour idle limit; the stored
/// end stays empty.
Future<void> _expire(Connection pg, int sessionId) => pg.execute(
  Sql.named('''
    UPDATE person_session
    SET "createdAt" = correlia_now() - interval '13 hours',
      "lastUsedAt" = correlia_now() - interval '13 hours'
    WHERE id = @id
  '''),
  parameters: {'id': sessionId},
);

/// Every session row and access event, to show nothing changed.
Future<String> _snapshot(Connection pg) async => jsonEncode([
  for (final table in ['person_session', 'access_event'])
    [
      for (final row in await pg.execute(
        'SELECT to_jsonb(t)::text FROM $table t ORDER BY id',
      ))
        row[0],
    ],
]);

Future<AccessReply> _signOut(
  ChildServer api,
  SeededPerson? person, {
  required String handle,
  required String? installation,
}) => accessRpc(
  api,
  'signIn',
  'signOut',
  {'expectedSession': handle, 'expectedInstallation': ?installation},
  origin: consoleOrigin(api),
  cookie: person == null ? null : sessionCookie(person),
);

/// [installation] with its last digit changed, still 32 lowercase hex.
String _other(String installation) =>
    '${installation.substring(0, 31)}'
    '${installation.endsWith('0') ? '1' : '0'}';

/// Waits, by watching their directory, until `<prefix><n>` exists for every
/// n from 1 to the count of each prefix of [prefixes].
Future<void> _held(List<String> prefixes, List<int> counts) async {
  final paths = [
    for (final (i, prefix) in prefixes.indexed)
      for (var n = 1; n <= counts[i]; n++) '$prefix$n',
  ];
  final events = StreamIterator(File(paths.first).parent.watch());
  try {
    while (!paths.every((path) => File(path).existsSync())) {
      if (!await events.moveNext().timeout(const Duration(minutes: 1))) {
        fail('Watch ended before $paths existed');
      }
    }
  } finally {
    await events.cancel();
  }
}

void main() {
  test(
    'a malformed installation id is refused before any database work',
    () => withOperatorProcess((p) async {
      final gate = p.environment['TEST_GATE_PATH']!;
      final lookups = '$gate-shape-lookup';
      final writes = '$gate-shape-write';
      final api = await p.startAccess(
        overrides: {
          'CORRELIA_TEST_PLACE_HOLD': 'lookup:3:$lookups;write:2:$writes',
        },
      );
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final live = await seedPerson(pg, 'viewer');
      final expired = await seedPerson(pg, 'viewer');
      final holder = await seedPerson(pg, 'viewer');
      await _expire(pg, expired.sessionId);
      final installation = await installationIdOf(pg);
      final before = await _snapshot(pg);

      final shapes = <String, String?>{
        'missing': null,
        '31 digits': installation.substring(0, 31),
        '33 digits': '${installation}0',
        'uppercase': '${installation.substring(0, 31)}A',
      };
      for (final person in [live, expired]) {
        for (final MapEntry(key: label, value: value) in shapes.entries) {
          final reason = '$label, ${person == live ? 'live' : 'expired'}';
          final reply = await _signOut(
            api,
            person,
            handle: person.handle,
            installation: value,
          );
          expect(reply.status, 400, reason: reason);
          expect(accessErrorCode(reply), 'invalid_input', reason: reason);
          expect(reply.lookup, 'none', reason: reason);
          expect(reply.setCookie, isNull, reason: reason);
        }
      }
      expect(await _snapshot(pg), before);
      expect(await sessionStateOf(pg, expired.sessionId), 'live');

      // Every lookup and write place held by the test hooks: three lookups
      // and two well-formed sign-outs without a cookie wait in them.
      await signalOperatorGate('$lookups.arm', '1');
      await signalOperatorGate('$writes.arm', '1');
      final holders = [
        for (var i = 0; i < 3; i++)
          accessRpc(
            api,
            'me',
            'whoAmI',
            const {},
            origin: consoleOrigin(api),
            cookie: sessionCookie(holder),
          ),
        for (var i = 0; i < 2; i++)
          _signOut(
            api,
            null,
            handle: holder.handle,
            installation: installation,
          ),
      ];
      await _held(['$lookups.1.held.', '$writes.1.held.'], [3, 2]);
      final heldBefore = await _snapshot(pg);
      for (final MapEntry(key: label, value: value) in shapes.entries) {
        final reason = '$label, places held';
        final reply = await _signOut(
          api,
          live,
          handle: live.handle,
          installation: value,
        );
        expect(reply.status, 400, reason: reason);
        expect(accessErrorCode(reply), 'invalid_input', reason: reason);
        expect(reply.lookup, 'none', reason: reason);
        expect(reply.setCookie, isNull, reason: reason);
      }
      // A call that needed a place would wait for a held one and answer 503
      // by its deadline; these answered 400 while every place was held.
      expect(await _snapshot(pg), heldBefore);
      await signalOperatorGate('$lookups.1', 'go');
      await signalOperatorGate('$writes.1', 'go');
      // The holders waited past their deadline: each answers, by 200 or
      // by the deadline's 503.
      for (final reply in await Future.wait(holders)) {
        expect(reply.status, anyOf(200, 503), reason: reply.body);
      }
      expect(await sessionStateOf(pg, live.sessionId), 'live');
    }),
  );

  test(
    'otherInstallation, signedOut and notSignedIn over HTTP',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final viewer = await seedPerson(pg, 'viewer');
      final installation = await installationIdOf(pg);
      final before = await _snapshot(pg);

      final other = await _signOut(
        api,
        viewer,
        handle: viewer.handle,
        installation: _other(installation),
      );
      expect(other.status, 200, reason: other.body);
      expect(
        jsonDecode(other.body),
        SignOutOutcome.otherInstallation.toJson(),
      );
      expect(other.setCookie, isNull);
      expect(await _snapshot(pg), before);

      final signedOut = await _signOut(
        api,
        viewer,
        handle: viewer.handle,
        installation: installation,
      );
      expect(signedOut.status, 200, reason: signedOut.body);
      expect(jsonDecode(signedOut.body), SignOutOutcome.signedOut.toJson());
      final clearing = signedOut.setCookie!;
      expect(clearing, startsWith('${sessionCookieName()}=;'));
      expect(clearing, contains('Max-Age=0'));
      expect(
        await sessionStateOf(pg, viewer.sessionId),
        'ended:signed out',
      );

      for (final cookie in [viewer, null]) {
        final again = await _signOut(
          api,
          cookie,
          handle: viewer.handle,
          installation: installation,
        );
        expect(again.status, 200, reason: again.body);
        expect(
          jsonDecode(again.body),
          SignOutOutcome.notSignedIn.toJson(),
        );
        expect(again.setCookie, isNull);
      }
    }),
  );

  for (final change in ['key', 'origin']) {
    test(
      'a sign-out after a $change change answers 503',
      () => withOperatorProcess((p) async {
        final api = await p.startAccess();
        final pg = await p.connect();
        await fixOperatorClock(pg);
        final viewer = await seedPerson(pg, 'viewer');
        final installation = await installationIdOf(pg);
        await pg.execute(
          Sql.named(
            change == 'key'
                ? 'UPDATE access_key_check SET "checkHmac" = @v'
                : 'UPDATE access_key_check SET "consoleOrigin" = @v',
          ),
          parameters: {
            'v': change == 'key'
                ? Uint8List.fromList(List.filled(32, 7))
                : 'http://localhost:1',
          },
        );
        final before = await _snapshot(pg);

        final reply = await _signOut(
          api,
          viewer,
          handle: viewer.handle,
          installation: installation,
        );
        expect(reply.status, 503, reason: reply.body);
        expect(reply.body, isEmpty);
        expect(reply.setCookie, isNull);
        expect(await _snapshot(pg), before);
        await api.waitForOutput(
          RegExp(
            change == 'key'
                ? 'Not ready: the service'
                : 'Not ready: allowedOrigins',
          ),
        );
      }),
    );
  }
}
