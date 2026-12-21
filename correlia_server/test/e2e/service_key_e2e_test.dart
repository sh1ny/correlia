@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/access/access_command.dart'
    show runAccessCommandLine;
import 'package:correlia_server/src/access/key_check.dart'
    show serviceSecretKey;
import 'package:path/path.dart' as p;
import 'package:postgres/postgres.dart' as pg;
import 'package:serverpod_shared/serverpod_shared.dart' show PasswordManager;
import 'package:yaml/yaml.dart';

import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';
import '../support/queue_operator.dart' show operatorToken;
import '../support/shared_cluster.dart';
import '../support/sign_in_seed.dart';

const _timeout = Timeout(Duration(minutes: 4));

const _otherSecret = 'service-key-e2e-other-secret-0123456789ab';

const _address = 'ana@example.test';
const _code = '582614';

void main() {
  final serverDir = Directory.current;

  test('SI28 a missing or short secret', () async {
    final database = await SharedClusterDatabase.create(serverDir);
    try {
      for (final secret in ['', 'a' * 31]) {
        final child = await ChildServer.startOnSharedCluster(
          serverDir: serverDir,
          database: database,
          args: const [
            '--mode',
            'test',
            '--apply-migrations',
            '--process-role',
            'api',
          ],
          environment: {
            ...accessEnvironment,
            'SERVERPOD_SERVICE_SECRET': secret,
          },
        );
        expect(await child.exitCode, 1, reason: child.output);
        expect(child.output, contains('Start refused: serviceSecret'));
        expect(child.output, isNot(contains('Ready to serve')));
        expect(child.output, isNot(contains('Started ')));
        if (secret.isNotEmpty) {
          expect(child.output, isNot(contains(secret)));
          expect(child.output, contains('fewer than 32 characters'));
        } else {
          expect(child.output, contains('is not set'));
        }
      }
    } finally {
      await database.drop();
    }
  }, timeout: _timeout);

  test(
    'SI28e a reset with another secret',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      await api.waitForOutput(RegExp('First-admin setup committed'));
      final pg = await p.connect();
      Future<List<Object?>> state() async => [
        ...(await pg.execute(
          'SELECT rotation, "checkHmac" FROM access_key_check',
        )).single,
        ...(await pg.execute(
          'SELECT generation, "tokenDigest" FROM first_admin',
        )).single,
        await countRows(pg, 'access_event'),
      ];
      final before = await state();
      for (final args in [
        ['end-all-sessions'],
        ['invite', 'ana@example.org', 'viewer'],
        ['first-admin-token'],
      ]) {
        final result = await runAccessCommand(
          p,
          args,
          origin: originOf(api),
          secret: _otherSecret,
        );
        expect(result.exitCode, 1, reason: '$args: ${result.stderr}');
        expect(result.stderr, contains('does not match the key check'));
        expect(
          '${result.stdout}${result.stderr}',
          isNot(contains(_otherSecret)),
        );
        expect(await state(), before, reason: '$args changed the database');
      }
    }),
    timeout: _timeout,
  );
  test(
    'SI28b two processes with different secrets',
    () => withOperatorProcess((p) async {
      final first = await p.startAccess();
      await first.waitForOutput(RegExp('First-admin setup committed'));
      final pg = await p.connect();
      await seedInvitedWithCode(pg, _address, _code);

      final second = await p.startAccess(
        wait: false,
        webServer: false,
        overrides: {
          ...steppedKeyCheck,
          'SERVERPOD_SERVICE_SECRET': _otherSecret,
        },
      );
      await second.waitForOutput(
        RegExp('Not ready: the service secret does not match'),
      );
      for (final probe in ['/startupz', '/readyz']) {
        expect(await second.statusOf(probe), 503, reason: probe);
      }
      final request = await accessRpc(
        second,
        'signIn',
        'requestCode',
        const {'address': _address},
        origin: originOf(second),
      );
      expect(request.status, 503, reason: second.output);
      expect(request.body, isEmpty);
      final machine = await accessRpc(
        second,
        'deadLetter',
        'list',
        const {
          'filter': {'kind': 'raw'},
          'limit': 1,
        },
        bearer: operatorToken,
      );
      expect(accessErrorCode(machine), 'operator_access_denied');

      // Two more reads find the same mismatch; it is logged once.
      stepKeyCheck(second);
      await second.waitForOutput(RegExp('key check read 2 started'));
      stepKeyCheck(second);
      await second.waitForOutput(RegExp('key check read 3 started'));
      expect(
        second.output
            .split('\n')
            .where(
              (line) => line.contains('Not ready: the service secret'),
            ),
        hasLength(1),
        reason: second.output,
      );
      expect(await second.statusOf('/readyz'), 503);

      final entry = await accessRpc(first, 'signIn', 'enterCode', const {
        'address': _address,
        'code': _code,
      }, origin: originOf(first));
      expect(entry.status, 200, reason: first.output);
      expect(entry.setCookie, contains('${sessionCookieName()}=cs1.'));
      for (final child in [first, second]) {
        expect(child.output, isNot(contains(_otherSecret)));
        expect(child.output, isNot(contains(testServiceSecret)));
        expect(child.output, isNot(contains(_code)));
      }
    }),
    timeout: _timeout,
  );

  test(
    'SI28f a code entry inside the check interval',
    () => withOperatorProcess((p) async {
      // The clock is frozen, so the verdict holds however long the reset
      // command takes.
      final api = await p.startAccess(
        overrides: {
          ...steppedKeyCheck,
          'CORRELIA_TEST_KEY_CHECK_STEPS': 'frozen',
        },
      );
      await api.waitForOutput(RegExp('First-admin setup committed'));
      final pg = await p.connect();
      await seedInvitedWithCode(pg, _address, _code);
      expect(await api.statusOf('/readyz'), 200);

      final reset = await runAccessCommand(
        p,
        ['end-all-sessions', '--accept-new-service-secret'],
        origin: originOf(api),
        secret: _otherSecret,
      );
      expect(reset.exitCode, 0, reason: '${reset.stderr}');
      // No check has run since: the process still counts itself ready.
      expect(api.output, isNot(contains('key check read 2 started')));

      final entry = await accessRpc(api, 'signIn', 'enterCode', const {
        'address': _address,
        'code': _code,
      }, origin: originOf(api));
      expect(entry.status, 503, reason: api.output);
      expect(entry.body, isEmpty);
      expect(entry.setCookie, isNull);
      await api.waitForOutput(
        RegExp(r'Sign-in code entry refused: key_mismatch$'),
      );
      expect(api.output, isNot(contains('Sign-in code entry rolled back')));
      expect(await countRows(pg, 'person_session'), 0);
      expect(await api.statusOf('/readyz'), 503);
      expect(api.output, isNot(contains(_code)));
      expect(api.output, isNot(contains(_otherSecret)));
    }),
    timeout: _timeout,
  );

  test('SI28d the secret from several sources', () async {
    // The passwords file's test secret, as Serverpod's loader reads it.
    final file = loadYaml(File('config/passwords.yaml').readAsStringSync());
    final fromFile = PasswordManager(
      runMode: 'test',
    ).loadPasswordsFromMap(file as Map)[serviceSecretKey]!;
    const fromServiceVariable = 'si28d-service-variable-0123456789abcdef';
    const fromPasswordVariable = 'si28d-password-variable-0123456789abcd';
    const allThree = {
      'SERVERPOD_SERVICE_SECRET': fromServiceVariable,
      'SERVERPOD_PASSWORD_serviceSecret': fromPasswordVariable,
    };
    expect({fromFile, fromServiceVariable, fromPasswordVariable}, hasLength(3));
    final loaderPick = PasswordManager(
      runMode: 'test',
    ).loadPasswordsFromMap(file, environment: allThree)[serviceSecretKey];

    final accepted = <String>[];
    for (final recorded in [
      fromFile,
      fromServiceVariable,
      fromPasswordVariable,
    ]) {
      await withOperatorProcess((p) async {
        // The first process records [recorded] and serves the console port.
        final first = await p.startAccess(
          overrides: {'SERVERPOD_SERVICE_SECRET': recorded},
        );
        await first.waitForOutput(RegExp('First-admin setup committed'));
        final origin = originOf(first);
        final pg = await p.connect();
        await seedPerson(pg, 'admin');

        final second = await p.startAccess(
          wait: false,
          overrides: {
            ...allThree,
            'SERVERPOD_ALLOWED_ORIGINS': origin,
            'CORRELIA_TEST_WEB_SERVER': 'off',
          },
        );
        // The key verdict, not the startup line, decides readiness (D24).
        await second.waitForOutput(
          RegExp(
            r'\[correlia\] Key check matches$|'
            'Not ready: the service secret does not match',
          ),
          timeout: null,
        );
        final ready = second.output.contains('Key check matches');
        if (ready) {
          // The other access checks settle within the verdict bound.
          final settled = Stopwatch()..start();
          while (await second.statusOf('/readyz') != 200 &&
              settled.elapsed < const Duration(seconds: 12)) {
            await second
                .waitForOutput(
                  RegExp(r'\[correlia\] '),
                  onlyNew: true,
                  timeout: const Duration(seconds: 1),
                )
                .catchError((Object _) {});
          }
        }
        expect(await second.statusOf('/readyz'), ready ? 200 : 503);

        final invite = await runAccessCommand(
          p,
          ['invite', _address, 'viewer'],
          origin: origin,
          environment: allThree,
        );
        expect(
          invite.exitCode,
          ready ? 0 : 1,
          reason: 'recorded from one source: ${invite.stderr}',
        );
        if (ready) accepted.add(recorded);
        for (final text in [
          first.output,
          second.output,
          '${invite.stdout}${invite.stderr}',
        ]) {
          for (final secret in [
            fromFile,
            fromServiceVariable,
            fromPasswordVariable,
          ]) {
            expect(text, isNot(contains(secret)));
          }
        }
      });
    }
    expect(accepted, hasLength(1));
    expect(accepted.single == loaderPick, isTrue);
  }, timeout: const Timeout(Duration(minutes: 8)));
  test('SI28c changing the secret', () async {
    const newSecret = 'si28c-changed-service-secret-0123456789abc';
    final root = E2eRoot(serverDir, 'service-key-changed-secret');
    // A native install's own server directory: its config and passwords
    // file are its own, the rest is this package.
    final install = Directory(p.join(root.dir.path, 'server'));
    if (install.existsSync()) install.deleteSync(recursive: true);
    install.createSync(recursive: true);
    for (final entry in serverDir.listSync()) {
      final name = p.basename(entry.path);
      if (const {'config', '.serverpod', '.dart_tool', 'test'}.contains(name)) {
        continue;
      }
      Link(p.join(install.path, name)).createSync(entry.absolute.path);
    }
    final config = Directory(p.join(install.path, 'config'))..createSync();
    for (final name in ['generator.yaml', 'test.yaml']) {
      var text = File(p.join('config', name)).readAsStringSync();
      if (name == 'test.yaml') {
        text = text.replaceFirst(
          RegExp(r'\n  dataPath: .*'),
          '\n  dataPath: ${root.pgdata}',
        );
      }
      File(p.join(config.path, name)).writeAsStringSync(text);
    }
    void writeSecret(String secret) =>
        File(p.join(config.path, 'passwords.yaml')).writeAsStringSync(
          "test:\n  database: 'unused'\n  serviceSecret: '$secret'\n",
        );
    writeSecret(testServiceSecret);

    final children = <ChildServer>[];
    final connections = <pg.Connection>[];
    addTearDown(() async {
      for (final c in connections) {
        if (c.isOpen) await c.close();
      }
      // The attached process first, then the one that runs the cluster.
      await tearDownChildren(children.reversed);
      if (install.existsSync()) install.deleteSync(recursive: true);
      root.deleteAfterExit();
    });

    late int webPort;
    late String origin;
    Future<int> Function()? samePorts;
    // The api process that serves the console, and a second api process,
    // with its web server off, on the same embedded cluster.
    // The second starts once [started] has seen the first come up, so it
    // attaches to the cluster the first runs.
    Future<(ChildServer, ChildServer)> startBoth(
      Future<void> Function(ChildServer first) started,
    ) async {
      final first = await ChildServer.start(
        serverDir: install,
        root: root.dir,
        vmArgs: const ['-Dcorrelia.testHooks=true'],
        environment: {'CORRELIA_TEST_KEY_CHECK_TRACE': '1'},
        portPicker: samePorts,
      );
      children.add(first);
      webPort = first.webPort;
      origin = 'http://localhost:$webPort';
      await started(first);
      final second = await ChildServer.start(
        serverDir: install,
        root: root.dir,
        vmArgs: const ['-Dcorrelia.testHooks=true'],
        args: const ['--mode', 'test', '--process-role', 'api'],
        environment: {
          'CORRELIA_TEST_ROOT_LOCK': p.join(root.dir.path, 'second.lock'),
          'CORRELIA_TEST_WEB_SERVER': 'off',
          'CORRELIA_TEST_KEY_CHECK_TRACE': '1',
          'SERVERPOD_ALLOWED_ORIGINS': origin,
        },
      );
      children.add(second);
      return (first, second);
    }

    Future<pg.Connection> connect() async {
      final port = int.parse(root.postmasterPid.readAsLinesSync()[3].trim());
      final connection = await pg.Connection.open(
        pg.Endpoint(
          host: p.relative(p.join(root.dir.path, 'run', '.s.PGSQL.$port')),
          port: port,
          database: 'correlia_test',
          username: 'postgres',
          isUnixSocket: true,
        ),
        settings: const pg.ConnectionSettings(sslMode: pg.SslMode.disable),
      );
      connections.add(connection);
      return connection;
    }

    Future<void> stopBoth() async {
      for (final child in children.reversed.toList()) {
        await child.closeStdin();
        children.remove(child);
      }
    }

    // Before the change: both ready, with a session and a live code.
    var (first, second) = await startBoth((first) => first.waitUntilReady());
    await second.waitForOutput(RegExp(r'\[correlia\] Ready to serve$'));
    final ports = [first.apiPort, first.webPort, first.insightsPort];
    var db = await connect();
    final admin = await seedPerson(db, 'admin');
    await seedInvitedWithCode(db, _address, _code);
    final listed = await accessRpc(
      first,
      'people',
      'list',
      const {'limit': 1},
      origin: origin,
      cookie: sessionCookie(admin),
      handle: admin.handle,
    );
    expect(listed.status, 200, reason: first.output);
    await db.close();

    // The secret changes in the passwords file; both processes restart on
    // the same console origin and wait as not ready.
    await stopBoth();
    writeSecret(newSecret);
    var next = 0;
    samePorts = () async => ports[next++ % ports.length];
    final notReady = RegExp('Not ready: the service secret does not match');
    (first, second) = await startBoth(
      (first) => first.waitForOutput(notReady, timeout: null),
    );
    for (final child in [first, second]) {
      await child.waitForOutput(notReady, timeout: null);
      expect(await child.statusOf('/readyz'), 503, reason: child.output);
    }
    expect(first.webPort, webPort);

    // One flagged reset; the clock runs from before it starts.
    final sinceReset = Stopwatch()..start();
    final out = StreamController<List<int>>();
    final text = out.stream.transform(utf8.decoder).join();
    final sink = IOSink(out.sink);
    final status = await runAccessCommandLine(
      [
        'access',
        'end-all-sessions',
        '--accept-new-service-secret',
        '--mode',
        'test',
      ],
      environment: {'SERVERPOD_ALLOWED_ORIGINS': origin},
      out: sink,
      err: sink,
      serverDir: install.path,
    );
    await sink.close();
    expect(status, 0, reason: await text);

    for (final child in [first, second]) {
      await child.waitForOutput(
        RegExp('First-admin setup committed for rotation'),
        timeout: null,
      );
    }
    expect(sinceReset.elapsed, lessThanOrEqualTo(const Duration(seconds: 17)));
    for (final child in [first, second]) {
      expect(await child.statusOf('/readyz'), 200, reason: child.output);
      // Ready after the first matching read, then the setup.
      final lines = child.output.split('\n');
      final match = lines.indexWhere(
        (line) =>
            RegExp(r'key check read \d+ started \d+ match$').hasMatch(line),
      );
      final setup = lines.indexWhere(
        (line) => line.contains('First-admin setup committed for rotation'),
      );
      expect(match, isNonNegative, reason: child.output);
      expect(match, lessThan(setup), reason: child.output);
    }

    // Earlier sessions and codes no longer work; a new code signs in.
    db = await connect();
    for (final name in [
      sessionCookieName(),
      sessionCookieName(newSecret),
    ]) {
      final reply = await accessRpc(
        first,
        'people',
        'list',
        const {'limit': 1},
        origin: origin,
        cookie: sessionCookie(admin, name),
        handle: admin.handle,
      );
      expect(reply.status, 401, reason: name);
    }
    final sessions = await countRows(db, 'person_session');
    final old = await accessRpc(first, 'signIn', 'enterCode', const {
      'address': _address,
      'code': _code,
    }, origin: origin);
    expect(old.setCookie, isNull, reason: old.body);
    expect(await countRows(db, 'person_session'), sessions);

    const fresh = 'ben@example.test';
    await seedInvitedWithCode(db, fresh, '730195', secret: newSecret);
    final entry = await accessRpc(first, 'signIn', 'enterCode', const {
      'address': fresh,
      'code': '730195',
    }, origin: origin);
    expect(entry.status, 200, reason: first.output);
    expect(entry.setCookie, contains('${sessionCookieName(newSecret)}=cs1.'));

    for (final child in [first, second]) {
      for (final secret in [testServiceSecret, newSecret, _code, '730195']) {
        expect(child.output, isNot(contains(secret)));
      }
    }
    expect(await text, isNot(contains(newSecret)));
  }, timeout: const Timeout(Duration(minutes: 6)));
}
