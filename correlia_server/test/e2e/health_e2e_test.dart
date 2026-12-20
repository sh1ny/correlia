@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/src/access/first_admin_setup.dart'
    show firstAdminTokenPrefix;
import 'package:correlia_server/src/access/key_check.dart';
import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';
import '../support/shared_cluster.dart';

const _timeout = Timeout(Duration(minutes: 4));

void main() {
  final serverDir = Directory.current;

  // The storage-watermark half of this scenario is the unchanged readyz
  // pressure row of `ingress_pressure_e2e_test.dart`.
  test('Healthy server', () async {
    final roles = ['api', 'worker', 'all'];
    final roots = {for (final r in roles) r: E2eRoot(serverDir, 'health-$r')};
    final children = <ChildServer>[];
    try {
      // The three roles run side by side, each in its own root.
      children.addAll(
        await Future.wait([
          for (final role in roles)
            ChildServer.start(
              serverDir: serverDir,
              root: roots[role]!.dir,
              args: [
                '--mode',
                'test',
                '--apply-migrations',
                '--process-role',
                role,
              ],
            ),
        ]),
      );
      await Future.wait([for (final c in children) c.waitUntilReady()]);

      for (final (index, role) in roles.indexed) {
        final child = children[index];
        for (final path in ['/livez', '/readyz', '/startupz']) {
          expect(
            await child.statusOf(path),
            200,
            reason: '$path in role $role. Output:\n${child.output}',
          );
        }
      }
    } finally {
      for (final child in children) {
        await tearDownChildren([child]);
      }
      for (final root in roots.values) {
        root.deleteAfterExit();
      }
    }
  }, timeout: _timeout);

  test('readyz 503 and livez 200 when the database stops', () async {
    // The child uses an ephemeral database on the shared test cluster, so
    // that dropping it (WITH (FORCE), which also ends the child's
    // connections) is the database going away; no PostgreSQL process is
    // signalled or stopped.
    final database = await SharedClusterDatabase.create(serverDir);
    ChildServer? child;
    try {
      child = await ChildServer.startOnSharedCluster(
        serverDir: serverDir,
        database: database,
      );
      await child.waitUntilReady();
      expect(await child.statusOf('/readyz'), 200, reason: child.output);

      await database.drop();

      final deadline = DateTime.now().add(const Duration(seconds: 30));
      int? readyz;
      while (DateTime.now().isBefore(deadline)) {
        readyz = await child.statusOf('/readyz');
        if (readyz == 503) break;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      expect(readyz, 503, reason: 'readyz after the drop. ${child.output}');
      expect(await child.statusOf('/livez'), 200);
    } finally {
      if (child != null && !child.hasExited) {
        await child.closeStdin();
      }
      await database.drop();
    }
  }, timeout: _timeout);

  test(
    'Subsystem still starting',
    () => withOperatorProcess((p) async {
      final path = '${p.environment['TEST_GATE_PATH']}-health';
      final gate = File(path).openSync(mode: FileMode.write);
      await gate.lock();
      try {
        final api = await p.startAccess(
          wait: false,
          overrides: {'CORRELIA_TEST_SUBSYSTEM_START_GATE': path},
        );
        await api.waitForOutput(
          RegExp('test subsystem start gate: waiting'),
          timeout: null,
        );
        for (final probe in ['/startupz', '/readyz']) {
          final answer = await api.fetch(probe);
          expect(answer?.status, 503, reason: probe);
          expect(answer?.body, 'not ready: correlia:startup', reason: probe);
        }
        expect(await api.statusOf('/livez'), 200);
        await gate.unlock();
        await api.waitUntilReady();
        for (final probe in ['/startupz', '/readyz']) {
          expect(await api.statusOf(probe), 200, reason: probe);
        }

        // Second run: no admin, and every subsystem of a further api
        // process starts while the test holds the bootstrap lock.
        final release = await _hold(await p.connect(), _bootstrapSql);
        final second = await _headless(p, originOf(api));
        await second.waitForOutput(_rolledBack);
        await second.waitForOutput(_started);
        for (final probe in ['/startupz', '/readyz']) {
          final answer = await _settled(second, probe, 503);
          expect(answer?.status, 503, reason: probe);
          expect(answer?.body, 'not ready: first_admin_setup', reason: probe);
        }
        await release();
        expect((await _stepSetup(second)).setup, contains('committed'));
        for (final probe in ['/startupz', '/readyz']) {
          expect(
            (await _settled(second, probe, 200))?.status,
            200,
            reason: probe,
          );
        }
      } finally {
        await gate.close();
      }
    }),
    timeout: _timeout,
  );

  test(
    'A moved web listener keeps the process unready',
    () => withOperatorProcess((p) async {
      // First run: an earlier run recorded the origin and completed setup.
      final earlier = await p.startAccess();
      final recorded = originOf(earlier);
      await earlier.closeStdin();
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      final before = await _accessRows(pg);
      final port = ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        earlier.webPort,
      );
      final occupier = await port;
      // The listener moves to a free port of its own.
      final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final movedPort = free.port;
      await free.close();
      try {
        final moved = await p.startAccess(
          wait: false,
          overrides: {
            'SERVERPOD_ALLOWED_ORIGINS': recorded,
            'SERVERPOD_WEB_SERVER_PORT': '$movedPort',
          },
        );
        await moved.waitForOutput(
          RegExp('Not ready: console_origin_port'),
          timeout: const Duration(minutes: 2),
        );
        for (final probe in ['/startupz', '/readyz']) {
          final answer = await _settled(moved, probe, 503);
          expect(answer?.status, 503, reason: probe);
          expect(answer?.body, 'not ready: console_origin_port', reason: probe);
        }
        expect(await moved.statusOf('/livez'), 200);
        final read = await accessRpc(
          moved,
          'alertConsole',
          'snapshot',
          const {},
          origin: recorded,
          cookie: sessionCookie(viewer),
          handle: viewer.handle,
        );
        expect(read.status, 503, reason: moved.output);
        final open = await openAccessStream(
          moved,
          'alertConsole',
          'wakeUps',
          {'expectedSession': viewer.handle},
          cookie: sessionCookie(viewer),
          origin: recorded,
        );
        try {
          expect(await streamEnd(open), isA<AccessUnavailable>());
        } finally {
          await open.close();
        }
        await postAlert(moved, 'moved-web-listener-first-run');
        expect(await _accessRows(pg), before);
        await moved.closeStdin();
      } finally {
        await occupier.close();
      }
      await pg.execute('DELETE FROM access_key_check');
      await pg.execute('DELETE FROM first_admin');

      // Second run: an empty migrated database.
      final held = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final origin = 'http://localhost:${held.port}';
      try {
        final moved = await p.startAccess(
          wait: false,
          overrides: {'SERVERPOD_ALLOWED_ORIGINS': origin},
        );
        await moved.waitForOutput(
          RegExp('Not ready: console_origin_port'),
          timeout: const Duration(minutes: 2),
        );
        for (final probe in ['/startupz', '/readyz']) {
          final answer = await _settled(moved, probe, 503);
          expect(answer?.status, 503, reason: probe);
          expect(answer?.body, 'not ready: console_origin_port', reason: probe);
        }
        expect(await moved.statusOf('/livez'), 200);
        // Webhook admission does not depend on readiness.
        await postAlert(moved, 'moved-web-listener');
        expect(await countRows(pg, 'access_key_check'), 0);
        expect(await countRows(pg, 'first_admin'), 0);
      } finally {
        await held.close();
      }
    }),
    timeout: _timeout,
  );

  test(
    'PR1 a key mismatch on a running process',
    () => withOperatorProcess((p) async {
      final delivered = Completer<void>();
      p.receiver.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = HttpStatus.ok;
        await request.response.close();
        if (!delivered.isCompleted) delivered.complete();
      });
      // The worker processes alerts; the api process only accepts them.
      await p.startAccess(role: 'worker');
      final pg = await p.connect();
      await fixOperatorClock(pg);
      await seedPerson(pg, 'admin');
      final incident = await operatorIncident(pg);
      final api = await p.startAccess(overrides: steppedKeyCheck);
      final origin = originOf(api);

      await _setKey(pg, _otherSecret);
      final differs = await _step(api);
      expect(differs.outcome, 'key');
      for (final probe in ['/startupz', '/readyz']) {
        final answer = await _settled(api, probe, 503);
        expect(answer?.status, 503, reason: probe);
        expect(answer?.body, 'not ready: access_key', reason: probe);
      }
      expect(await api.statusOf('/livez'), 200);
      await postAlert(api, 'pr1');
      await delivered.future.timeout(const Duration(seconds: 60));
      final denied = await accessRpc(
        api,
        'incidentOperator',
        'acknowledge',
        actionArgs(incident, 1, 1),
        origin: origin,
        bearer: alphaToken,
      );
      expect(accessErrorCode(denied), 'operator_access_denied');

      await _setKey(pg, testServiceSecret);
      final matches = await _step(api);
      expect(matches.outcome, 'match');
      // The key changed after the read that found it differing, so this
      // bounds the time from the change to the verdict.
      expect(matches.started - differs.started, lessThanOrEqualTo(12000));
      for (final probe in ['/startupz', '/readyz', '/livez']) {
        expect((await _settled(api, probe, 200))?.status, 200, reason: probe);
      }
      final acknowledged = await accessRpc(
        api,
        'incidentOperator',
        'acknowledge',
        actionArgs(incident, 1, 2),
        origin: origin,
        bearer: alphaToken,
      );
      expect(acknowledged.status, 200, reason: api.output);
      expect(accessErrorCode(acknowledged), isNull);
      expect(api.attempts, 1, reason: 'no restart');
    }),
    timeout: _timeout,
  );

  test(
    'PR2 stopping a process that waits on its key',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess(overrides: steppedKeyCheck);
      final pg = await p.connect();
      await _setKey(pg, _otherSecret);
      expect((await _step(api)).outcome, 'key');
      expect((await _settled(api, '/readyz', 503))?.status, 503);
      // Without a data path, a ready server exits 0 on SIGTERM.
      expect(await api.stop(), 0, reason: api.output);
      final log = api.fullLog;
      expect(log, contains('Not ready: the service secret'));
      expect(log, isNot(contains('Shutdown failed')));
      for (final secret in [testServiceSecret, _otherSecret]) {
        expect(log, isNot(contains(secret)));
      }
    }),
    timeout: _timeout,
  );

  test(
    'PR3 setup waits for the first-admin guard',
    () => withOperatorProcess((p) async {
      final origin = await _installation(p);
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      final release = await _hold(await p.connect(), _guardSql);
      final api = await _headless(p, origin);
      await api.waitForOutput(_rolledBack);
      await api.waitForOutput(_started);
      final held = _readStart(api.output, 1);

      final answer = await _settled(api, '/startupz', 503);
      expect(answer?.status, 503);
      expect(answer?.body, 'not ready: first_admin_setup');
      final read = await accessRpc(
        api,
        'alertConsole',
        'snapshot',
        const {},
        origin: origin,
        cookie: sessionCookie(viewer),
        handle: viewer.handle,
      );
      expect(read.status, 503, reason: api.output);

      await _whileHeld(api, since: held);
      await release();
      final after = await _stepSetup(api);
      expect(after.setup, contains('committed'), reason: api.output);
      for (final probe in ['/startupz', '/readyz']) {
        expect((await _settled(api, probe, 200))?.status, 200, reason: probe);
      }
      expect(api.attempts, 1, reason: 'no restart');
    }),
    timeout: _timeout,
  );

  test(
    'PR3b a running process after a reset while the guard is held',
    () => withOperatorProcess((p) async {
      final sink = '${p.environment['TEST_GATE_PATH']}-tokens';
      final api = await p.startAccess(
        overrides: {...steppedKeyCheck, 'CORRELIA_TEST_TOKEN_SINK': sink},
      );
      final origin = originOf(api);
      final holder = await p.connect();
      expect(_sinkLines(sink), hasLength(1));

      final flagged = await runAccessCommand(p, [
        'end-all-sessions',
        '--accept-new-service-secret',
      ], origin: origin);
      expect(flagged.exitCode, 0, reason: '${flagged.stderr}');
      var release = await _hold(holder, _guardSql);
      final first = await _stepSetup(api);
      expect(first.read.outcome, 'match');
      expect(first.setup, contains('rolled back: lock_not_available'));
      final answer = await _settled(api, '/startupz', 503);
      expect(answer?.status, 503);
      expect(answer?.body, 'not ready: first_admin_setup');
      await _whileHeld(api, since: first.read.started);
      await release();
      final after = await _stepSetup(api);
      expect(after.setup, contains('committed'), reason: api.output);
      expect((await _settled(api, '/startupz', 200))?.status, 200);
      expect(_sinkLines(sink), hasLength(2), reason: 'a new token');

      // Second run: a plain reset keeps the rotation, so no setup runs.
      final plain = await runAccessCommand(p, [
        'end-all-sessions',
      ], origin: origin);
      expect(plain.exitCode, 0, reason: '${plain.stderr}');
      release = await _hold(holder, _guardSql);
      final setups = _setupLine.allMatches(api.fullLog).length;
      for (var i = 0; i < 2; i++) {
        // A tick that took the guard would still be waiting, and the second
        // step would start no read.
        expect((await _step(api)).outcome, 'match');
        expect((await _settled(api, '/startupz', 200))?.status, 200);
      }
      expect(_setupLine.allMatches(api.fullLog).length, setups);
      await release();
      expect(_sinkLines(sink), hasLength(2), reason: 'no token');
    }),
    timeout: _timeout,
  );

  test(
    'PR3c the setup lock allowance covers both waits',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess(overrides: steppedKeyCheck);
      final origin = originOf(api);
      final bootstrap = await p.connect();
      final guard = await p.connect();

      // A flagged reset makes the next matching read run setup. The holds
      // are the scenario's own durations, timed from the step that starts
      // the read; the read before setup only shortens setup's wait.
      Future<String> attempt(Duration first, Duration second) async {
        final reset = await runAccessCommand(p, [
          'end-all-sessions',
          '--accept-new-service-secret',
        ], origin: origin);
        expect(reset.exitCode, 0, reason: '${reset.stderr}');
        final releaseBootstrap = await _hold(bootstrap, _bootstrapSql);
        final releaseGuard = await _hold(guard, _guardSql);
        final outcome = _stepSetup(api);
        await Future<void>.delayed(first);
        await releaseBootstrap();
        await Future<void>.delayed(second);
        await releaseGuard();
        return (await outcome).setup;
      }

      final short = await attempt(
        const Duration(milliseconds: 1500),
        const Duration(milliseconds: 1250),
      );
      expect(short, contains('rolled back: lock_not_available'));
      final answer = await _settled(api, '/startupz', 503);
      expect(answer?.status, 503);
      expect(answer?.body, 'not ready: first_admin_setup');
      expect((await _stepSetup(api)).setup, contains('committed'));
      expect((await _settled(api, '/startupz', 200))?.status, 200);

      final control = await attempt(
        const Duration(milliseconds: 1000),
        const Duration(milliseconds: 750),
      );
      expect(control, contains('committed'), reason: api.output);
      expect((await _settled(api, '/startupz', 200))?.status, 200);
    }),
    timeout: _timeout,
  );

  test(
    'PR4 two setups compete',
    () => withOperatorProcess((p) async {
      final origin = await _installation(p);
      final pg = await p.connect();
      await _setKey(pg, _otherSecret);
      final gate = p.environment['TEST_GATE_PATH'];
      final [first, second] = await Future.wait([
        _headless(
          p,
          origin,
          overrides: {
            // Longer than the second setup's 2-second lock allowance, and
            // inside the first's 5-second setup limit, which also counts
            // getting its place.
            'CORRELIA_TEST_SETUP_SLEEP_MS': '3000',
            'CORRELIA_TEST_TOKEN_SINK': '$gate-first',
          },
        ),
        _headless(
          p,
          origin,
          overrides: {'CORRELIA_TEST_TOKEN_SINK': '$gate-second'},
        ),
      ]);
      for (final child in [first, second]) {
        await child.waitForOutput(RegExp('Not ready: the service secret'));
        await child.waitForOutput(_started);
      }
      await _setKey(pg, testServiceSecret);
      final before = await _firstAdmin(pg);

      final holds = first.waitForOutput(
        RegExp('test setup holds its locks'),
        onlyNew: true,
      );
      final firstSetup = _stepSetup(first);
      await holds;
      final secondSetup = _stepSetup(second);
      final waiter = await _until(
        () async => (await pg.execute(
          Sql.named('''
            SELECT pid FROM pg_locks WHERE locktype = 'advisory'
              AND NOT granted AND objsubid = 1
              AND ((classid::bigint << 32) | objid::bigint) = @key
            '''),
          parameters: {'key': bootstrapLockKey},
        )).map((row) => row[0]! as int).firstOrNull,
      );
      // The second's transaction ends and holds no lock while the first
      // still sleeps under both locks, before its commit.
      await _until(() async {
        final ended = await pg.execute(
          Sql.named('''
            SELECT
              NOT EXISTS (SELECT 1 FROM pg_stat_activity
                WHERE pid = @pid AND state <> 'idle')
              AND NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid = @pid)
            '''),
          parameters: {'pid': waiter},
        );
        return ended.single[0]! as bool ? true : null;
      });
      final pending = await _firstAdmin(pg);
      expect(pending.generation, before.generation, reason: 'first committed');
      expect(pending.writer, before.writer, reason: 'the first committed');
      final sleeping = await pg.execute(
        "SELECT count(*) FROM pg_stat_activity WHERE state = 'active' "
        "AND pid <> pg_backend_pid() AND query LIKE '%SELECT pg_sleep(%'",
      );
      expect(sleeping.single[0], 1);

      expect(
        (await secondSetup).setup,
        contains('rolled back: lock_not_available'),
      );
      final unready = await _settled(second, '/startupz', 503);
      expect(unready?.status, 503);
      expect(unready?.body, 'not ready: first_admin_setup');
      expect((await firstSetup).setup, contains('committed'));
      expect((await _settled(first, '/startupz', 200))?.status, 200);
      final afterFirst = await _firstAdmin(pg);

      expect((await _stepSetup(second)).setup, contains('committed'));
      expect((await _settled(second, '/startupz', 200))?.status, 200);
      final row = await _firstAdmin(pg);
      final [text, generation, writer] = _sinkLines(
        '$gate-second',
      ).single.split(' ');
      final bytes = _tokenBytes(text);
      expect(bytes, hasLength(32));
      expect(row.digest, sha256.convert(bytes).bytes);
      expect(row.generation, int.parse(generation));
      expect(row.generation, greaterThan(afterFirst.generation));
      expect(row.writer, writer);
      final firstToken = _sinkLines('$gate-first').single.split(' ').first;
      expect(row.digest, isNot(sha256.convert(_tokenBytes(firstToken)).bytes));
    }),
    timeout: _timeout,
  );
}

