@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/incident_operator_process.dart';
import '../support/output_process.dart';
import '../support/retired_operators.dart';
import '../support/sign_in_process.dart';

const _admin = 'admin@example.test';
const _sam = 'sam@example.test';
const _stranger = 'stranger@example.test';

const _browser = {
  'origin': browserOrigin,
  webAuthModeHeaderName: webAuthModeCookie,
};

/// Every person and every account, session and code, to show nothing changed.
Future<List<Object?>> _access(Connection pg) async => [
  for (final table in [
    'person',
    'serverpod_auth_core_user',
    'serverpod_auth_idp_email_account',
    'serverpod_auth_idp_email_account_otp_login_request',
  ])
    (await pg.execute('SELECT t::text FROM $table t ORDER BY 1')).toString(),
  (await pg.execute(
    'SELECT count(*) FROM serverpod_auth_core_session',
  )).single.single,
];

final Matcher _unauthorized = throwsA(
  isA<ServerpodClientUnauthorized>(),
);

final Matcher _notAdmin = throwsA(
  isA<PeopleException>().having(
    (e) => e.reason,
    'reason',
    PeopleRefusal.notAdmin,
  ),
);

/// Each management call, aimed at an existing and at a new person.
List<Future<void>> _manage(Client client) => [
  client.people.invite(_stranger, PersonRole.admin),
  client.people.changeRole(_sam, PersonRole.admin),
  client.people.remove(_sam),
];

