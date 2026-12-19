@Tags(['e2e'])
@Timeout(Duration(minutes: 8))
library;

import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';

/// A loopback port nothing listens on once this returns.
Future<int> _unusedPort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

/// Starts [role] with [overrides] without waiting for ready, and returns its
/// exit status and output.
Future<(int, String)> _refusedStart(
  OperatorProcess p,
  Map<String, String> overrides, {
  String role = 'api',
}) async {
  final child = await p.startAccess(
    role: role,
    wait: false,
    overrides: overrides,
  );
  final code = await child.exitCode.timeout(const Duration(minutes: 2));
  return (code, child.output);
}

int _occurrences(String text, String pattern) =>
    pattern.allMatches(text).length;

void main() {
  test(
    'MA10f a bad origin list refuses the start',
    () => withOperatorProcess((p) async {
      // A blank value counts as unset, and the test config lists none.
      const notCanonical = {
        'http://LOCALHOST:{webPort}': 'write it as http://localhost:',
        'HTTP://localhost:{webPort}': 'write it as http://localhost:',
        'http://localhost:{webPort}/': 'write it as http://localhost:',
        'http://localhost:0{webPort}': 'write it as http://localhost:',
        'http://localhost': 'a port-80 origin cannot be configured',
        'http://localhost:80': 'a port-80 origin cannot be configured',
      };
      const general = [
        ' ',
        ',',
        'http://localhost:{webPort},http://localhost:9082',
        '*',
        'https://localhost:{webPort}',
        'http://example.com:{webPort}',
        'http://localhost:{webPort}/console',
      ];
      final starts = [
        for (final MapEntry(key: origins, value: text) in notCanonical.entries)
          (origins, 'api', text),
        for (final origins in general) (origins, 'api', null),
        ('http://localhost:{webPort},http://localhost:9082', 'all', null),
      ];
      final results = await Future.wait([
        for (final (origins, role, _) in starts)
          _refusedStart(p, {
            'SERVERPOD_ALLOWED_ORIGINS': origins,
          }, role: role),
      ]);
      for (final (index, (origins, role, text)) in starts.indexed) {
        final (code, output) = results[index];
        final reason = '$role "$origins"';
        expect(code, 1, reason: reason);
        expect(
          output,
          contains('Start refused: allowedOrigins'),
          reason: reason,
        );
        expect(output, isNot(contains('Ready to serve')), reason: reason);
        if (text == null) {
          expect(
            output,
            isNot(contains('allowed_origin_not_canonical')),
            reason: reason,
          );
        } else {
          expect(
            output,
            contains('allowedOrigins: allowed_origin_not_canonical: $text'),
            reason: reason,
          );
        }
      }
    }),
  );

  test(
    'MA10i a web port that is not the origin port blocks readiness',
    () => withOperatorProcess((p) async {
      final pg = await p.connect();
      final origin = 'http://localhost:${await _unusedPort()}';

      final moved = await p.startAccess(
        wait: false,
        overrides: {'SERVERPOD_ALLOWED_ORIGINS': origin},
      );
      await moved.waitForOutput(
        RegExp('Not ready: console_origin_port'),
        timeout: const Duration(minutes: 2),
      );
      final viewer = await seedPerson(pg, 'viewer');
      for (final probe in ['/startupz', '/readyz']) {
        final answer = await moved.fetch(probe);
        expect(answer?.status, 503, reason: probe);
        expect(answer?.body, 'not ready: console_origin_port', reason: probe);
      }
      expect(_occurrences(moved.output, 'console_origin_port: '), 1);
      expect(
        moved.output,
        contains(
          'console_origin_port: the web listener is bound on port '
          '${moved.webPort}, the configured console origin is $origin',
        ),
      );
      final read = await accessRpc(
        moved,
        'alertConsole',
        'snapshot',
        const {},
        origin: origin,
        cookie: sessionCookie(viewer),
        handle: viewer.handle,
      );
      expect(read.status, 503);
      expect(read.body, isEmpty);
      final open = await openAccessStream(
        moved,
        'alertConsole',
        'wakeUps',
        {'expectedSession': viewer.handle},
        origin: origin,
        cookie: sessionCookie(viewer),
      );
      try {
        expect(open.response, OpenMethodStreamResponseType.success);
        expect(
          await streamEnd(open),
          isA<AccessUnavailable>().having(
            (e) => e.reason,
            'reason',
            AccessUnavailableReason.starting,
          ),
        );
      } finally {
        await open.close();
      }
      expect(await countRows(pg, 'access_key_check'), 0);

      // Only the API port moved: the web port is the origin's.
      final ready = await p.startAccess();
      final config = await ready.fetch(
        '/assets/assets/config.json',
        web: true,
      );
      expect(config?.status, 200);
      expect(jsonDecode(config!.body), {
        'apiUrl': 'http://localhost:${ready.apiPort}/',
      });
      expect(ready.output, isNot(contains('console_origin_port')));
    }),
  );

  test(
    'MA10g a loopback origin that is not listed gets an empty 403',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final reply = await accessRpc(
        api,
        'ruleSimulator',
        'simulate',
        const {},
        origin: 'http://127.0.0.1:${api.webPort}',
      );
      expect(reply.status, 403);
      expect(reply.body, isEmpty);
      expect(reply.stage, 'filter');
    }),
  );

  test(
    'an API public host or listener that does not fit the origin refuses '
    'the start',
    () => withOperatorProcess((p) async {
      final results = await Future.wait([
        _refusedStart(p, {'SERVERPOD_API_SERVER_PUBLIC_HOST': '127.0.0.1'}),
        _refusedStart(p, {
          'SERVERPOD_ALLOWED_ORIGINS': 'http://[::1]:{webPort}',
          'SERVERPOD_API_SERVER_PUBLIC_HOST': '[::1]',
        }),
      ]);
      final [(hostCode, hostOutput), (bindCode, bindOutput)] = results;
      expect(hostCode, 1, reason: hostOutput);
      expect(hostOutput, contains('Start refused: console_api_host'));
      expect(hostOutput, isNot(contains('Ready to serve')));
      expect(bindCode, 1, reason: bindOutput);
      expect(bindOutput, contains('console_origin_bind'));
      expect(bindOutput, isNot(contains('Ready to serve')));
      final pg = await p.connect();
      expect(await countRows(pg, 'access_key_check'), 0);
    }),
  );

  test(
    'SI29 first starts that disagree',
    () => withOperatorProcess((p) async {
      final other = await _unusedOrigin();
      final [serving, headless] = await Future.wait([
        p.startAccess(wait: false, overrides: steppedKeyCheck),
        p.startAccess(
          wait: false,
          overrides: {
            ...steppedKeyCheck,
            'SERVERPOD_ALLOWED_ORIGINS': other,
            'CORRELIA_TEST_WEB_SERVER': 'off',
          },
        ),
      ]);
      await Future.wait([
        for (final child in [serving, headless])
          child.waitForOutput(_readOutcome),
      ]);
      final pg = await p.connect();
      final rows = await pg.execute(
        'SELECT "consoleOrigin" FROM access_key_check',
      );
      expect(rows, hasLength(1));
      final recorded = rows.single[0]! as String;
      expect(recorded, anyOf(originOf(serving), other));
      final (winner, loser, loserOrigin) = recorded == originOf(serving)
          ? (serving, headless, other)
          : (headless, serving, originOf(serving));
      await winner.waitForOutput(RegExp('First-admin setup committed'));
      expect(await winner.statusOf('/startupz'), 200, reason: winner.output);

      for (final probe in ['/startupz', '/readyz']) {
        final answer = await loser.fetch(probe);
        expect(answer?.status, 503, reason: probe);
        expect(answer?.body, 'not ready: console_origin', reason: probe);
      }
      final viewer = await seedPerson(pg, 'viewer');
      final read = await accessRpc(
        loser,
        'alertConsole',
        'snapshot',
        const {},
        origin: loserOrigin,
        cookie: sessionCookie(viewer),
        handle: viewer.handle,
      );
      expect(read.status, 503, reason: loser.output);
      expect(read.lookup, 'none');

      // Two more reads find the same mismatch; it is logged once.
      stepKeyCheck(loser);
      await loser.waitForOutput(RegExp('key check read 2 started'));
      stepKeyCheck(loser);
      await loser.waitForOutput(RegExp('key check read 3 started'));
      final logged = loser.output
          .split('\n')
          .where((line) => line.contains('Not ready: allowedOrigins'))
          .toList();
      expect(logged, hasLength(1), reason: loser.output);
      expect(logged.single, contains(recorded));
      expect(logged.single, contains(loserOrigin));
    }),
  );

  test(
    'SI29f reset flags against each mismatch',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess(overrides: steppedKeyCheck);
      final pg = await p.connect();
      final o = originOf(api);
      final other = await _unusedOrigin();
      final viewer = await seedPerson(pg, 'viewer');
      await pg.execute('UPDATE access_key_check SET rotation = 4');
      await pg.execute('UPDATE first_admin SET "tokenRotation" = 4');
      final saved = await _snapshot(pg);
      expect(saved[4], isNotNull, reason: 'setup wrote a token');

      Future<ProcessResult> reset(
        String secret,
        String origin,
        List<String> flags,
      ) => runAccessCommand(
        p,
        ['end-all-sessions', ...flags],
        origin: origin,
        secret: secret,
      );
      const newSecret = '--accept-new-service-secret';
      const newOrigin = '--accept-new-console-origin';

      for (final (secret, origin, flags) in [
        (_otherSecret, o, <String>[]),
        (_otherSecret, o, [newOrigin]),
        (testServiceSecret, other, <String>[]),
        (testServiceSecret, other, [newSecret]),
        (_otherSecret, other, [newSecret]),
        (_otherSecret, other, [newOrigin]),
      ]) {
        final result = await reset(secret, origin, flags);
        expect(result.exitCode, 1, reason: '$flags: ${result.stderr}');
        expect(result.stderr, contains('The reset changed nothing'));
        expect(await _snapshot(pg), saved, reason: '$flags changed state');
      }

      final both = await reset(_otherSecret, other, [newSecret, newOrigin]);
      expect(both.exitCode, 0, reason: '${both.stderr}');
      var key = await _keyCheck(pg);
      expect(key.rotation, 5);
      expect(key.hmac, keyCheckHmac(_otherSecret));
      expect(key.origin, other);
      expect(await _token(pg), isNull);
      expect(await _liveSessions(pg, viewer.sessionId), 0);

      await _restore(pg, saved);
      final same = await reset(testServiceSecret, o, [newSecret, newOrigin]);
      expect(same.exitCode, 0, reason: '${same.stderr}');
      key = await _keyCheck(pg);
      expect(key.rotation, 5);
      expect(key.hmac, keyCheckHmac(testServiceSecret));
      expect(key.origin, o);
      expect(await _token(pg), isNull);

      await pg.execute('DELETE FROM access_key_check');
      await pg.execute('DELETE FROM first_admin');
      for (final flags in [
        <String>[],
        [newSecret],
        [newOrigin],
        [newSecret, newOrigin],
      ]) {
        final result = await reset(_otherSecret, other, flags);
        expect(result.exitCode, 0, reason: '$flags: ${result.stderr}');
        expect(result.stdout, contains('No key check exists yet'));
        expect(await countRows(pg, 'access_key_check'), 0);
        expect(await countRows(pg, 'first_admin'), 0);
      }
    }),
  );

  test(
    'SI29b a process that disagrees with an existing installation',
    () => withOperatorProcess((p) async {
      final first = await p.startAccess();
      final origin = originOf(first);
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      final other = await _unusedOrigin();
      final second = await p.startAccess(
        wait: false,
        overrides: {
          'SERVERPOD_ALLOWED_ORIGINS': other,
          'CORRELIA_TEST_WEB_SERVER': 'off',
        },
      );
      await second.waitForOutput(RegExp('Not ready: allowedOrigins'));
      expect(
        (await second.fetch('/startupz'))?.body,
        'not ready: console_origin',
      );
      final refused = await accessRpc(
        second,
        'alertConsole',
        'snapshot',
        const {},
        origin: other,
        cookie: sessionCookie(viewer),
        handle: viewer.handle,
      );
      expect(refused.status, 503, reason: second.output);
      expect(refused.lookup, 'none');
      final opened = await openAccessStream(
        second,
        'alertConsole',
        'wakeUps',
        {'expectedSession': viewer.handle},
        origin: other,
        cookie: sessionCookie(viewer),
      );
      try {
        expect(opened.response, OpenMethodStreamResponseType.success);
        expect(
          await streamEnd(opened),
          isA<AccessUnavailable>().having(
            (e) => e.reason,
            'reason',
            AccessUnavailableReason.starting,
          ),
        );
      } finally {
        await opened.close();
      }
      final served = await accessRpc(
        first,
        'alertConsole',
        'snapshot',
        const {},
        origin: origin,
        cookie: sessionCookie(viewer),
        handle: viewer.handle,
      );
      expect(served.status, 200, reason: first.output);
    }),
  );
}

