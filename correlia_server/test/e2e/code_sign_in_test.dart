@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/incident_operator_process.dart' show recordedCalls;
import '../support/output_process.dart';
import '../support/sign_in_process.dart';
import '../support/smtp_receiver.dart';
import '../support/test_people.dart';

const _admin = 'admin@example.test';
const _sam = 'sam@example.test';
const _stranger = 'stranger@example.test';

/// More callers than the server has database connections.
const _crowd = 30;

Future<int> _sessions(Connection pg) async =>
    (await pg.execute(
          'SELECT count(*) FROM serverpod_auth_core_session',
        )).single.single!
        as int;

void main() {
  test(
    'only invited mailbox receives a code',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final admin = await p.claimAdmin(child, _admin);
      await p.client(child, admin).people.invite(_sam, PersonRole.viewer);
      final replies = <RawReply>[];
      Future<void> ask(String email) async => replies.add(
        await rawCall(child, 'codeSignIn/requestCode', {'email': email}),
      );
      final codes = [
        for (final email in [_sam, '  SAM@Example.Test '])
          await p.codeAfter(child, _sam, () => ask(email)),
      ];
      // That these never get mail is proven in process, where the end of their
      // work can be seen.
      for (final email in [
        _stranger,
        ' STRANGER@example.test  ',
        'not an address',
        '$_sam, $_stranger',
      ]) {
        await ask(email);
      }
      final first = replies.first;
      expect(first.status, 200);
      for (final reply in replies) {
        expect((reply.status, reply.body), (first.status, first.body));
      }
      expect(p.mail.codesFor(_sam), codes);
      final session =
          (await p
                  .client(child)
                  .codeSignIn
                  .signIn(' SAM@example.test', codes.last))
              .token;
      expect((await p.client(child, session).me.get()).email, _sam);

      final recorded = await recordedCalls(await p.operator.connect());
      // The oldest line still there shows the check covers the whole log.
      expect(child.output, contains('Run mode: test'));
      for (final secret in [...codes.map(wholeCode), session, admin]) {
        expect(child.output, isNot(contains(secret)));
        expect(recorded, isNot(contains(secret)));
      }
    }),
  );

  test(
    'a page that asks for no cookie gets no session',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final token = await TestPeople.installerToken(child);
      const page = {'origin': browserOrigin};
      const cookiePage = {...page, webAuthModeHeaderName: webAuthModeCookie};

      Future<void> onlyWithCookie(
        String path,
        Map<String, Object?> body,
      ) async {
        final refused = await rawCall(child, path, body, headers: page);
        expect(refused.body, contains('SignInRefusedException'));
        // The refusal did not use up the code.
        final signedIn = await rawCall(child, path, body, headers: cookiePage);
        expect(signedIn.status, 200);
        expect(signedIn.headers['set-cookie'], hasLength(1));
      }

      await p.client(child).firstAdmin.requestCode(token, _admin);
      await onlyWithCookie('firstAdmin/claim', {
        'token': token,
        'email': _admin,
        'code': p.mail.codesFor(_admin).last,
      });
      await onlyWithCookie('codeSignIn/signIn', {
        'email': _admin,
        'code': await p.mailedCode(child, _admin),
      });
    }),
  );

  test(
    'mail failure hides membership and body',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final admin = await p.claimAdmin(child, _admin);
      await p.client(child, admin).people.invite(_sam, PersonRole.viewer);
      final pg = await p.operator.connect();
      final sessions = await _sessions(pg);
      final unknown = await rawCall(child, 'codeSignIn/requestCode', {
        'email': _stranger,
      });

      Future<void> failed(String category) async {
        final reply = await rawCall(child, 'codeSignIn/requestCode', {
          'email': _sam,
        });
        expect((reply.status, reply.body), (unknown.status, unknown.body));
        await child.waitForOutput(
          RegExp('Could not send a sign-in code: $category'),
        );
        // Waits until the failed request lets go of the person.
        await pg.execute('SELECT id FROM person FOR UPDATE');
      }

      p.mail.answer = SmtpAnswer.reject;
      await failed('the mail server refused the message');
      await p.mail.close();
      await failed('the mail server cannot be reached');

      expect(p.mail.codesFor(_sam), isEmpty);
      // The words of the server's reply. Its number can also be part of a port.
      for (final private in [_sam, 'sign-in code is', 'no mailbox']) {
        expect(child.output, isNot(contains(private)));
      }
      expect(await _sessions(pg), sessions);
    }),
  );

  test(
    'a crowd for one address leaves connections for alerts',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final token = await TestPeople.installerToken(child);
      final pg = await p.operator.connect();

      /// Runs [call] many times at once while another transaction holds the
      /// rows of [table], and takes an alert before letting go.
      Future<void> crowd(String table, Future<bool> Function() call) =>
          pg.runTx((tx) async {
            final held = await tx.execute('SELECT id FROM $table FOR UPDATE');
            expect(held, isNotEmpty);
            final replies = Future.wait([
              for (var i = 0; i < _crowd; i++) call(),
            ]);
            await postOutputAlert(child);
            expect(await replies, everyElement(isTrue));
            await postOutputAlert(child);
          });

      Future<bool> refused(Future<void> call) => call.then(
        (_) => false,
        onError: (Object error) => error is SignInRefusedException,
      );

      final setup = p.client(child).firstAdmin;
      final sign = p.client(child).codeSignIn;
      await setup.requestCode(token, _admin);
      final setupCode = p.mail.codesFor(_admin).single;
      await crowd(
        'first_admin_setup',
        () => refused(setup.claim(token, _admin, setupCode)),
      );
      // Asking again during setup ends normally when another call holds the
      // row, and with the general refusal when four calls are at work.
      await crowd(
        'first_admin_setup',
        () => setup
            .requestCode(token, _admin)
            .then(
              (_) => true,
              onError: (Object error) =>
                  error is ConsoleAccessDeniedException &&
                  error.message == 'Sign-in is busy',
            ),
      );
      expect(p.mail.codesFor(_admin), [setupCode]);
      final admin = (await setup.claim(token, _admin, setupCode)).token;

      await p.client(child, admin).people.invite(_sam, PersonRole.viewer);
      final code = await p.mailedCode(child, _sam);
      await crowd('person', () => refused(sign.signIn(_sam, code)));

      // Nobody held: the same crowd, racing over one real code.
      final results = await Future.wait([
        for (var i = 0; i < _crowd; i++) refused(sign.signIn(_sam, code)),
      ]);
      await postOutputAlert(child);
      expect(results.where((lost) => !lost), hasLength(1));
    }),
  );
}
