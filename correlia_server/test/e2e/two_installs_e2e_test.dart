@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:convert';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';
import '../support/sign_in_seed.dart';

const _address = 'ana@example.test';
const _secretB = 'second-install-service-secret-0123456789abcdef';

/// One install as the test sees it.
final class _Install {
  _Install(this.api, this.pg, this.secret)
    : cookieName = sessionCookieName(secret);

  final ChildServer api;
  final Connection pg;
  final String secret;
  final String cookieName;

  /// The `name=value` pair of this install's current cookie.
  String? pair;
  String? handle;
  int? sessionId;

  Future<void> signIn(String address, String code) async {
    await seedInvitedWithCode(pg, address, code, secret: secret);
    final reply = await accessRpc(api, 'signIn', 'enterCode', {
      'address': address,
      'code': code,
    }, origin: consoleOrigin(api));
    expect(reply.status, 200, reason: reply.body);
    final setCookie = reply.setCookie!;
    expect(setCookie, startsWith('$cookieName=cs1.'));
    pair = setCookie.split(';').first;
    final person = jsonDecode(reply.body) as Map<String, Object?>;
    handle = person['sessionHandle']! as String;
    sessionId =
        (await pg.execute(
              'SELECT max(id) FROM person_session WHERE "endedAt" IS NULL',
            )).single[0]!
            as int;
  }
}

/// The browser's cookie header: one host, so both installs' cookies.
String _jar(List<_Install> installs) =>
    [for (final i in installs) ?i.pair].join('; ');

Future<int> _whoAmI(_Install install, String cookies) async {
  final reply = await accessRpc(
    install.api,
    'me',
    'whoAmI',
    const {},
    cookie: cookies,
    origin: consoleOrigin(install.api),
    handle: install.handle,
  );
  return reply.status;
}

void main() {
  test(
    'SI14b two installs on one host',
    () => withOperatorProcess(
      (a) => withOperatorProcess((b) async {
        expect(sessionCookieName(), isNot(sessionCookieName(_secretB)));
        final installA = _Install(
          await a.startAccess(),
          await a.connect(),
          testServiceSecret,
        );
        final installB = _Install(
          await b.startAccess(
            overrides: const {'SERVERPOD_SERVICE_SECRET': _secretB},
          ),
          await b.connect(),
          _secretB,
        );
        final both = [installA, installB];

        await installA.signIn(_address, '111111');
        await installB.signIn(_address, '222222');
        for (final install in both) {
          expect(await _whoAmI(install, _jar(both)), 200);
        }

        final signedOut = await accessRpc(
          installA.api,
          'signIn',
          'signOut',
          {
            'expectedSession': installA.handle,
            'expectedInstallation': await installationIdOf(installA.pg),
          },
          cookie: _jar(both),
          origin: consoleOrigin(installA.api),
        );
        expect(signedOut.status, 200, reason: signedOut.body);
        expect(jsonDecode(signedOut.body), SignOutOutcome.signedOut.toJson());
        expect(signedOut.setCookie, startsWith('${installA.cookieName}=;'));
        expect(
          await sessionStateOf(installA.pg, installA.sessionId!),
          'ended:signed out',
        );
        expect(await sessionStateOf(installB.pg, installB.sessionId!), 'live');
        installA.pair = null;
        expect(await _whoAmI(installB, _jar(both)), 200);

        final bSession = installB.sessionId!;
        await installA.signIn('bo@example.test', '333333');
        expect(await sessionStateOf(installB.pg, bSession), 'live');
        for (final install in both) {
          expect(await _whoAmI(install, _jar(both)), 200);
        }
      }),
    ),
  );
}