const _otherSecret = 'console-origin-e2e-other-secret-0123456789';

/// An origin on a port nothing serves.
Future<String> _unusedOrigin() async =>
    'http://localhost:${await _unusedPort()}';

final _readOutcome = RegExp(
  'Key check matches|Not ready: allowedOrigins|Not ready: the service',
);

typedef _State = List<Object?>;

Future<_State> _snapshot(Connection pg) async => [
  ...(await pg.execute(
    'SELECT "checkHmac", rotation, "consoleOrigin" FROM access_key_check',
  )).single,
  ...(await pg.execute(
    'SELECT generation, "tokenDigest", "tokenRotation", "claimId" '
    'FROM first_admin',
  )).single,
  await countRows(pg, 'access_event'),
  (await pg.execute(
    'SELECT count(*) FROM person_session WHERE "endedAt" IS NULL',
  )).single[0],
];

Future<void> _restore(Connection pg, _State state) async {
  await pg.execute(
    Sql.named('''
      UPDATE access_key_check SET "checkHmac" = @hmac, rotation = @rotation,
        "consoleOrigin" = @origin
      '''),
    parameters: {'hmac': state[0], 'rotation': state[1], 'origin': state[2]},
  );
  await pg.execute(
    Sql.named('''
      UPDATE first_admin SET "tokenDigest" = @digest,
        "tokenRotation" = @rotation
      '''),
    parameters: {'digest': state[4], 'rotation': state[5]},
  );
}

Future<({List<int> hmac, int rotation, String origin})> _keyCheck(
  Connection pg,
) async {
  final row = (await pg.execute(
    'SELECT "checkHmac", rotation, "consoleOrigin" FROM access_key_check',
  )).single;
  return (
    hmac: row[0]! as List<int>,
    rotation: row[1]! as int,
    origin: row[2]! as String,
  );
}

Future<Object?> _token(Connection pg) async =>
    (await pg.execute('SELECT "tokenDigest" FROM first_admin')).single[0];

Future<int> _liveSessions(Connection pg, int sessionId) async =>
    (await pg.execute(
          Sql.named(
            'SELECT count(*) FROM person_session '
            'WHERE id = @id AND "endedAt" IS NULL',
          ),
          parameters: {'id': sessionId},
        )).single[0]!
        as int;
