import 'dart:io';

import 'package:correlia_client/correlia_client.dart' show PersonRole;
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'child_server.dart';
import 'incident_operator_process.dart';
import 'output_process.dart';
import 'retired_operators.dart';

/// Sends one operator call as somebody who may not make it.
typedef DeniedCall =
    Future<OperatorWireReply> Function(
      String endpoint,
      String method,
      Map<String, Object?> arguments,
    );

/// Runs [attempt] as everyone the operator calls refuse and checks each denial.
///
/// [api] is a ready server that has [retired] settings. Starts a worker and an
/// unready server next to it. The replies never repeat a token, and neither do
/// the server logs.
Future<void> forEachDeniedCaller(
  OperatorProcess p,
  ChildServer api,
  Map<String, String> retired,
  Future<void> Function(String who, DeniedCall call) attempt,
) async {
  final pg = await p.connect();
  // Has the role for every call, so only the place of the call can refuse it.
  final admin = await p.join(api, 'other-admin', PersonRole.admin);
  final viewer = await p.join(api, 'viewer', PersonRole.viewer);
  final removed = await p.join(api, 'removed');
  final signedOut = await p.join(api, 'signed-out');
  final expired = await p.join(api, 'expired');
  await (await p.admin(api)).remove('removed@example.test');
  final leaving = p.client(api, signedOut.token);
  await leaving.modules.serverpod_auth_core.status.signOutDevice();
  await pg.execute(
    Sql.named(
      'UPDATE serverpod_auth_core_session '
      'SET "lastUsedAt" = "lastUsedAt" - interval \'13 hours\' '
      'WHERE "authUserId" = '
      '(SELECT "authUserId" FROM person WHERE id = @id::uuid)',
    ),
    parameters: {'id': '${expired.id}'},
  );
  // What a session or an account claims never replaces the role.
  for (final table in ['session', 'user']) {
    await pg.execute(
      'UPDATE serverpod_auth_core_$table SET "scopeNames" = '
      '\'["serverpod.admin","admin","incidentOperator"]\'',
    );
  }
  final worker = await p.start(role: 'worker', overrides: retired);
  final path = '${p.environment['TEST_GATE_PATH']}-unready';
  final gate = File(path).openSync(mode: FileMode.write);
  await gate.lock();
  try {
    final unready = await p.start(
      wait: false,
      overrides: {...retired, 'CORRELIA_TEST_SUBSYSTEM_START_GATE': path},
    );
    await unready.waitForOutput(
      RegExp('test subsystem start gate: waiting'),
      timeout: null,
    );
    const none = <String, String>{};
    const local = 'Console access denied';
    for (final (who, server, token, headers, refusal) in [
      ('viewer', api, viewer.token, none, 'operator_access_denied'),
      ('anonymous', api, null, none, null),
      ('removed', api, removed.token, none, null),
      ('signed out', api, signedOut.token, none, null),
      ('expired', api, expired.token, none, null),
      ('source', api, outputToken, none, null),
      ('old queue tool', api, retiredQueueToken, none, null),
      ('old incident tool', api, retiredIncidentToken, none, null),
      ('nonsense', api, 'nonsense', none, null),
      ('host', api, admin.token, {'host': 'bad.example'}, local),
      ('origin', api, admin.token, {'origin': 'https://bad.example'}, local),
      ('worker', worker, admin.token, none, local),
      ('unready', unready, admin.token, none, 'server_starting'),
    ]) {
      await attempt(who, (endpoint, method, arguments) async {
        final reply = await operatorRpc(
          server,
          method,
          arguments,
          endpoint: endpoint,
          token: token,
          headers: headers,
        );
        final reason = '$who $endpoint.$method: ${reply.body}';
        if (refusal == null) {
          expect(reply.status, HttpStatus.unauthorized, reason: reason);
        } else {
          expect(reply.status, HttpStatus.badRequest, reason: reason);
          expect(reply.body, contains(refusal), reason: reason);
        }
        if (token != null) {
          expect(reply.body, isNot(contains(token)), reason: reason);
          expect(server.output, isNot(contains(token)), reason: reason);
        }
        return reply;
      });
    }
  } finally {
    await gate.close();
  }
}
