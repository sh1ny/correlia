@Tags(['e2e'])
library;

import 'dart:io';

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
      final api = await p.startAccess(overrides: steppedKeyCheck);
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
}
