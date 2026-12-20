@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/shared_cluster.dart';
import '../support/sign_in_seed.dart';

const _timeout = Timeout(Duration(minutes: 4));

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

Future<void> _withDatabase(
  Future<void> Function(SharedClusterDatabase, List<ChildServer>, Directory)
  body,
) async {
  final database = await SharedClusterDatabase.create(Directory.current);
  final logs = Directory.systemTemp.createTempSync('correlia-child-harness-');
  final children = <ChildServer>[];
  try {
    await body(database, children, logs);
  } finally {
    await tearDownChildren(children);
    await database.drop();
    await logs.delete(recursive: true);
  }
}

void main() {
  test('database_key_is_private_canonical_and_stable', () async {
    await _withDatabase((db, children, logs) async {
      final path = db.secretKeyFile;
      final file = File(path);
      final encoded = await file.readAsString();
      expect(encoded, hasLength(43));
      final bytes = base64Url.decode('$encoded=');
      expect(bytes, hasLength(32));
      expect(base64Url.encode(bytes), '$encoded=');
      expect((await file.stat()).mode & 0x1ff, 0x180);
      expect(db.secretKeyFile, path);
      expect(await file.readAsString(), encoded);
    });
  }, timeout: _timeout);

  test('never_ready_fails_with_harness_error', () async {
    final serverDir = Directory.current;
    final database = await SharedClusterDatabase.create(serverDir);
    addTearDown(database.drop);
    final scratch = Directory.systemTemp.createTempSync(
      'correlia-never-ready-',
    );
    addTearDown(() => scratch.deleteSync(recursive: true));
    Future<ChildServer>? starting;
    addTearDown(() async {
      // Start errors are reported in the test body; then there is no child.
      final child = await starting?.then<ChildServer?>(
        (child) => child,
        onError: (Object _) => null,
      );
      if (child != null && !child.hasExited) {
        child.kill();
        await child.exitCode;
      }
    });
    final gatePath = '${scratch.path}/start.gate';
    final gate = File(gatePath).openSync(mode: FileMode.write);
    addTearDown(gate.close); // Release before child teardown (LIFO).
    await gate.lock();

    const readyTimeout = Duration(minutes: 1);
    // Keep fake time distinct from wall time so a mixed-clock check fails.
    var now = DateTime.utc(2100);
    starting = ChildServer.startOnSharedCluster(
      serverDir: serverDir,
      database: database,
      logs: scratch,
      readyTimeout: readyTimeout,
      readyClock: () => now,
      environment: {'CORRELIA_TEST_SUBSYSTEM_START_GATE': gatePath},
    );
    final child = await starting;
    const waiting = 'test subsystem start gate: waiting';
    const opened = 'test subsystem start gate: open';
    await child.waitForOutput(RegExp(waiting), timeout: null);
    now = now.add(readyTimeout);
    await HttpOverrides.runZoned(
      () => expectLater(
        child.waitUntilReady(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('not ready in'),
              contains('Output:'),
              contains(waiting),
            ),
          ),
        ),
      ),
      createHttpClient: (_) => fail('readiness probed HTTP after expiry'),
    );

    final closed = child.closeStdin(deadline: null);
    const eof = 'Recorded stdin EOF';
    await child.waitForOutput(RegExp(eof), timeout: null);
    expect(child.output, isNot(contains(opened)), reason: child.output);

    await gate.unlock();
    expect(await closed, 0, reason: child.output);
    final output = child.output;
    expect(
      output.indexOf(eof),
      lessThan(output.indexOf(opened)),
      reason: output,
    );
    expect(output, isNot(contains('Ready to serve')), reason: output);
  }, timeout: _timeout);

  test('lost_api_port_is_retried_on_fresh_ports', () async {
    final held = await ServerSocket.bind(InternetAddress.anyIPv6, 0);
    try {
      await _withDatabase((db, children, logs) async {
        var picks = 0;
        final child = await ChildServer.startOnSharedCluster(
          serverDir: Directory.current,
          database: db,
          readyTimeout: const Duration(seconds: 120),
          portPicker: () async => picks++ == 0 ? held.port : await _freePort(),
        );
        children.add(child);
        await child.waitUntilReady();
        expect(child.attempts, 2);
        expect(child.apiPort, isNot(held.port));
        expect(await child.statusOf('/startupz'), 200);
      });
    } finally {
      await held.close();
    }
  }, timeout: _timeout);

  test('port_lost_on_every_attempt_fails_after_three', () async {
    final held = <ServerSocket>[];
    try {
      await _withDatabase((db, children, logs) async {
        var picks = 0;
        final child = await ChildServer.startOnSharedCluster(
          serverDir: Directory.current,
          database: db,
          readyTimeout: const Duration(seconds: 120),
          portPicker: () async {
            if (picks++ % 3 != 0) return _freePort();
            final socket = await ServerSocket.bind(InternetAddress.anyIPv6, 0);
            held.add(socket);
            return socket.port;
          },
        );
        children.add(child);
        await expectLater(
          child.waitUntilReady(),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              allOf(
                contains('3 attempts'),
                matches(
                  RegExp(r'listener bind failed: api port \d+ address_in_use'),
                ),
              ),
            ),
          ),
        );
        expect(child.attempts, 3);
        expect(await child.exitCode, isNot(0));
      });
    } finally {
      for (final socket in held) {
        await socket.close();
      }
    }
  }, timeout: _timeout);

  test('non_bind_startup_failure_gets_one_attempt', () async {
    await _withDatabase((db, children, logs) async {
      final child = await ChildServer.startOnSharedCluster(
        serverDir: Directory.current,
        database: db,
        environment: {'CORRELIA_INGEST_CONFIG': '${logs.path}/missing.json'},
      );
      children.add(child);
      expect(await child.exitCode, 1);
      expect(child.attempts, 1);
      expect(child.output, contains('ingest bootstrap'));
    });
  }, timeout: _timeout);

  test('exit_and_readiness_race_sees_retried_attempt', () async {
    final held = await ServerSocket.bind(InternetAddress.anyIPv6, 0);
    try {
      await _withDatabase((db, children, logs) async {
        var picks = 0;
        final child = await ChildServer.startOnSharedCluster(
          serverDir: Directory.current,
          database: db,
          readyTimeout: const Duration(seconds: 120),
          portPicker: () async => picks++ == 0 ? held.port : await _freePort(),
        );
        children.add(child);
        final exit = child.exitCode;
        expect(
          await Future.any<int>([
            exit,
            child.waitUntilReady().then((_) => -999, onError: (_) => exit),
          ]),
          -999,
        );
        expect(identical(child.exitCode, exit), isTrue);
        expect(child.hasExited, isFalse);
        expect(child.attempts, 2);
      });
    } finally {
      await held.close();
    }
  }, timeout: _timeout);

  test('stolen_api_port_answering_200_is_not_ready', () async {
    final thief = await HttpServer.bind(InternetAddress.anyIPv6, 0);
    var requests = 0;
    final serving = thief.listen((request) {
      requests++;
      request.response.statusCode = 200;
      unawaited(request.response.close());
    });
    try {
      await _withDatabase((db, children, logs) async {
        var picks = 0;
        final child = await ChildServer.startOnSharedCluster(
          serverDir: Directory.current,
          database: db,
          readyTimeout: const Duration(seconds: 120),
          portPicker: () async => picks++ == 0 ? thief.port : await _freePort(),
        );
        children.add(child);
        await child.waitUntilReady();
        expect(requests, greaterThan(0));
        expect(child.attempts, 2);
        expect(child.apiPort, isNot(thief.port));
        expect(await child.statusOf('/startupz'), 200);
      });
    } finally {
      await thief.close(force: true);
      await serving.cancel();
    }
  }, timeout: _timeout);

  test('stop_during_pending_retry_starts_no_further_attempt', () async {
    final held = await ServerSocket.bind(InternetAddress.anyIPv6, 0);
    try {
      await _withDatabase((db, children, logs) async {
        var picks = 0;
        final stopping = Completer<void>();
        final release = Completer<void>();
        late ChildServer child;
        child = await ChildServer.startOnSharedCluster(
          serverDir: Directory.current,
          database: db,
          readyTimeout: const Duration(seconds: 120),
          // The argv includes this unique path, so /proc can prove no VM remains.
          vmArgs: ['--define=child_harness_log=${logs.path}'],
          portPicker: () async {
            final pick = picks++;
            if (pick == 0) return held.port;
            if (pick == 3) {
              child.kill();
              stopping.complete();
              await release.future;
            }
            return _freePort();
          },
        );
        children.add(child);
        final exit = child.exitCode;
        await stopping.future;
        release.complete();
        expect(await exit, isNot(0));
        expect(identical(child.exitCode, exit), isTrue);
        expect(child.attempts, lessThanOrEqualTo(2));
        expect(picks, lessThanOrEqualTo(6));
        expect(processesNaming(logs.path), isEmpty);
      });
    } finally {
      await held.close();
    }
  }, timeout: _timeout);

  test('Port taken between pick and bind: web', () async {
    final held = await ServerSocket.bind(InternetAddress.anyIPv6, 0);
    try {
      await _withDatabase((db, children, logs) async {
        // Each attempt picks the API, web and Insights ports in that order;
        // the first attempt's web port is taken.
        var picks = 0;
        final child = await ChildServer.startOnSharedCluster(
          serverDir: Directory.current,
          database: db,
          readyTimeout: const Duration(seconds: 120),
          portPicker: () async => picks++ == 1 ? held.port : await _freePort(),
        );
        children.add(child);
        await child.waitUntilReady();
        expect(child.attempts, 2);
        expect(child.webPort, isNot(held.port));
        expect(await child.statusOf('/startupz'), 200);
      });
    } finally {
      await held.close();
    }
  }, timeout: _timeout);

  test('Ports lost after the origin is recorded', () async {
    await withOperatorProcess((p) async {
      final pg = await p.connect();
      Future<List<String>> recorded() async => [
        for (final row in await pg.execute(
          'SELECT "consoleOrigin" FROM access_key_check',
        ))
          row[0]! as String,
      ];
      // The installation records its console origin at its first start.
      final first = await p.startAccess();
      final web = first.webPort;
      final origin = 'http://localhost:$web';
      expect(await recorded(), [origin]);
      await first.stop();

      // First run: another process takes the API port. The retry keeps
      // web port `web` and picks new API and Insights ports.
      final heldApi = await ServerSocket.bind(InternetAddress.anyIPv6, 0);
      final picked = <int>[];
      try {
        final second = await ChildServer.startOnSharedCluster(
          serverDir: Directory.current,
          database: p.database,
          args: const [
            '--mode',
            'test',
            '--apply-migrations',
            '--process-role',
            'api',
          ],
          vmArgs: const ['-Dcorrelia.testHooks=true'],
          environment: {
            ...p.environment,
            ...accessEnvironment,
          }..removeWhere((_, value) => value.isEmpty),
          readyTimeout: const Duration(seconds: 120),
          keepOrigin: true,
          portPicker: () async {
            final port = picked.isEmpty ? heldApi.port : await _freePort();
            picked.add(port);
            return port;
          },
        );
        p.children.add(second);
        await second.waitForReadyEvent();
        expect(second.attempts, 2);
        // Each attempt picks its API port, then its Insights port.
        expect(picked, hasLength(4));
        expect(second.webPort, web);
        expect(second.allowedOrigin, origin);
        expect(second.apiPort, picked[2]);
        expect(second.apiPort, isNot(heldApi.port));
        expect(second.insightsPort, picked[3]);
        expect(await recorded(), [origin]);
        await second.stop();
      } finally {
        await heldApi.close();
      }

      // Second run: another process takes web port `web`. The start fails
      // with the bind line, and no other web port is tried.
      final heldWeb = await ServerSocket.bind(InternetAddress.anyIPv6, web);
      try {
        final third = await p.startAccess(wait: false);
        expect(await third.exitCode, isNot(0));
        expect(third.attempts, 1);
        expect(third.webPort, web);
        expect(
          third.output,
          contains('listener bind failed: web port $web address_in_use'),
        );
        expect(third.output, isNot(contains('Ready to serve')));
        expect(await recorded(), [origin]);
      } finally {
        await heldWeb.close();
      }

      // Third run: the harness kept the port, so the next process serves
      // `web` again, and a second api process joins with its web server off.
      final serving = await p.startAccess();
      expect(serving.webPort, web);
      final joining = await p.startAccess(webServer: false);
      expect(joining.allowedOrigin, origin);
      expect(joining.webPort, isNot(web));
      expect(await listeningAddresses(joining.webPort), isEmpty);
      expect(await listeningAddresses(web), isNotEmpty);
      expect(joining.output, isNot(contains('console_origin_bind')));

      // A session made through the serving process is served by the other.
      const address = 'joining@example.test';
      const code = '482913';
      await seedInvitedWithCode(pg, address, code);
      final entered = await accessRpc(serving, 'signIn', 'enterCode', const {
        'address': address,
        'code': code,
      }, origin: origin);
      expect(entered.status, 200, reason: entered.body);
      final handle =
          (jsonDecode(entered.body) as Map<String, Object?>)['sessionHandle']!
              as String;
      final served = await accessRpc(
        joining,
        'me',
        'whoAmI',
        const {},
        origin: origin,
        cookie: entered.setCookie!.split(';').first,
        handle: handle,
      );
      expect(served.status, 200, reason: served.body);
      expect(served.body, contains(address));
    });
  }, timeout: _timeout);

  test('Startup fails for another reason: permission_denied', () async {
    await _withDatabase((db, children, logs) async {
      // Ports below 1024 need privileges the test runner does not have.
      var picks = 0;
      final child = await ChildServer.startOnSharedCluster(
        serverDir: Directory.current,
        database: db,
        portPicker: () async => picks++ == 0 ? 1 : await _freePort(),
      );
      children.add(child);
      expect(await child.exitCode, isNot(0));
      expect(child.attempts, 1);
      expect(
        child.output,
        contains('listener bind failed: api port 1 permission_denied'),
      );
      expect(child.output, isNot(contains('Ready to serve')));
    });
  }, timeout: _timeout);
}
