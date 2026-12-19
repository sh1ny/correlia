@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/icinga2_stream_child.dart';
import '../support/shared_cluster.dart';

void main() {
  test(
    'EOF stops a ready embedded server and its postmaster',
    () async {
      final serverDir = Directory.current;
      final root = E2eRoot(serverDir, 'shutdown-ready-on-eof');
      final child = await ChildServer.start(
        serverDir: serverDir,
        root: root.dir,
      );
      try {
        await child.waitForReadyEvent();
        final postmaster = int.parse(
          root.postmasterPid.readAsLinesSync().first,
        );
        final processDir = Directory('/proc/$postmaster');
        expect(processDir.existsSync(), isTrue);
        expect(await child.closeStdin(deadline: null), 0, reason: child.output);
        expect(processDir.existsSync(), isFalse);
        expect(root.postmasterPid.existsSync(), isFalse);
        expect(await child.statusOf('/startupz'), isNull);
        final output = child.output;
        expect(RegExp('Stopped console').allMatches(output), hasLength(1));
        expect(
          output.indexOf('Stopped console'),
          lessThan(
            output.indexOf('SERVERPOD shutdown completed'),
          ),
        );
      } finally {
        await tearDownChildren([child], root: root);
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'EOF acknowledgement precedes release of the port or subsystem gate',
    () async {
      final serverDir = Directory.current;
      for (final (step, fails) in [
        ('port', false),
        ('subsystem', false),
        ('subsystem', true),
      ]) {
        final database = await SharedClusterDatabase.create(serverDir);
        final scratch = Directory.systemTemp.createTempSync('correlia-start-');
        final path = p.join(scratch.path, 'start');
        final gate = File(path).openSync(mode: FileMode.write);
        await gate.lock();
        ChildServer? child;
        Future<int>? closed;
        try {
          child = await ChildServer.startOnSharedCluster(
            serverDir: serverDir,
            database: database,
            environment: {
              'CORRELIA_TEST_${step.toUpperCase()}_START_GATE': path,
              if (fails) 'CORRELIA_TEST_FAIL_START_GATE': '1',
            },
          );
          await child.waitForOutput(
            RegExp('test $step start gate: waiting|Ready to serve'),
            timeout: null,
          );
          expect(child.output, contains('test $step start gate: waiting'));
          closed = child.closeStdin(deadline: null);
          await child.waitForOutput(
            RegExp('Recorded stdin EOF|SERVERPOD shutdown completed'),
            timeout: null,
          );
          expect(child.output, contains('Recorded stdin EOF'));
          expect(child.output, isNot(contains('test $step start gate: open')));
        } finally {
          await gate.close();
          try {
            if (child != null) {
              final code = await (closed ?? child.closeStdin());
              if (closed != null) {
                final output = child.output;
                expect(code, fails ? 1 : 0, reason: output);
                expect(output, isNot(contains('Ready to serve')));
                expect(output, isNot(contains('Started console')));
                if (fails) {
                  expect(output, contains('injected start gate failure'));
                } else if (step == 'subsystem') {
                  expect(
                    RegExp('Stopped test-start-gate').allMatches(output),
                    hasLength(1),
                    reason: output,
                  );
                }
              }
            }
          } finally {
            scratch.deleteSync(recursive: true);
            await database.drop();
          }
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );

  test(
    'Serverpod bind failure after EOF reaches ordered shutdown',
    () async {
      final serverDir = Directory.current;
      final database = await SharedClusterDatabase.create(serverDir);
      addTearDown(database.drop);
      final scratch = Directory.systemTemp.createTempSync('correlia-bind-eof-');
      addTearDown(() => scratch.deleteSync(recursive: true));
      final gatePath = p.join(scratch.path, 'start');
      final held = await ServerSocket.bind(InternetAddress.anyIPv6, 0);
      addTearDown(held.close);
      final gate = File(gatePath).openSync(mode: FileMode.write);
      await gate.lock();
      var gateClosed = false;
      ChildServer? child;
      try {
        var index = 0;
        child = await ChildServer.startOnSharedCluster(
          serverDir: serverDir,
          database: database,
          portPicker: () async => ++index == 2 ? held.port : 0,
          environment: {'CORRELIA_TEST_PORT_START_GATE': gatePath},
        );
        await child.waitForOutput(
          RegExp('test port start gate: waiting'),
          timeout: null,
        );
        final stopped = child.closeStdin(deadline: null);
        await child.waitForOutput(RegExp('Recorded stdin EOF'), timeout: null);
        expect(child.output, isNot(contains('test port start gate: open')));
        await gate.close();
        gateClosed = true;

        expect(await stopped, 1, reason: child.output);
        final output = child.output;
        expect(child.attempts, 1);
        expect(
          output,
          contains(
            'listener bind failed: web port ${held.port} address_in_use',
          ),
        );
        expect(output, isNot(contains('Ready to serve')));
        expect(output, isNot(contains('Started console')));
        final failure = output.indexOf('Failed to start serverpod');
        expect(
          failure,
          greaterThan(output.indexOf('Recorded stdin EOF')),
          reason: output,
        );
        final shutdown = RegExp(
          'SERVERPOD initiating shutdown',
        ).allMatches(output).single;
        expect(shutdown.start, greaterThan(failure), reason: output);
        expect(
          output.indexOf('SERVERPOD shutdown completed'),
          greaterThan(shutdown.end),
          reason: output,
        );
      } finally {
        if (!gateClosed) {
          await gate.close();
        }
        if (child != null) {
          await tearDownChildren([child]);
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SIGTERM during EOF shutdown waits for the same subsystem stop',
    () async {
      final serverDir = Directory.current;
      final database = await SharedClusterDatabase.create(serverDir);
      final scratch = Directory.systemTemp.createTempSync('correlia-stop-');
      final path = p.join(scratch.path, 'stop');
      final gate = File(path).openSync(mode: FileMode.write);
      await gate.lock();
      ChildServer? child;
      Future<int>? eof;
      Future<int>? signal;
      try {
        child = await ChildServer.startOnSharedCluster(
          serverDir: serverDir,
          database: database,
          environment: {
            'CORRELIA_TEST_STOP_GATE': path,
            'CORRELIA_TEST_STOP_PROBE': '1',
          },
        );
        await child.waitForReadyEvent();
        eof = child.closeStdin(deadline: null);
        await child.waitForOutput(RegExp('test gate: waiting'), timeout: null);
        signal = child.stop(deadline: null);
        await child.waitForOutput(
          RegExp(r'SIGTERM \(15\) received'),
          timeout: null,
        );
      } finally {
        await gate.close();
        try {
          if (child != null) {
            if (eof == null || signal == null) {
              await child.closeStdin();
            } else {
              expect(await eof, 0, reason: child.output);
              expect(await signal, 0, reason: child.output);
              final output = child.output;
              for (final step in [
                'SERVERPOD initiating shutdown',
                'test gate: open',
                'test probe: ${database.name} ',
                'Stopped test-stop-hooks',
                'Stopped console',
                'SERVERPOD shutdown completed',
              ]) {
                expect(step.allMatches(output), hasLength(1), reason: output);
              }
              expect(
                output.indexOf('test probe:'),
                lessThan(output.indexOf('Stopped console')),
              );
            }
          }
        } finally {
          scratch.deleteSync(recursive: true);
          await database.drop();
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'Closed stdin does not stop a server without opt-in',
    () async {
      final serverDir = Directory.current;
      final database = await SharedClusterDatabase.create(serverDir);
      ChildServer? child;
      try {
        child = await ChildServer.startOnSharedCluster(
          serverDir: serverDir,
          database: database,
          executable: '/usr/bin/env',
          args: [
            '-u',
            'CORRELIA_EXIT_ON_STDIN_CLOSE',
            Platform.resolvedExecutable,
            'bin/main.dart',
            '--mode',
            'test',
            '--apply-migrations',
          ],
        );
        final closed = child.closeStdin(deadline: null);
        await child.waitForOutput(RegExp('Ready to serve'), timeout: null);
        expect(await child.statusOf('/startupz'), 200, reason: child.output);
        expect(await child.stop(deadline: null), 0, reason: child.output);
        expect(await closed, 0);
      } finally {
        if (child != null && !child.hasExited) await child.stop();
        await database.drop();
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'SIGTERM stops subsystems before the pool closes and exits 0',
    () async {
      final serverDir = Directory.current;
      final database = await SharedClusterDatabase.create(serverDir);
      ChildServer? child;
      try {
        child = await ChildServer.startOnSharedCluster(
          serverDir: serverDir,
          database: database,
          environment: {'CORRELIA_TEST_STOP_PROBE': '1'},
        );
        await child.waitForReadyEvent();

        expect(await child.stop(deadline: null), 0, reason: child.output);
        final lines = child.output.split('\n');
        int indexOf(Pattern pattern) =>
            lines.indexWhere((line) => line.contains(pattern));

        final probeStopped = indexOf('Stopped test-stop-hooks');
        final consoleStopped = indexOf('Stopped console');
        final probed = indexOf('test probe: ${database.name} ');
        final completed = indexOf('SERVERPOD shutdown completed');
        expect(
          [probed, probeStopped, consoleStopped, completed],
          everyElement(isNonNegative),
          reason: child.output,
        );
        expect(
          probed,
          lessThan(probeStopped),
          reason: 'the query ran while the subsystem was stopping',
        );
        expect(
          probeStopped,
          lessThan(consoleStopped),
          reason: 'subsystems stop in reverse start order',
        );
        expect(
          consoleStopped,
          lessThan(completed),
          reason: 'subsystems stopped before shutdown completed',
        );
        expect(
          lines[probed],
          contains(p.join(serverDir.path, '.serverpod', 'test', 'pgdata')),
          reason: 'the child used the shared cluster, not its own',
        );
        expect(child.output, isNot(contains('test probe failed')));
      } finally {
        if (child != null && !child.hasExited) await child.closeStdin();
        await database.drop();
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  for (final condition in ['free', 'locked', 'unreachable']) {
    test(
      'SIGTERM with live Event Streams and $condition lease database',
      () async {
        final fixture = await Icinga2StreamChild.create();
        final child = await fixture.start(role: 'worker', revision: 1);
        await fixture.waitState('connected');
        final db = fixture.db;
        final leaseExpiry = (await db.execute(
          'SELECT "expiresAt" FROM icinga2_stream_lease',
        )).single.single;
        final locked = Completer<void>();
        final unlock = Completer<void>();
        final lock = condition == 'locked'
            ? db.runTx((tx) async {
                await tx.execute(
                  'SELECT 1 FROM icinga2_stream_lease FOR UPDATE',
                );
                locked.complete();
                await unlock.future;
              })
            : null;
        Connection? control;
        Connection? observer;
        try {
          if (lock != null) await locked.future;
          if (condition == 'unreachable') {
            final owned = fixture.cluster;
            expect(owned.name, matches(RegExp(r'^[a-z0-9_]+$')));
            final socket = socketHostFor(
              owned.socketPath,
              workingDirectory: Directory.current.path,
            );
            control = await Connection.open(
              Endpoint(
                host: socket,
                port: owned.port,
                database: 'postgres',
                username: 'postgres',
                isUnixSocket: true,
              ),
              settings: const ConnectionSettings(sslMode: SslMode.disable),
            );
            await control.execute(
              'ALTER DATABASE "${owned.name}" WITH ALLOW_CONNECTIONS false',
            );
            // Disconnect only Correlia's owned per-test database, never other sessions.
            await control.execute(
              Sql.named('''
            SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname=@owned
          '''),
              parameters: {'owned': owned.name},
            );
          }
          expect(
            await child.stop(deadline: null),
            condition == 'unreachable' ? 1 : 0,
            reason: child.output,
          );
          await fixture.upstream.waitForDisconnects(1);
          final output = child.output;
          final stopped = output.indexOf(
            condition == 'free' ? ' stopped' : ' lease expires',
            output.indexOf('icinga2-stream source='),
          );
          final workers = output.indexOf(
            condition == 'unreachable'
                ? 'Failed to stop ingest-workers'
                : 'Stopped ingest-workers',
          );
          expect(stopped, isNonNegative, reason: output);
          expect(workers, greaterThan(stopped), reason: output);
          expect(
            output.indexOf('SERVERPOD shutdown completed'),
            greaterThan(workers),
            reason: output,
          );
        } finally {
          unlock.complete();
          await lock;
          if (control != null) {
            final owned = fixture.cluster;
            try {
              await control.execute(
                'ALTER DATABASE "${owned.name}" WITH ALLOW_CONNECTIONS true',
              );
              observer = await Connection.open(
                Endpoint(
                  host: socketHostFor(
                    owned.socketPath,
                    workingDirectory: Directory.current.path,
                  ),
                  port: owned.port,
                  database: owned.name,
                  username: 'postgres',
                  isUnixSocket: true,
                ),
                settings: const ConnectionSettings(sslMode: SslMode.disable),
              );
              addTearDown(observer.close);
            } finally {
              await control.close();
            }
          }
        }
        final row = (await (observer ?? db).execute('''
        SELECT s.state, l."expiresAt", l."expiresAt" <= clock_timestamp()
        FROM icinga2_stream_status s JOIN icinga2_stream_lease l USING ("sourceId")
      ''')).single;
        if (condition == 'free') {
          expect(row[0], 'stopped');
          expect(row[2], isTrue);
        } else {
          expect(row[0], 'connected');
          expect(row[1], leaseExpiry);
        }
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }
}
