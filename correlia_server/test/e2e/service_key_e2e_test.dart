@Tags(['e2e'])
library;

import 'dart:io';

import 'package:test/test.dart';

import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/shared_cluster.dart';

const _timeout = Timeout(Duration(minutes: 4));

const _otherSecret = 'service-key-e2e-other-secret-0123456789ab';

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
}
