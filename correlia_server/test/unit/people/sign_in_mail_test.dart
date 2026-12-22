import 'package:correlia_server/src/people/sign_in_mail.dart';
import 'package:correlia_server/src/people/sign_in_runtime.dart';
import 'package:test/test.dart';

import '../../support/smtp_receiver.dart';

void main() {
  group('SMTP delivery', () {
    late SmtpReceiver receiver;

    setUp(() async => receiver = await SmtpReceiver.start());
    tearDown(() => receiver.close());

    SmtpSignInMail mail() =>
        SmtpSignInMail(port: receiver.port, sender: 'correlia@example.test');

    Matcher failsWith(String category) => throwsA(
      isA<SignInMailFailure>().having((e) => '$e', 'text', category),
    );

    test('sends one plain message with the code to one mailbox', () async {
      await mail().sendCode('sam@example.test', '123456');

      final message = receiver.messages.single;
      expect(message.recipients, ['sam@example.test']);
      expect(receiver.codesFor('sam@example.test'), ['123456']);
      expect(message.data, contains('10 minutes'));
      expect(message.data, isNot(contains('text/html')));
    });

    test('a refusal names neither the address nor the code', () async {
      receiver.answer = SmtpAnswer.reject;
      await expectLater(
        mail().sendCode('sam@example.test', '123456'),
        failsWith('the mail server refused the message'),
      );
      expect(receiver.messages, isEmpty);
    });

    test('a server that never answers is given up on', () async {
      receiver.answer = SmtpAnswer.silent;
      await expectLater(
        SmtpSignInMail(
          port: receiver.port,
          sender: 'correlia@example.test',
          totalLimit: const Duration(milliseconds: 50),
        ).sendCode('sam@example.test', '123456'),
        failsWith('the mail server did not answer in time'),
      );
    });

    test('a delivery that was given up on never arrives later', () async {
      receiver.answer = SmtpAnswer.stalled;
      await expectLater(
        SmtpSignInMail(
          port: receiver.port,
          sender: 'correlia@example.test',
          totalLimit: const Duration(milliseconds: 500),
        ).sendCode('sam@example.test', '123456'),
        failsWith('the mail server did not answer in time'),
      );
      receiver.resume();
      await receiver.ended;
      expect(receiver.messages, isEmpty);
    });

    test('a server that offers TLS is refused without starting it', () async {
      receiver.answer = SmtpAnswer.tls;
      await expectLater(
        SmtpSignInMail(
          port: receiver.port,
          sender: 'correlia@example.test',
          totalLimit: const Duration(milliseconds: 500),
        ).sendCode('sam@example.test', '123456'),
        failsWith('the mail server offers TLS, which Correlia does not use'),
      );
      await receiver.ended;
      expect(receiver.messages, isEmpty);
    });

    test('a closed port is reported as unreachable', () async {
      final sender = mail();
      await receiver.close();
      await expectLater(
        sender.sendCode('sam@example.test', '123456'),
        failsWith('the mail server cannot be reached'),
      );
    });
  });

  group('mail settings', () {
    test('a port and a sender select the local server', () {
      final log = <String>[];
      final mail = SmtpSignInMail.fromEnvironment({
        'CORRELIA_SMTP_PORT': '1025',
        'CORRELIA_SMTP_SENDER': 'correlia@example.test',
      }, log.add);
      expect(
        mail,
        isA<SmtpSignInMail>().having((m) => m.port, 'port', 1025),
      );
      expect(log, isEmpty);
    });

    for (final (name, environment) in [
      ('nothing', <String, String>{}),
      ('no sender', {'CORRELIA_SMTP_PORT': '1025'}),
      (
        'a bad port',
        {
          'CORRELIA_SMTP_PORT': '70000',
          'CORRELIA_SMTP_SENDER': 'correlia@example.test',
        },
      ),
    ]) {
      test('$name turns mail off and says so', () {
        final log = <String>[];
        expect(
          SmtpSignInMail.fromEnvironment(environment, log.add),
          isA<NoSignInMail>(),
        );
        expect(log.single, contains('CORRELIA_SMTP_PORT'));
      });
    }
  });

  test('an address is one trimmed, lowercased mailbox', () {
    expect(signInAddress('  Sam.B@Example.TEST '), 'sam.b@example.test');
    for (final bad in [
      '',
      'sam',
      'sam@',
      'a@example.test,b@example.test',
      'a@example.test b@example.test',
      'sam@example.test\r\nBCC: eve@example.test',
      'Sam <sam@example.test>',
      '"a b"@example.test',
      "sam'; DROP TABLE person; --@example.test",
      '${'a' * 250}@example.test',
    ]) {
      expect(signInAddress(bad), isNull, reason: bad);
    }
  });
}
