@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/sign_in_process.dart';

const _admin = 'admin@example.test';

/// The origin `config/production.yaml` ships, which these servers replace.
const _shippedOrigin = 'http://127.0.0.1:18082';

Future<ChildServer> _production(SignInProcess p) async {
  // Production takes no plain HTTP output, so this server gets its own file.
  final config = File('${p.operator.environment['TEST_GATE_PATH']}-config');
  await config.writeAsString(
    '{"format_version":1,"revision":2,"sources":[],"outputs":[]}',
  );
  return p.start(
    mode: 'production',
    overrides: {
      'CORRELIA_INGEST_CONFIG': config.path,
      'SERVERPOD_DATABASE_REQUIRE_SSL': 'false',
      'SERVERPOD_PASSWORD_database': 'unused-test-unix-socket-password',
      'SERVERPOD_PASSWORD_emailSecretHashPepper': 'test-email-pepper' * 3,
      'SERVERPOD_PASSWORD_serverSideSessionKeyHashPepper':
          'test-session-pepper' * 3,
    },
  );
}

/// Calls [path] with its arguments in the URL and no Origin, as a page can.
Future<int> _inUrl(
  ChildServer child,
  String method,
  String path,
  Map<String, String> arguments,
) async {
  final http = HttpClient();
  try {
    final request = await http.openUrl(
      method,
      Uri.http('127.0.0.1:${child.apiPort}', path, arguments),
    );
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  } finally {
    http.close(force: true);
  }
}

void main() {
  test(
    'production registers first admin and accepts native sign-in',
    () => withSignInProcess((p) async {
      final child = await _production(p);
      expect(
        child.output,
        contains(
          'Run mode: production; process role: all; listen address: 127.0.0.1',
        ),
      );
      final claimed = await p.claimAdmin(child, _admin);
      final me = await p.client(child, claimed).me.get();
      expect((me.email, me.role), (_admin, PersonRole.admin));

      final session = await p.signIn(child, _admin);
      expect(session, isNot(claimed));
      expect((await p.client(child, session).me.get()).id, me.id);
    }),
  );

  test(
    'only POST and the replacement page can use codes',
    () => withSignInProcess((p) async {
      final child = await _production(p);
      await p.claimAdmin(child, _admin);
      final code = await p.codeAfter(child, _admin, () async {
        final requested = await rawCall(
          child,
          'codeSignIn/requestCode',
          {'email': _admin},
          headers: {'origin': browserOrigin},
        );
        expect(requested.status, 200, reason: requested.body);
      });
      final sent = p.mail.messages.length;
      final pg = await p.operator.connect();
      Future<Object?> sessions() async => (await pg.execute(
        'SELECT count(*) FROM serverpod_auth_core_session',
      )).single.single;
      final before = await sessions();

      final exchange = {'email': _admin, 'code': code};
      for (final (path, arguments) in [
        ('codeSignIn/requestCode', {'email': _admin}),
        ('codeSignIn/signIn', exchange),
      ]) {
        final foreign = await rawCall(
          child,
          path,
          arguments,
          headers: {'origin': _shippedOrigin},
        );
        expect(foreign.status, 400, reason: path);
        expect(foreign.body, contains('"message":"Console access denied"'));
        for (final method in ['GET', 'HEAD']) {
          expect(
            await _inUrl(child, method, path, arguments),
            400,
            reason: '$method $path',
          );
        }
      }
      // Five wrong guesses would use the code up.
      for (var guess = 1; guess <= 5; guess++) {
        final wrong = '${(int.parse(code) + guess) % 1000000}'.padLeft(6, '0');
        expect(
          await _inUrl(child, 'GET', 'codeSignIn/signIn', {
            'email': _admin,
            'code': wrong,
          }),
          400,
        );
      }
      expect(p.mail.messages, hasLength(sent));
      expect(await sessions(), before);

      final signedIn = await rawCall(
        child,
        'codeSignIn/signIn',
        exchange,
        headers: {
          'origin': browserOrigin,
          webAuthModeHeaderName: webAuthModeCookie,
        },
      );
      expect(signedIn.status, 200, reason: signedIn.body);
      expect(signedIn.headers['set-cookie'], hasLength(1));
    }),
  );
}
