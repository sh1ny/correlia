import 'dart:io';

import 'package:correlia_server/src/people/sign_in_mail.dart';
import 'package:test/test.dart';

import '../../support/smtp_receiver.dart';

const _login = (
  username: 'correlia@example.test',
  password: 'made-up-password',
);
const _noTls = 'the mail server could not establish a trusted TLS connection';

/// What a server sees when a code is submitted after a login.
const _submission = [
  'logged in',
  'MAIL FROM:<correlia@example.test>',
  'RCPT TO:<sam@example.test>',
  'DATA',
  'QUIT',
];

void main() {
  // Every test file has its own isolate, so no other test trusts this.
  setUpAll(
    () => SecurityContext.defaultContext.setTrustedCertificates(
      '$smtpCertificates/ca_one.pem',
    ),
  );

  Future<SmtpReceiver> receive({required SmtpTls tls, String? auth}) async {
    final receiver = await SmtpReceiver.start(
      tls: tls,
      auth: auth,
      login: _login,
    );
    addTearDown(receiver.close);
    return receiver;
  }

  Future<void> submit(
    SmtpReceiver receiver, {
    String host = '127.0.0.1',
    bool implicitTls = false,
    String password = 'made-up-password',
  }) => SmtpSignInMail.remote(
    host: host,
    port: receiver.port,
    sender: 'correlia@example.test',
    username: _login.username,
    password: password,
    implicitTls: implicitTls,
  ).sendCode('sam@example.test', '123456');

  Matcher failsWith(String category) => throwsA(
    isA<SignInMailFailure>().having((e) => '$e', 'text', category),
  );

  test('implicit TLS delivers once after LOGIN', () async {
    final receiver = await receive(tls: SmtpTls.implicit, auth: 'LOGIN');
    await submit(receiver, implicitTls: true);
    await receiver.ended;
    expect(receiver.conversation, [
      'connect',
      'TLS',
      'EHLO',
      'AUTH LOGIN',
      ..._submission,
    ]);
    expect(receiver.codesFor('sam@example.test'), ['123456']);
  });

  test('STARTTLS delivers once after PLAIN', () async {
    final receiver = await receive(tls: SmtpTls.startTls, auth: 'PLAIN');
    await submit(receiver);
    await receiver.ended;
    expect(receiver.conversation, [
      'connect',
      'EHLO',
      'STARTTLS',
      'TLS',
      'EHLO',
      'AUTH PLAIN',
      ..._submission,
    ]);
    expect(receiver.codesFor('sam@example.test'), ['123456']);
  });

  test(
    'absent STARTTLS with advertised AUTH sends nothing private',
    () async {
      final receiver = await receive(tls: SmtpTls.none, auth: 'LOGIN');
      await expectLater(submit(receiver), failsWith(_noTls));
      await receiver.ended;
      expect(receiver.conversation, ['connect', 'EHLO']);
    },
  );

  test('STARTTLS refuses a trusted certificate for another name', () async {
    final receiver = await receive(tls: SmtpTls.startTls, auth: 'LOGIN');
    await expectLater(
      submit(receiver, host: 'localhost'),
      failsWith(_noTls),
    );
    await receiver.ended;
    expect(receiver.conversation, ['connect', 'EHLO', 'STARTTLS']);
  });

  test(
    'missing AUTH stops mail even when anonymous delivery is allowed',
    () async {
      final receiver = await receive(tls: SmtpTls.startTls);
      await expectLater(
        submit(receiver),
        failsWith('the mail server refused the message'),
      );
      await receiver.ended;
      expect(receiver.conversation, [
        'connect',
        'EHLO',
        'STARTTLS',
        'TLS',
        'EHLO',
      ]);
    },
  );

  test(
    'refused login sends no mail and hides the echoed password and address',
    () async {
      final receiver = await receive(tls: SmtpTls.startTls, auth: 'LOGIN');
      // The server repeats both values in its reply. The fixed text is all
      // that leaves the sender, and all that the server log gets.
      await expectLater(
        submit(receiver, password: 'another-password'),
        failsWith('the mail server refused the login'),
      );
      await receiver.ended;
      expect(receiver.conversation, [
        'connect',
        'EHLO',
        'STARTTLS',
        'TLS',
        'EHLO',
        'AUTH LOGIN',
      ]);
    },
  );
}