const _otherSecret = 'health-e2e-other-service-secret-0123456789';

/// Holds the bootstrap advisory lock.
const _bootstrapSql = 'SELECT pg_advisory_xact_lock($bootstrapLockKey)';

/// Holds the first-admin row, the setup guard.
const _guardSql = 'SELECT 1 FROM first_admin WHERE slot = 1 FOR UPDATE';

final _started = RegExp(r'\[correlia\] Ready to serve$');
final _rolledBack = RegExp('First-admin setup rolled back');
final _setupLine = RegExp(
  'First-admin setup (committed|rolled back|outcome).*',
);
final _traceLine = RegExp(r'key check read (\d+) started (\d+) (\w+)');

/// Runs [sql] in a transaction on [pg] and keeps its locks until the
/// returned release runs; completes once they are held.
Future<Future<void> Function()> _hold(Connection pg, String sql) async {
  final taken = Completer<void>();
  final release = Completer<void>();
  final tx = pg.runTx<void>((tx) async {
    await tx.execute(sql);
    taken.complete();
    await release.future;
  });
  await Future.any([taken.future, tx]);
  return () async {
    release.complete();
    await tx;
  };
}

typedef _Read = ({int started, String outcome});

_Read _lastRead(String output) {
  final match = _traceLine.allMatches(output).last;
  return (started: int.parse(match[2]!), outcome: match[3]!);
}

