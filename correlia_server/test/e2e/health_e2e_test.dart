@Tags(['e2e'])
library;

import 'dart:io';

import 'package:test/test.dart';

import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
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
      } finally {
        await gate.close();
      }
    }),
    timeout: _timeout,
  );

  test(
    'A moved web listener keeps the process unready',
    () => withOperatorProcess((p) async {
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
          final answer = await moved.fetch(probe);
          expect(answer?.status, 503, reason: probe);
          expect(answer?.body, 'not ready: console_origin_port', reason: probe);
        }
        expect(await moved.statusOf('/livez'), 200);
        // Webhook admission does not depend on readiness.
        await postAlert(moved, 'moved-web-listener');
        final pg = await p.connect();
        expect(await countRows(pg, 'access_key_check'), 0);
        expect(await countRows(pg, 'first_admin'), 0);
      } finally {
        await held.close();
      }
    }),
    timeout: _timeout,
  );
}
