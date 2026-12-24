@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:path/path.dart' as p;
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../../tool/demo/operator.dart';
import '../../tool/demo/private_server.dart';
import '../../tool/demo/run_directory.dart';

const _startup = Duration(seconds: 60);

Future<int> _port() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final number = socket.port;
  await socket.close();
  return number;
}

void main() {
  final serverRoot = Directory.current.absolute;
  final helper = File(p.join(serverRoot.path, 'tool', 'demo', 'demo_os.py'));
  late Directory checkout;
  late DemoRun run;
  late DemoServer server;
  final children = <DemoChild>[];

  setUp(() async {
    checkout = createPrivateTree();
    run = await DemoRun.reserve(checkout, helper: helper);
    server = DemoServer(run, serverRoot);
  });

  tearDown(() async {
    for (final child in children.reversed) {
      await child.stop();
    }
    children.clear();
    await run.release();
    checkout.deleteSync(recursive: true);
  });

  /// The alerts of [ready], which gives them only to a signed-in person.
  Future<List<AlertView>> alerts(
    DemoServerSession ready,
    DemoMailbox mail,
  ) async {
    await expectLater(
      ready.rpc.alertConsole.snapshot(),
      throwsA(isA<ServerpodClientUnauthorized>()),
    );
    await DemoOperator.signIn(ready, mail, limit: const Duration(minutes: 5));
    return (await ready.rpc.alertConsole.snapshot()).alerts;
  }

  Future<DemoChild> launch(String attempt, DemoPorts ports) async {
    final child = await server.launch(attempt, ports, ProcessRole.api);
    children.add(child);
    return child;
  }

  File record(String attempt, String kind) =>
      File(p.join(run.directory.path, 'attempts', '$attempt.$kind'));

  test(
    'A server killed before the postmaster PID is published blocks reuse',
    () async {
      final gatePath = p.join(run.directory.path, 'pre-postmaster-gate');
      final gate = await File(gatePath).open(mode: FileMode.append);
      await gate.lock();
      addTearDown(gate.close);
      final child = await run.launch(
        'before-pg',
        DemoLaunchMode.server,
        Platform.resolvedExecutable,
        [
          p.join(
            serverRoot.path,
            'test',
            'support',
            'enrichment_demo_launch_gate.dart',
          ),
          gatePath,
          ...run.serverArguments('before-pg'),
          '${await _port()}',
          '${await _port()}',
          '${await _port()}',
          '--process-role=api',
        ],
      );
      children.add(child);
      await child.waitForLine(RegExp(r'^before-postmaster$'));
      expect(record('before-pg', 'start').existsSync(), isTrue);
      final postmaster = File(
        p.join(run.directory.path, 'pgdata', 'postmaster.pid'),
      );
      expect(postmaster.existsSync(), isFalse);
      final identity = child.targetIdentity!;
      final killed = await Process.run('/usr/bin/python3', [
        '-I',
        '-B',
        '-c',
        '''
import os, signal, sys
pid = int(sys.argv[1])
fd = os.pidfd_open(pid)
try:
    with open(f'/proc/{pid}/stat', 'rb') as current:
        assert int(current.read().rsplit(b')', 1)[1].split()[19]) == int(sys.argv[2])
    signal.pidfd_send_signal(fd, signal.SIGKILL)
finally:
    os.close(fd)
''',
        '${identity.pid}',
        '${identity.started}',
      ]);
      expect(killed.exitCode, 0, reason: '${killed.stderr}');
      expect(await child.exited, 137);
      expect(postmaster.existsSync(), isFalse);
      expect(record('before-pg', 'stop').existsSync(), isFalse);
      await expectLater(
        server.launch('replacement', (
          api: await _port(),
          web: await _port(),
          insights: await _port(),
        ), ProcessRole.api),
        throwsStateError,
      );
      expect(record('replacement', 'start').existsSync(), isFalse);
      await run.release();
      expect(
        (await DemoRun.sweep(
          checkout,
          helper: helper,
          id: run.id,
        )).retained[run.id],
        contains('before-pg'),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'A stopped ready server without its clean receipt refuses cluster reuse',
    () async {
      final bundle = Directory(p.join(run.directory.path, 'console'))
        ..createSync();
      File(p.join(bundle.path, 'index.html')).writeAsStringSync('demo');
      File(
        p.join(bundle.path, 'assets', 'assets', 'config.json'),
      ).createSync(recursive: true);
      final ready = await server.startReady(
        'ready',
        ProcessRole.api,
        consoleDirectory: bundle,
        checkMode: true,
      );
      children.add(ready.child);
      expect(await ready.child.stop(), 0);
      final clean = record('ready-a1', 'stop');
      final receipt = clean.readAsStringSync();
      clean.writeAsStringSync(receipt.replaceFirst('ready-a1', 'unrelated'));
      await expectLater(
        server.verifyStopped('ready-a1', ready.child),
        throwsStateError,
      );
      clean.deleteSync();
      await expectLater(
        server.verifyStopped('ready-a1', ready.child),
        throwsStateError,
      );
      await expectLater(
        server.launch('replacement', (
          api: await _port(),
          web: await _port(),
          insights: await _port(),
        ), ProcessRole.api),
        throwsStateError,
      );
      await run.release();
      final sweep = await DemoRun.sweep(checkout, helper: helper, id: run.id);
      expect(sweep.retained[run.id], contains('ready-a1'));
      expect(record('replacement', 'start').existsSync(), isFalse);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'Killing the parent after the real candidate leaves the root unverified',
    () async {
      final marker = File(p.join(checkout.path, 'candidate-ready'));
      final log = File(p.join(checkout.path, 'candidate.log'));
      final files = StreamIterator(checkout.watch());
      addTearDown(files.cancel);
      var next = files.moveNext();
      final owner = await Process.start('/bin/sh', [
        '-c',
        r'log=$1; shift; exec "$@" >"$log" 2>&1',
        'sh',
        log.path,
        Platform.resolvedExecutable,
        p.join(
          serverRoot.path,
          'test',
          'support',
          'enrichment_demo_candidate_parent.dart',
        ),
        checkout.path,
        serverRoot.path,
        marker.path,
      ]);
      addTearDown(() async {
        owner.kill(ProcessSignal.sigkill);
        await owner.exitCode;
      });
      while (!marker.existsSync()) {
        final event = await Future.any([
          next,
          owner.exitCode.then((_) => false),
        ]).timeout(_startup);
        expect(
          event,
          isTrue,
          reason: log.existsSync() ? log.readAsStringSync() : null,
        );
        next = files.moveNext();
      }
      final id = marker.readAsStringSync();
      expect(owner.kill(ProcessSignal.sigkill), isTrue);
      expect(await owner.exitCode, -9);
      final sweep = await DemoRun.sweep(checkout, helper: helper, id: id);
      expect(sweep.retained[id], contains('candidate'));
      final attempts = p.join(
        checkout.path,
        '.serverpod',
        'demo',
        id,
        'attempts',
      );
      expect(File(p.join(attempts, 'candidate.rollback')).existsSync(), isTrue);
      expect(
        File(p.join(attempts, 'candidate.verified')).existsSync(),
        isFalse,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'Real cached rethrow creates final rollback proof before replacement',
    () async {
      final thief = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(thief.close);
      var thiefBytes = 0;
      final strangers = <Socket>[];
      final incoming = thief.listen((socket) {
        strangers.add(socket);
        socket.listen((bytes) => thiefBytes += bytes.length);
      });
      addTearDown(() async {
        await incoming.cancel();
        for (final socket in strangers) {
          socket.destroy();
        }
      });

      final firstPorts = (
        api: thief.port,
        web: await _port(),
        insights: await _port(),
      );
      final first = await launch('first', firstPorts);
      expect(await first.exited.timeout(_startup), isNot(0));
      expect(record('first', 'stop').existsSync(), isFalse);
      expect(
        record('first', 'rollback').existsSync(),
        isTrue,
        reason: first.stderrFile.readAsStringSync(),
      );
      expect(record('first', 'verified').existsSync(), isFalse);
      expect(await server.verifyStopped('first', first), (
        clean: false,
        bindPort: thief.port,
        intentional: false,
      ));
      expect(record('first', 'verified').existsSync(), isTrue);
      expect(record('second', 'start').existsSync(), isFalse);
      final second = await launch('second', (
        api: await _port(),
        web: firstPorts.web,
        insights: firstPorts.insights,
      ));
      await second.waitForLine(RegExp('Ready to serve'), diagnostic: true);
      expect(await second.stop(), 0);
      expect(await server.verifyStopped('second', second), (
        clean: true,
        bindPort: null,
        intentional: false,
      ));
      expect(thiefBytes, 0);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test('A startup failure after cancellation still fails the demo', () async {
    final cancellationRun = await DemoRun.reserve(
      checkout,
      helper: File(
        p.join(
          serverRoot.path,
          'test',
          'support',
          'enrichment_demo_late_adoption.py',
        ),
      ),
    );
    addTearDown(cancellationRun.release);
    final bundle = Directory(p.join(cancellationRun.directory.path, 'console'))
      ..createSync();
    File(
      p.join(bundle.path, 'assets', 'assets', 'config.json'),
    ).createSync(recursive: true);
    final started = File(
      p.join(cancellationRun.directory.path, 'startup-in-flight'),
    );
    await expectLater(
      DemoServer(cancellationRun, serverRoot).startReady(
        'cancel-failure',
        ProcessRole.api,
        consoleDirectory: bundle,
        checkMode: false,
        stopRequested: started.existsSync,
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          allOf(
            contains('exited with 1 before readiness'),
            contains('ingest bootstrap fixture failed after EOF'),
          ),
        ),
      ),
    );
    await cancellationRun.release();
    final report = await DemoRun.sweep(
      checkout,
      helper: helper,
      id: cancellationRun.id,
    );
    expect(report.removed, contains(cancellationRun.id));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'Readiness retries an occupied web port without sending HTTP to it',
    () async {
      final thief = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      var thiefBytes = 0;
      final sockets = <Socket>[];
      final incoming = thief.listen((socket) {
        sockets.add(socket);
        socket.listen((bytes) {
          thiefBytes += bytes.length;
          socket.destroy();
        });
      });
      addTearDown(() async {
        await incoming.cancel();
        await thief.close();
        for (final socket in sockets) {
          socket.destroy();
        }
      });
      final mail = await DemoMailbox.start();
      addTearDown(mail.close);
      final bundle = Directory(p.join(run.directory.path, 'console'))
        ..createSync();
      File(p.join(bundle.path, 'index.html')).writeAsStringSync('demo');
      File(
        p.join(bundle.path, 'assets', 'assets', 'config.json'),
      ).createSync(recursive: true);
      var selections = 0;
      final ready = await server.startReady(
        'web-collision',
        ProcessRole.api,
        consoleDirectory: bundle,
        checkMode: true,
        startupLimit: const Duration(minutes: 5),
        mailPort: mail.port,
        pickPortsForTest: () async => (
          api: await _port(),
          web: ++selections == 1 ? thief.port : await _port(),
          insights: await _port(),
        ),
      );
      children.add(ready.child);
      expect(selections, 2);
      expect(ready.web.port, isNot(thief.port));
      expect(record('web-collision-a1', 'stop').existsSync(), isTrue);
      expect(record('web-collision-a1', 'rollback').existsSync(), isFalse);
      expect(await alerts(ready, mail), isEmpty);
      expect(await ready.stop(), 0);
      expect(thiefBytes, 0);
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );

  test(
    'Lost API port serves the final asset and the generated RPC uses that API',
    () async {
      final thief = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      var thiefBytes = 0;
      final sockets = <Socket>[];
      final incoming = thief.listen((socket) {
        sockets.add(socket);
        socket.listen((bytes) => thiefBytes += bytes.length);
      });
      addTearDown(() async {
        await incoming.cancel();
        await thief.close();
        for (final socket in sockets) {
          socket.destroy();
        }
      });
      final mail = await DemoMailbox.start();
      addTearDown(mail.close);
      final bundle = Directory(p.join(run.directory.path, 'console'))
        ..createSync();
      File(p.join(bundle.path, 'index.html')).writeAsStringSync('demo');
      final config =
          File(p.join(bundle.path, 'assets', 'assets', 'config.json'))
            ..createSync(recursive: true)
            ..writeAsStringSync('{"apiUrl":"http://127.0.0.1:42/"}');
      final web = await _port();
      final insights = await _port();
      var selected = 0;
      final ready = await server.startReady(
        'retry',
        ProcessRole.api,
        consoleDirectory: bundle,
        checkMode: true,
        startupLimit: const Duration(minutes: 5),
        mailPort: mail.port,
        pickPortsForTest: () async => (
          api: ++selected == 1 ? thief.port : await _port(),
          web: web,
          insights: insights,
        ),
      );
      children.add(ready.child);
      expect(ready.api.port, isNot(thief.port));
      expect((ready.api.host, ready.web.host), ('127.0.0.1', '127.0.0.1'));
      expect(jsonDecode(config.readAsStringSync()), {
        'apiUrl': 'http://localhost:${ready.api.port}/',
      });
      expect(record('retry-a1', 'verified').existsSync(), isTrue);
      expect(await alerts(ready, mail), isEmpty);
      expect(await ready.stop(), 0);
      expect(thiefBytes, 0);
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );

  for (final (kind, contents) in [
    ('missing', null),
    ('invalid', 'not valid JSON'),
    ('stale', '{"apiUrl":"http://localhost:42/"}'),
    ('IPv4-only on the correct port', null),
  ]) {
    test(
      'Readiness rejects a served asset that is $kind',
      () async {
        final bundle = Directory(p.join(run.directory.path, 'console'))
          ..createSync();
        File(p.join(bundle.path, 'index.html')).writeAsStringSync('demo');
        final config = File(
          p.join(bundle.path, 'assets', 'assets', 'config.json'),
        )..createSync(recursive: true);
        await expectLater(
          server
              .startReady(
                'asset',
                ProcessRole.api,
                consoleDirectory: bundle,
                checkMode: true,
                beforeConsoleProbeForTest: () {
                  if (kind == 'IPv4-only on the correct port') {
                    final asset =
                        jsonDecode(config.readAsStringSync())
                            as Map<String, Object?>;
                    final url = Uri.parse(asset['apiUrl']! as String);
                    config.writeAsStringSync(
                      jsonEncode({
                        'apiUrl': '${url.replace(host: '127.0.0.1')}',
                      }),
                    );
                  } else if (contents == null) {
                    config.deleteSync();
                  } else {
                    config.writeAsStringSync(contents);
                  }
                },
              )
              .then((session) {
                children.add(session.child);
                return session;
              }),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              startsWith('The served console asset'),
            ),
          ),
        );
        expect(record('asset-a1', 'stop').existsSync(), isTrue);
        expect(record('asset-a1', 'tree').existsSync(), isTrue);
        expect(
          File(
            p.join(run.directory.path, 'pgdata', 'postmaster.pid'),
          ).existsSync(),
          isFalse,
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }

  test(
    'Private boot ignores checkout settings and inherited destinations',
    () async {
      final decoy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      var decoyConnections = 0;
      final subscription = decoy.listen((socket) {
        decoyConnections++;
        socket.destroy();
      });
      addTearDown(subscription.cancel);
      final wrongData = p.join(checkout.path, 'elsewhere');
      final fixtureServer = Directory(p.join(checkout.path, 'correlia_server'))
        ..createSync();
      Link(p.join(checkout.path, '.dart_tool')).createSync(
        p.join(serverRoot.parent.path, '.dart_tool'),
      );
      Link(p.join(checkout.path, 'correlia_client')).createSync(
        p.join(serverRoot.parent.path, 'correlia_client'),
      );
      for (final input in ['lib', 'tool', 'migrations', 'schema']) {
        Link(p.join(fixtureServer.path, input)).createSync(
          p.join(serverRoot.path, input),
        );
      }
      server = DemoServer(
        run,
        fixtureServer,
        parentEnvironmentForTest: {
          ...Platform.environment,
          'SERVERPOD_DATABASE_HOST': '127.0.0.1',
          'SERVERPOD_DATABASE_PORT': '${decoy.port}',
          'SERVERPOD_DATABASE_DATA_PATH': wrongData,
          'SERVERPOD_REDIS_ENABLED': 'true',
          'SERVERPOD_REDIS_HOST': '127.0.0.1',
          'SERVERPOD_REDIS_PORT': '${decoy.port}',
          'CORRELIA_INGEST_CONFIG': p.join(checkout.path, 'wrong-ingest.yaml'),
        },
      );
      final wrongConfig = Directory(p.join(fixtureServer.path, 'config'))
        ..createSync();
      File(p.join(wrongConfig.path, 'development.yaml')).writeAsStringSync(
        'database: {host: 127.0.0.1, port: ${decoy.port}, user: decoy, name: decoy}\n'
        'redis: {enabled: true, host: 127.0.0.1, port: ${decoy.port}}\n',
      );
      final wrongPassword = File(p.join(wrongConfig.path, 'passwords.yaml'))
        ..writeAsStringSync('development: {database: wrong}\n');
      final child = await launch('private', (
        api: await _port(),
        web: await _port(),
        insights: await _port(),
      ));
      await child.waitForLine(RegExp('Ready to serve'), diagnostic: true);
      final data = p.join(run.directory.path, 'pgdata');
      final databasePort = int.parse(
        File(p.join(data, 'postmaster.pid')).readAsLinesSync()[3],
      );
      final passwords =
          jsonDecode(
                File(
                  p.join(run.directory.path, 'config', 'passwords.yaml'),
                ).readAsStringSync(),
              )
              as Map<String, Object?>;
      final password =
          (passwords['development']! as Map<String, Object?>)['database']!
              as String;
      expect(password, isNot('wrong'));
      final db = await Connection.open(
        Endpoint(
          host: p.join(run.directory.path, 'run', '.s.PGSQL.$databasePort'),
          port: databasePort,
          database: 'correlia',
          username: 'postgres',
          password: password,
          isUnixSocket: true,
        ),
        settings: const ConnectionSettings(sslMode: SslMode.disable),
      );
      try {
        final evidence = await db.execute(
          "SELECT current_setting('data_directory'), current_setting('listen_addresses'), "
          "inet_server_addr()::text, to_regclass('serverpod_future_call')::text, "
          "to_regclass('raw_inbox')::text",
        );
        expect(evidence.single.toList(), [
          data,
          '',
          null,
          'serverpod_future_call',
          'raw_inbox',
        ]);
      } finally {
        await db.close();
      }
      expect(await child.stop(), 0);
      expect((await server.verifyStopped('private', child)).clean, isTrue);
      expect(Directory(wrongData).existsSync(), isFalse);
      expect(
        wrongPassword.readAsStringSync(),
        'development: {database: wrong}\n',
      );
      expect(decoyConnections, 0);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'A later sweep keeps a bind rollback candidate without final proof',
    () async {
      final thief = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(thief.close);
      final first = await launch('first', (
        api: thief.port,
        web: await _port(),
        insights: await _port(),
      ));
      expect(await first.exited.timeout(_startup), isNot(0));
      expect(
        record('first', 'rollback').existsSync(),
        isTrue,
        reason: first.stderrFile.readAsStringSync(),
      );
      expect(record('first', 'verified').existsSync(), isFalse);
      final candidate = record('first', 'rollback');
      final original = candidate.readAsStringSync();
      final proof = jsonDecode(original) as Map<String, Object?>;
      final launchEvidence = proof['launch']! as Map<String, Object?>;
      final witness = proof['witness']! as Map<String, Object?>;
      final pgPort = witness['pgPort']! as int;
      Future<void> rejects() async {
        await expectLater(
          server.verifyStopped('first', first),
          throwsStateError,
        );
        expect(record('first', 'verified').existsSync(), isFalse);
        expect(record('second', 'start').existsSync(), isFalse);
      }

      for (final corrupted in [
        {
          ...proof,
          'launch': {...launchEvidence, 'started': 1},
        },
        {...proof, 'witness': null},
        {
          ...proof,
          'witness': {...witness, 'pgPid': pid},
        },
      ]) {
        candidate.writeAsStringSync('${jsonEncode(corrupted)}\n');
        await rejects();
      }
      candidate.writeAsStringSync(original);
      final liveSocket = File(
        p.join(run.directory.path, 'run', '.s.PGSQL.$pgPort.lock'),
      )..writeAsStringSync('unremoved socket lock');
      await rejects();
      liveSocket.deleteSync();
      await expectLater(
        server.launch('second', (
          api: await _port(),
          web: await _port(),
          insights: await _port(),
        ), ProcessRole.api),
        throwsStateError,
      );
      await run.release();
      final sweep = await DemoRun.sweep(checkout, helper: helper, id: run.id);
      expect(sweep.retained, contains(run.id));
      expect(record('first', 'rollback').existsSync(), isTrue);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