int _readStart(String output, int n) => int.parse(
  _traceLine.allMatches(output).firstWhere((m) => m[1] == '$n')[2]!,
);

/// Steps [child]'s clock and waits for the read it starts.
Future<_Read> _step(ChildServer child) async {
  final read = child.waitForOutput(_traceLine, onlyNew: true);
  stepKeyCheck(child);
  await read;
  return _lastRead(child.output);
}

/// Steps [child]'s clock and waits for the read and the setup after it.
Future<({_Read read, String setup})> _stepSetup(ChildServer child) async {
  final setup = child.waitForOutput(_setupLine, onlyNew: true);
  final read = await _step(child);
  await setup;
  return (read: read, setup: _setupLine.allMatches(child.output).last[0]!);
}

/// Steps [child] while the guard is held until its clock is 25 seconds past
/// [since]; each attempt waits its 2-second allowance and rolls back.
Future<void> _whileHeld(ChildServer child, {required int since}) async {
  var now = since;
  while (now - since < 25000) {
    final clock = Stopwatch()..start();
    final attempt = await _stepSetup(child);
    clock.stop();
    expect(attempt.read.outcome, 'match');
    expect(attempt.setup, contains('rolled back: lock_not_available'));
    expect(
      clock.elapsedMilliseconds,
      inInclusiveRange(1500, 6000),
      reason: child.output,
    );
    now = attempt.read.started;
  }
}

