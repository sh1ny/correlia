@Tags(['e2e'])
@Timeout(Duration(minutes: 12))
library;

import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';
import '../support/sign_in_seed.dart';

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
  final code = await child.exitCode;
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
      // One at a time: each child compiles the server, and fourteen at once
      // only compete for the runner's cores.
      final results = [
        for (final (origins, role, _) in starts)
          await _refusedStart(p, {
            'SERVERPOD_ALLOWED_ORIGINS': origins,
          }, role: role),
      ];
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
    'MA10i the runner moves the web port',
    () => withOperatorProcess((p) async {
      final pg = await p.connect();
      // Seeded once the first child has migrated the database.
      SeededPerson? seeded;

      /// Checks that [moved], held by `console_origin_port`, refuses every
      /// call, logs its bound web port and both origins once, and signs no
      /// one in from its bound port.
      Future<void> expectHeld(
        ChildServer moved, {
        required String origin,
        required int webPort,
        required String recorded,
      }) async {
        await moved.waitForOutput(
          RegExp('Not ready: console_origin_port'),
          timeout: const Duration(minutes: 2),
        );
        final viewer = seeded ??= await seedPerson(pg, 'viewer');
        expect(moved.webPort, webPort);
        expect(await listeningAddresses(webPort), isNotEmpty);
        for (final probe in ['/startupz', '/readyz']) {
          final answer = await moved.fetch(probe);
          expect(answer?.status, 503, reason: probe);
          expect(answer?.body, 'not ready: console_origin_port', reason: probe);
        }
        await moved.waitForOutput(RegExp('console_origin_port: the web'));
        expect(_occurrences(moved.output, 'console_origin_port: '), 1);
        expect(
          moved.output,
          contains(
            'console_origin_port: the web listener is bound on port '
            '$webPort, the configured console origin is $origin, the '
            'recorded console origin is $recorded; stop the other runner',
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
        // A browser on the bound port sends that port's origin, which is
        // not listed; on the configured origin the process is not ready.
        final page = await moved.fetch('/', web: true);
        expect(page?.status, isNotNull);
        for (final (from, status) in [
          ('http://localhost:$webPort', 403),
          (origin, 503),
        ]) {
          final code = await accessRpc(
            moved,
            'signIn',
            'requestCode',
            {'address': viewer.email},
            origin: from,
          );
          expect(code.status, status, reason: from);
          expect(code.body, isEmpty, reason: from);
        }
        expect(await countRows(pg, 'sign_in_code'), 0);
      }

      // Third run first: the database has no key-check row yet, and the
      // runner moved the web listener off the configured origin's port.
      final unrecorded = 'http://localhost:${await _unusedPort()}';
      final early = await _unusedPort();
      final first = await p.startAccess(
        wait: false,
        overrides: {
          'SERVERPOD_ALLOWED_ORIGINS': unrecorded,
          'SERVERPOD_WEB_SERVER_PORT': '$early',
          'SERVERPOD_WEB_SERVER_PUBLIC_PORT': '$early',
        },
      );
      await expectHeld(
        first,
        origin: unrecorded,
        webPort: early,
        recorded: 'none yet',
      );
      expect(await countRows(pg, 'access_key_check'), 0);
      expect(await first.closeStdin(), 0, reason: first.output);
      expect(await countRows(pg, 'access_key_check'), 0);

      // Second run: only the API port moved; the web port is the origin's.
      final ready = await p.startAccess();
      final origin = originOf(ready);
      final config = await ready.fetch(
        '/assets/assets/config.json',
        web: true,
      );
      expect(config?.status, 200);
      expect(jsonDecode(config!.body), {
        'apiUrl': 'http://localhost:${ready.apiPort}/',
      });
      expect(ready.output, isNot(contains('console_origin_port')));
      expect(
        (await pg.execute(
          'SELECT "consoleOrigin" FROM access_key_check',
        )).single.single,
        origin,
      );
      expect(await ready.closeStdin(), 0, reason: ready.output);

      // First run: the origin is recorded, and the runner moved the web
      // listener while the configured origin stayed the recorded one.
      final elsewhere = await _unusedPort();
      final moved = await p.startAccess(
        wait: false,
        overrides: {
          'SERVERPOD_WEB_SERVER_PORT': '$elsewhere',
          'SERVERPOD_WEB_SERVER_PUBLIC_PORT': '$elsewhere',
        },
      );
      expect(originOf(moved), origin);
      await expectHeld(
        moved,
        origin: origin,
        webPort: elsewhere,
        recorded: origin,
      );
      expect(
        (await pg.execute(
          'SELECT "consoleOrigin" FROM access_key_check',
        )).single.single,
        origin,
      );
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

  for (final path in _OldOriginPath.values) {
    for (final failing in [false, true]) {
      test(
        'SI29e an old-origin process between its checks '
        '(${path.name}${failing ? ', key reads fail' : ''})',
        () => withOperatorProcess((p) => _oldOrigin(p, path, failing: failing)),
      );
    }
  }

  test(
    'SI29d processes that agree',
    () => withOperatorProcess((p) async {
      final serving = await p.startAccess();
      await serving.waitForOutput(RegExp('First-admin setup committed'));
      final origin = originOf(serving);
      final headless = await p.startAccess(
        overrides: {
          'SERVERPOD_ALLOWED_ORIGINS': origin,
          'CORRELIA_TEST_WEB_SERVER': 'off',
        },
      );
      for (final child in [serving, headless]) {
        expect(await child.statusOf('/readyz'), 200, reason: child.output);
      }
      final pg = await p.connect();
      final signedIn = await _signIn(serving, pg, origin);
      final read = await accessRpc(
        headless,
        'alertConsole',
        'snapshot',
        const {},
        origin: origin,
        cookie: signedIn.pair,
        handle: signedIn.handle,
      );
      expect(read.status, 200, reason: headless.output);
      expect(read.lookup, 'session+person');

      await seedPerson(pg, 'admin');
      Future<List<Object?>> state() async => [
        ...(await pg.execute(
          'SELECT rotation, "consoleOrigin" FROM access_key_check',
        )).single,
        await countRows(pg, 'person'),
        await countRows(pg, 'access_event'),
        (await pg.execute(
          'SELECT count(*) FROM person_session WHERE "endedAt" IS NULL',
        )).single[0],
      ];
      final other = await _unusedOrigin();
      final before = await state();
      for (final args in [
        ['end-all-sessions'],
        ['invite', 'si29d@example.test', 'viewer'],
      ]) {
        final refused = await runAccessCommand(p, args, origin: other);
        expect(refused.exitCode, 1, reason: '$args: ${refused.stderr}');
        expect(await state(), before, reason: '$args changed the database');
      }
      for (final args in [
        ['end-all-sessions'],
        ['invite', 'si29d@example.test', 'viewer'],
      ]) {
        final done = await runAccessCommand(p, args, origin: origin);
        expect(done.exitCode, 0, reason: '$args: ${done.stderr}');
      }
    }),
  );
}

/// The four places an old-origin process compares the recorded origin.
enum _OldOriginPath {
  lookup,
  streamOpen,
  signOut,
  streamBatch;

  /// The stage the process's test hook names when this path refuses.
  String get stage => switch (this) {
    lookup => 'lookup',
    streamOpen => 'stream_open',
    signOut => 'sign_out',
    streamBatch => 'stream_batch',
  };
}

/// One signed-in session as the browser holds it.
typedef _SignedIn = ({String pair, String handle, int sessionId});

var _codes = 0;

/// Signs a new invited person in through [api] from [origin].
Future<_SignedIn> _signIn(
  ChildServer api,
  Connection pg,
  String origin,
) async {
  final n = _codes++;
  final address = 'si29e-$n@example.test';
  final code = '${400000 + n}';
  await seedInvitedWithCode(pg, address, code);
  final reply = await accessRpc(api, 'signIn', 'enterCode', {
    'address': address,
    'code': code,
  }, origin: origin);
  expect(reply.status, 200, reason: reply.body);
  final person = jsonDecode(reply.body) as Map<String, Object?>;
  final sessionId =
      (await pg.execute(
            Sql.named(
              'SELECT s.id FROM person_session s JOIN person p '
              'ON p.id = s."personId" WHERE p.email = @email',
            ),
            parameters: {'email': address},
          )).single[0]!
          as int;
  return (
    pair: reply.setCookie!.split(';').first,
    handle: person['sessionHandle']! as String,
    sessionId: sessionId,
  );
}

/// [probe]'s status on [child] once Serverpod's health cache, which keeps
/// an indicator's result for one second, has expired.
Future<int?> _settledStatus(ChildServer child, String probe) async {
  final clock = Stopwatch()..start();
  var status = await child.statusOf(probe);
  while (status == 200 && clock.elapsed < const Duration(seconds: 2)) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    status = await child.statusOf(probe);
  }
  return status;
}

/// The stages at which [child]'s test hook logged an origin refusal.
List<String> _refusedStages(ChildServer child) => [
  for (final m in RegExp(
    r'access refused: origin_mismatch stage=(\w+)',
  ).allMatches(child.output))
    m[1]!,
];

/// SI29e: process A still holds a matching verdict for the old origin when
/// a session made on the new origin reaches it, so the compare inside the
/// query that accepts the session must refuse it.
Future<void> _oldOrigin(
  OperatorProcess p,
  _OldOriginPath path, {
  required bool failing,
}) async {
  final pg = await p.connect();
  final oldOrigin = await _unusedOrigin();
  final scratch = p.environment['TEST_GATE_PATH']!;
  final failFile = File('$scratch-si29e-key-fail');
  final gatePath = '$scratch-si29e-tick';
  final batch = path == _OldOriginPath.streamBatch;
  final a = await p.startAccess(
    overrides: {
      'SERVERPOD_ALLOWED_ORIGINS': oldOrigin,
      'CORRELIA_TEST_WEB_SERVER': 'off',
      'CORRELIA_TEST_KEY_CHECK_TRACE': '1',
      'CORRELIA_TEST_KEY_CHECK_FAIL': failFile.path,
      if (batch) ...{
        'CORRELIA_TEST_STREAM_TICK_GATE': gatePath,
        // A's clock stops while the gate holds the tick, so the last
        // verdict holds however long the reset command takes.
        'CORRELIA_TEST_STREAM_TICK_GATE_HOLDS_CLOCK': '1',
        'CORRELIA_TEST_STREAM_TRACE': '1',
        'CORRELIA_TEST_KEY_CHECK_INTERVAL_MS': '2000',
      } else
        // A's verdict holds on its frozen clock until a call reads the row.
        'CORRELIA_TEST_KEY_CHECK_STEPS': 'frozen',
    },
  );
  try {
    expect((await _keyCheck(pg)).origin, oldOrigin);
    if (batch) {
      await _batchRefuses(p, a, pg, oldOrigin, gatePath, failFile, failing);
    } else {
      await _callsRefuse(p, a, pg, oldOrigin, path, failFile, failing);
    }
    expect(_refusedStages(a), [path.stage], reason: a.output);
    expect(a.output, contains('Not ready: allowedOrigins $oldOrigin'));
    for (final probe in ['/startupz', '/readyz']) {
      expect(await _settledStatus(a, probe), 503, reason: probe);
    }
  } finally {
    if (failFile.existsSync()) failFile.deleteSync();
    final gate = File(gatePath);
    if (gate.existsSync()) gate.deleteSync();
  }
}

/// The list read, stream open and sign-out paths: B serves the new origin,
/// T signs in through B, and T's cookie reaches A from the old origin.
Future<void> _callsRefuse(
  OperatorProcess p,
  ChildServer a,
  Connection pg,
  String oldOrigin,
  _OldOriginPath path,
  File failFile,
  bool failing,
) async {
  final b = await p.startAccess(
    wait: false,
    overrides: {'CORRELIA_TEST_KEY_CHECK_INTERVAL_MS': '1000'},
  );
  final newOrigin = originOf(b);
  await b.waitForOutput(RegExp('Not ready: allowedOrigins'));
  final reset = await runAccessCommand(p, [
    'end-all-sessions',
    '--accept-new-console-origin',
  ], origin: newOrigin);
  expect(reset.exitCode, 0, reason: '${reset.stderr}');
  expect((await _keyCheck(pg)).origin, newOrigin);
  if (failing) {
    // A's next read fails; its last verdict, 10 s old by its clock, holds.
    failFile.writeAsStringSync('fail');
    stepKeyCheck(a);
    await a.waitForOutput(RegExp(r'key check read 2 started \d+ failed'));
  }
  await b.waitForOutput(RegExp('Key check matches'));
  await b.waitUntilReady();
  final t = await _signIn(b, pg, newOrigin);
  // The tab on the new origin has written its pending sign-out, and its
  // request has not reached any server. A refuses at the origin compare,
  // which its hook names, only while its verdict still matches.
  final used = await lastUse(pg, t.sessionId);
  final events = await countRows(pg, 'access_event');
  final installation = await installationIdOf(pg);

  switch (path) {
    case _OldOriginPath.lookup:
      final read = await accessRpc(
        a,
        'alertConsole',
        'snapshot',
        const {},
        origin: oldOrigin,
        cookie: t.pair,
        handle: t.handle,
      );
      expect(read.status, 503, reason: a.output);
      expect(read.body, isEmpty);
    case _OldOriginPath.streamOpen:
      final open = await openAccessStream(
        a,
        'alertConsole',
        'wakeUps',
        {'expectedSession': t.handle},
        origin: oldOrigin,
        cookie: t.pair,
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
    case _OldOriginPath.signOut:
      final out = await accessRpc(
        a,
        'signIn',
        'signOut',
        {
          'expectedSession': t.handle,
          'expectedInstallation': installation,
        },
        origin: oldOrigin,
        cookie: t.pair,
      );
      expect(out.status, 503, reason: a.output);
      expect(out.body, isEmpty);
      expect(out.setCookie, isNull);
    case _OldOriginPath.streamBatch:
      throw StateError('the batch path has its own run');
  }
  expect(await sessionStateOf(pg, t.sessionId), 'live');
  expect(await lastUse(pg, t.sessionId), used);
  expect(await countRows(pg, 'access_event'), events);

  // T ends only by the sign-out the new origin's tab sends.
  final out = await accessRpc(
    b,
    'signIn',
    'signOut',
    {
      'expectedSession': t.handle,
      'expectedInstallation': installation,
    },
    origin: newOrigin,
    cookie: t.pair,
  );
  expect(out.status, 200, reason: b.output);
  expect(await sessionStateOf(pg, t.sessionId), startsWith('ended'));
}

/// The stream-check batch path: S signs in through A before the reset and
/// holds a stream that passes one batch; the reset then commits between the
/// next tick's key read and its batch query.
Future<void> _batchRefuses(
  OperatorProcess p,
  ChildServer a,
  Connection pg,
  String oldOrigin,
  String gatePath,
  File failFile,
  bool failing,
) async {
  final s = await _signIn(a, pg, oldOrigin);
  final open = await openAccessStream(
    a,
    'alertConsole',
    'wakeUps',
    {'expectedSession': s.handle},
    origin: oldOrigin,
    cookie: s.pair,
  );
  try {
    expect(open.response, OpenMethodStreamResponseType.success);
    final ended = streamEnd(open);
    await a.waitForOutput(RegExp('stream check batch: allowed=1'));
    final gate = File(gatePath).openSync(mode: FileMode.write);
    try {
      await gate.lock(FileLock.blockingExclusive);
      // The next tick is an interval away; it reads the key and stops.
      if (failing) failFile.writeAsStringSync('fail');
      await a.waitForOutput(
        RegExp('stream tick gate: waiting'),
        onlyNew: true,
        timeout: const Duration(seconds: 30),
      );
      if (failing) {
        expect(
          a.output,
          matches(RegExp(r'key check read \d+ started \d+ failed')),
        );
      }
      final reset = await runAccessCommand(p, [
        'end-all-sessions',
        '--accept-new-console-origin',
      ], origin: await _unusedOrigin());
      expect(reset.exitCode, 0, reason: '${reset.stderr}');
      expect(await sessionStateOf(pg, s.sessionId), startsWith('ended'));
      expect(_refusedStages(a), isEmpty);
    } finally {
      gate.closeSync();
    }
    expect(
      await ended,
      isA<AccessUnavailable>().having(
        (e) => e.reason,
        'reason',
        AccessUnavailableReason.starting,
      ),
      reason: a.output,
    );
  } finally {
    await open.close();
  }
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