void main() {
  test(
    'only current admins manage people',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      final admin = p.client(child, await p.claimAdmin(child, _admin));
      final joined = await p.join(child, 'sam', PersonRole.viewer);
      final sam = p.client(child, joined.token);

      Future<void> refused(Client client, Matcher refusal) async {
        final before = await _access(pg);
        await Future.wait([
          for (final call in _manage(client)) expectLater(call, refusal),
        ]);
        expect(await _access(pg), before);
      }

      await refused(p.client(child), _unauthorized);
      await refused(sam, _notAdmin);
      await admin.people.changeRole(_sam, PersonRole.incidentOperator);
      expect((await sam.me.get()).role, PersonRole.incidentOperator);
      await refused(sam, _notAdmin);

      await admin.people.changeRole(_sam, PersonRole.admin);
      await sam.people.invite('new@example.test', PersonRole.viewer);
      await admin.people.changeRole(_sam, PersonRole.viewer);
      // What a session or an account claims about its rights counts for
      // nothing.
      for (final table in ['session', 'user']) {
        await pg.execute(
          'UPDATE serverpod_auth_core_$table SET "scopeNames" = '
          '\'["serverpod.admin","admin"]\'',
        );
      }
      await refused(sam, _notAdmin);

      await admin.people.remove(_sam);
      await expectLater(sam.me.get(), _unauthorized);
      await refused(sam, _unauthorized);
    }),
  );

  test(
    'no provider or account discovery route',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      final token = await p.claimAdmin(child, _admin);
      final before = await _access(pg);
      final sent = p.mail.messages.length;
      const providers = [
        'emailIdp',
        'anonymousIdp',
        'appleIdp',
        'facebookIdp',
        'firebaseIdp',
        'gitHubIdp',
        'googleIdp',
        'microsoftIdp',
        'passkeyIdp',
      ];
      const inherited = [
        'login',
        'startRegistration',
        'verifyRegistrationCode',
        'finishRegistration',
        'startPasswordReset',
        'verifyPasswordResetCode',
        'finishPasswordReset',
        'hasAccount',
        'startOtpLogin',
        'verifyOtpLoginCode',
        'finishOtpLogin',
        'finishOtpRegistration',
      ];
      final calls = [
        for (final provider in providers)
          for (final prefix in ['', 'serverpod_auth_idp.'])
            for (final method
                in provider == 'emailIdp' ? inherited : ['login', 'hasAccount'])
              ('$prefix$provider', method),
        ('serverpod_auth_core.status', 'isSignedIn'),
        ('serverpod_auth_core.status', 'signOutAllDevices'),
        ('serverpod_auth_core.userProfileInfo', 'get'),
        for (final method in inherited) ('codeSignIn', method),
      ];
      for (final (endpoint, method) in calls) {
        for (final email in [_admin, _stranger]) {
          final arguments = {
            'email': email,
            'password': 'a made-up password',
            'method': method,
          };
          for (final path in ['$endpoint/$method', endpoint]) {
            final reply = await rawCall(
              child,
              path,
              arguments,
              headers: {'authorization': 'Bearer $token'},
            );
            expect(
              reply.status,
              anyOf(HttpStatus.notFound, HttpStatus.badRequest),
              reason: '$path $method: ${reply.body}',
            );
            expect(reply.body, isNot(contains('token')), reason: path);
          }
        }
      }
      expect(await _access(pg), before);
      expect(p.mail.messages, hasLength(sent));

      // Entering a code tells an invited address from no other.
      final replies = [
        for (final email in [_admin, _stranger])
          await rawCall(child, 'codeSignIn/signIn', {
            'email': email,
            'code': '123456',
          }),
      ];
      expect(
        (replies[0].status, replies[0].body),
        (replies[1].status, replies[1].body),
      );
      expect(replies[0].body, contains('SignInRefusedException'));
      expect(await _access(pg), before);
    }),
  );

  test(
    'unauthorized callers cannot read or change people',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      await p.claimAdmin(child, _admin);
      await p.client(child).codeSignIn.requestCode(_admin);
      final entry = await rawCall(child, 'codeSignIn/signIn', {
        'email': _admin,
        'code': p.mail.codesFor(_admin).last,
      }, headers: _browser);
      expect(entry.status, 200, reason: entry.body);
      final cookie = Cookie.fromSetCookieValue(
        entry.headers[HttpHeaders.setCookieHeader]!.single,
      );
      expect(
        (cookie.httpOnly, cookie.path, cookie.domain, cookie.maxAge),
        (true, '/', null, const Duration(days: 7).inSeconds),
      );
      expect(cookie.sameSite, SameSite.lax);
      // The page gets no usable token, only the cookie it cannot read.
      expect(entry.body, isNot(contains(cookie.value)));
      final before = await _access(pg);
      final jar = {'cookie': '${cookie.name}=${cookie.value}'};

      Future<RawReply> me(Map<String, String> headers) =>
          rawCall(child, 'me/get', const {}, headers: headers);
      Future<void> refused(Map<String, String> headers, int status) async {
        for (final (path, body) in [
          ('me/get', <String, Object?>{}),
          ('people/invite', {'email': _stranger, 'role': 'admin'}),
          ('people/changeRole', {'email': _admin, 'role': 'viewer'}),
          ('people/remove', {'email': _admin}),
        ]) {
          final reply = await rawCall(child, path, body, headers: headers);
          expect(reply.status, status, reason: '$path ${reply.body}');
          expect(reply.body, isNot(contains(_admin)));
        }
        expect(await _access(pg), before);
      }

      final own = await me({..._browser, ...jar});
      expect((own.status, own.body.contains(_admin)), (200, true));
      expect(own.headers['access-control-allow-origin'], [browserOrigin]);
      expect(own.headers['access-control-allow-credentials'], ['true']);

      await refused(const {}, 401);
      await refused({'authorization': 'Bearer $retiredQueueToken'}, 401);
      await refused({'authorization': 'Bearer $retiredIncidentToken'}, 401);
      // A cookie without the header only our client can send is ignored.
      await refused(jar, 401);
      await refused({
        ..._browser,
        ...jar,
        'origin': 'http://localhost:4174',
      }, 403);
      await refused({'origin': 'http://attacker.example', ...jar}, 401);

      // An open stream keeps going when its session expires. A new call, which
      // is checked when it starts, does not.
      final token = await p.signIn(child, _admin);
      final client = p.client(child, token);
      final wakes = StreamIterator(client.alertConsole.wakeUps());
      final woken = wakes.moveNext();
      await postOutputAlert(child);
      expect(await woken, isTrue);
      await pg.execute(
        'UPDATE serverpod_auth_core_session '
        'SET "lastUsedAt" = "lastUsedAt" - interval \'13 hours\'',
      );
      await expectLater(client.me.get(), _unauthorized);
      expect((await me({..._browser, ...jar})).status, 401);
      final still = wakes.moveNext();
      await postOutputAlert(child);
      expect(await still, isTrue);
      await wakes.cancel();

      // Signing out ends this session only, and only for a person.
      final here = p.client(child, await p.signIn(child, _admin));
      final there = p.client(child, await p.signIn(child, _admin));
      await here.modules.serverpod_auth_core.status.signOutDevice();
      await expectLater(here.me.get(), _unauthorized);
      expect((await there.me.get()).email, _admin);
      await expectLater(
        p.client(child).modules.serverpod_auth_core.status.signOutDevice(),
        _unauthorized,
      );
    }),
  );

  test(
    'local reads and intake remain separate from operators',
    () => withSignInProcess((p) async {
      final child = await p.start(
        overrides: await retiredOperatorFiles(
          '${p.operator.environment['TEST_GATE_PATH']}-old',
        ),
      );
      final pg = await p.operator.connect();
      final anonymous = p.client(child);
      final snapshot = await anonymous.alertConsole.snapshot();
      final wakes = StreamIterator(anonymous.alertConsole.wakeUps());
      var next = wakes.moveNext();
      await postOutputAlert(child);
      // Another open transaction on the shared cluster can hold entries back,
      // so a page counts only once nothing is.
      FeedPage page;
      do {
        expect(await next, isTrue);
        next = wakes.moveNext();
        page = await anonymous.alertConsole.feed(snapshot.cursor, 100);
      } while (page.heldBack || page.alerts.isEmpty);
      await wakes.cancel();
      expect(page.alerts, hasLength(1));
      await anonymous.incidentConsole.snapshot();
      for (final path in ['/livez', '/readyz', '/startupz']) {
        expect(await child.statusOf(path), 200, reason: path);
      }
      expect(await pg.execute('SELECT 1 FROM person'), isEmpty);

      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      for (final token in [
        null,
        outputToken,
        retiredQueueToken,
        retiredIncidentToken,
      ]) {
        for (final (endpoint, method, args) in [
          ('incidentOperator', 'acknowledge', actionArgs(id, 1, 1)),
          ('deadLetter', 'status', const <String, Object?>{}),
        ]) {
          final reply = await operatorRpc(
            child,
            method,
            args,
            endpoint: endpoint,
            token: token,
          );
          expect(reply.status, 401, reason: '$endpoint ${reply.body}');
        }
      }
      final incident = await pg.execute(
        'SELECT version,owner_ref FROM incidents',
      );
      expect(incident.single.toList(), [1, null]);

      final person = await p.join(child, 'sam');
      await p.client(child, person.token).deadLetter.status();
      for (final token in [
        person.token,
        retiredQueueToken,
        retiredIncidentToken,
      ]) {
        await postOutputAlert(child, token: token, status: 401);
      }
      await postOutputAlert(child);
    }),
  );

  test(
    'retired files are inert and process restrictions hold',
    () => withSignInProcess((p) async {
      final old = '${p.operator.environment['TEST_GATE_PATH']}-old';
      const canary = 'sensitive-not-a-digest';
      final malformed = await File(
        '$old-malformed',
      ).writeAsString('{"alpha":"$canary"');
      final locked = await File('$old-locked').writeAsString(canary);
      final chmod = await Process.run('chmod', ['000', locked.path]);
      expect(chmod.exitCode, 0);
      final retired = {
        'CORRELIA_DEAD_LETTER_CREDENTIALS_FILE': malformed.path,
        'CORRELIA_INCIDENT_OPERATOR_CREDENTIALS_FILE': locked.path,
      };
      final api = await p.start(role: 'api', overrides: retired);
      final admin = await p.claimAdmin(api, _admin);
      await p.client(api, admin).deadLetter.status();
      final denied = await operatorRpc(
        api,
        'status',
        const {},
        endpoint: 'deadLetter',
        token: canary,
      );
      expect(denied.status, 401);
      expect(api.output, isNot(contains(canary)));
      expect(api.output, isNot(contains(old)));

      final worker = await p.start(role: 'worker', overrides: retired);
      expect(worker.output, isNot(contains('setup token')));
      final path = '${p.operator.environment['TEST_GATE_PATH']}-unready';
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
        final sent = p.mail.messages.length;
        for (final server in [worker, unready]) {
          final denied = throwsA(isA<ConsoleAccessDeniedException>());
          final client = p.client(server, admin);
          await expectLater(client.codeSignIn.requestCode(_admin), denied);
          await expectLater(client.codeSignIn.signIn(_admin, '1'), denied);
          await expectLater(client.firstAdmin.requestCode('', _sam), denied);
          await expectLater(client.me.get(), denied);
          await expectLater(client.people.remove(_admin), denied);
          await expectLater(
            client.modules.serverpod_auth_core.status.signOutDevice(),
            denied,
          );
        }
        expect(p.mail.messages, hasLength(sent));
        expect((await p.client(api, admin).me.get()).email, _admin);
      } finally {
        await gate.close();
      }
    }),
  );
}