/// Starts an api process without a web server on [p]'s database, with the
/// console [origin] and a stepped key-check clock.
Future<ChildServer> _headless(
  OperatorProcess p,
  String origin, {
  Map<String, String> overrides = const {},
}) => p.startAccess(
  wait: false,
  overrides: {
    ...steppedKeyCheck,
    'SERVERPOD_ALLOWED_ORIGINS': origin,
    'CORRELIA_TEST_WEB_SERVER': 'off',
    ...overrides,
  },
);

/// Runs one api process to completed setup and stops it; returns the
/// console origin it recorded.
Future<String> _installation(OperatorProcess p) async {
  final api = await p.startAccess();
  final origin = originOf(api);
  await api.closeStdin();
  return origin;
}

Future<void> _setKey(Connection pg, String secret) => pg.execute(
  Sql.named('UPDATE access_key_check SET "checkHmac" = @hmac'),
  parameters: {'hmac': keyCheckHmac(secret)},
);

Future<List<Object?>> _accessRows(Connection pg) async => [
  for (final row in await pg.execute(
    'SELECT "checkHmac", rotation, "consoleOrigin" FROM access_key_check',
  ))
    ...row,
  for (final row in await pg.execute(
    'SELECT generation, "tokenDigest" FROM first_admin',
  ))
    ...row,
];

Future<({int generation, List<int>? digest, String? writer})> _firstAdmin(
  Connection pg,
) async {
  final row = (await pg.execute(
    'SELECT generation, "tokenDigest", "tokenWriterId" FROM first_admin',
  )).single;
  return (
    generation: row[0]! as int,
    digest: row[1] as List<int>?,
    writer: switch (row[2]) {
      final List<int> bytes => [
        for (final b in bytes) b.toRadixString(16).padLeft(2, '0'),
      ].join(),
      _ => null,
    },
  );
}

/// The 32 bytes of a canonical first-admin token.
List<int> _tokenBytes(String text) => base64Url.decode(
  base64Url.normalize(text.substring(firstAdminTokenPrefix.length)),
);

List<String> _sinkLines(String path) => File(path).existsSync()
    ? File(path).readAsLinesSync().where((l) => l.isNotEmpty).toList()
    : const [];

/// Polls [probe] until it gives a value: a state of another process's
/// database session, which sends no event to wait on.
Future<T> _until<T extends Object>(Future<T?> Function() probe) async {
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  while (DateTime.now().isBefore(deadline)) {
    if (await probe() case final value?) return value;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  throw StateError('condition not reached in 30 seconds');
}

/// [child]'s answer on [path] once it is [status], or its last answer after
/// 5 seconds: the health service caches each check for a second, so an
/// answer can lag a change by that long, and nothing signals the expiry.
Future<({int status, String body})?> _settled(
  ChildServer child,
  String path,
  int status,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (true) {
    final answer = await child.fetch(path);
    if (answer?.status == status || DateTime.now().isAfter(deadline)) {
      return answer;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}
