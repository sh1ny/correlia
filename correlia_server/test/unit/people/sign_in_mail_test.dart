import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/people/sign_in_mail.dart';
import 'package:correlia_server/src/people/sign_in_runtime.dart';
import 'package:test/test.dart';

import '../../support/smtp_receiver.dart';

void main() {
  group('SMTP delivery', () {
    late SmtpReceiver receiver;

    setUp(() async => receiver = await SmtpReceiver.start());
    tearDown(() => receiver.close());

    SmtpSignInMail mail() => SmtpSignInMail.local(
      port: receiver.port,
      sender: 'correlia@example.test',
    );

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
        SmtpSignInMail.local(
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
        SmtpSignInMail.local(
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
        SmtpSignInMail.local(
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
    late SmtpReceiver catcher;
    late Directory directory;
    late List<String> log;

    setUp(() async {
      catcher = await SmtpReceiver.start();
      directory = await Directory.systemTemp.createTemp('correlia-mail-');
      log = [];
    });
    tearDown(() async {
      await catcher.close();
      await directory.delete(recursive: true);
    });

    Future<String> passwordFile(List<int> bytes, {String mode = '600'}) async {
      final file = File('${directory.path}/smtp-password');
      await file.writeAsBytes(bytes);
      final result = await Process.run('chmod', [mode, file.path]);
      expect(result.exitCode, 0);
      return file.path;
    }

    Map<String, String> local() => {
      'CORRELIA_SMTP_PORT': '${catcher.port}',
      'CORRELIA_SMTP_SENDER': 'correlia@example.test',
    };

    Map<String, String> remote(String path) => {
      ...local(),
      'CORRELIA_SMTP_HOST': 'mail.example.test',
      'CORRELIA_SMTP_USERNAME': 'made-up-login',
      'CORRELIA_SMTP_PASSWORD_FILE': path,
    };

    /// Checks that [environment] turns mail off, names only [setting] and
    /// leaves the listening catcher alone.
    Future<void> disabled(
      Map<String, String> environment,
      String setting,
    ) async {
      log.clear();
      final mail = await SmtpSignInMail.fromEnvironment(environment, log.add);
      expect(log, [
        'Sign-in codes cannot be sent: $setting is missing or invalid',
      ]);
      await expectLater(
        mail.sendCode('sam@example.test', '123456'),
        throwsA(isA<SignInMailFailure>()),
      );
      expect(catcher.conversation, isEmpty);
    }

    test('demo sender reaches the plain local catcher without AUTH', () async {
      final mail = await SmtpSignInMail.fromEnvironment({
        ...local(),
        'CORRELIA_SMTP_SENDER': 'correlia@localhost',
      }, log.add);
      await mail.sendCode('sam@example.test', '123456');
      await catcher.ended;

      expect(log, isEmpty);
      expect(catcher.codesFor('sam@example.test'), ['123456']);
      expect(catcher.conversation, [
        'connect',
        'EHLO',
        'MAIL FROM:<correlia@localhost>',
        'RCPT TO:<sam@example.test>',
        'DATA',
        'QUIT',
      ]);
    });

    test(
      'one password line preserves spaces and rejects invalid contents',
      () async {
        for (final (contents, password) in [
          ('made up', 'made up'),
          (' made up \n', ' made up '),
          ('made up\r\n', 'made up'),
          ('', null),
          ('\n', null),
          ('made\nup', null),
          ('made up\n\n', null),
          ('made up\r', null),
          ('m\u00e4de up', null),
        ]) {
          final environment = remote(await passwordFile(utf8.encode(contents)));
          if (password == null) {
            await disabled(environment, 'CORRELIA_SMTP_PASSWORD_FILE');
            continue;
          }
          final mail = await SmtpSignInMail.fromEnvironment(
            environment,
            log.add,
          );
          expect(
            mail,
            isA<SmtpSignInMail>()
                .having((m) => m.server.host, 'host', 'mail.example.test')
                .having((m) => m.server.username, 'username', 'made-up-login')
                .having((m) => m.server.password, 'password', password),
          );
        }
      },
    );

    test('a world-readable password file disables mail', () async {
      final path = await passwordFile(utf8.encode('made up'), mode: '644');
      await disabled(remote(path), 'CORRELIA_SMTP_PASSWORD_FILE');
    });

    test('partial or blank remote settings disable mail without a local '
        'connection', () async {
      const host = 'CORRELIA_SMTP_HOST';
      const username = 'CORRELIA_SMTP_USERNAME';
      const file = 'CORRELIA_SMTP_PASSWORD_FILE';
      final all = remote(await passwordFile(utf8.encode('made up')));
      for (final (key, faulty) in [
        (host, username),
        (username, host),
        (file, host),
      ]) {
        await disabled({...local(), key: all[key]!}, faulty);
        await disabled({...local(), key: ''}, host);
      }
      for (final key in all.keys) {
        await disabled({...all}..remove(key), key);
        await disabled({...all, key: ' '}, key);
      }
    });

    test(
      '465 selects implicit TLS and 587 and 2525 require STARTTLS',
      () async {
        final path = await passwordFile(utf8.encode('made up'));
        for (final (port, implicit) in [
          (465, true),
          (587, false),
          (2525, false),
        ]) {
          final mail = await SmtpSignInMail.fromEnvironment({
            ...remote(path),
            'CORRELIA_SMTP_PORT': '$port',
          }, log.add);
          expect(
            mail,
            isA<SmtpSignInMail>()
                .having((m) => m.server.port, 'port', port)
                .having((m) => m.server.ssl, 'implicit TLS', implicit)
                .having((m) => m.server.allowInsecure, 'plaintext', isFalse),
          );
        }
      },
    );

    for (final (name, setting, environment) in [
      ('nothing', 'CORRELIA_SMTP_PORT', <String, String>{}),
      (
        'no sender',
        'CORRELIA_SMTP_SENDER',
        {'CORRELIA_SMTP_PORT': '1025'},
      ),
      (
        'a sender with a name',
        'CORRELIA_SMTP_SENDER',
        {
          'CORRELIA_SMTP_PORT': '1025',
          'CORRELIA_SMTP_SENDER': 'Correlia <correlia@example.test>',
        },
      ),
      (
        'a bad port',
        'CORRELIA_SMTP_PORT',
        {
          'CORRELIA_SMTP_PORT': '70000',
          'CORRELIA_SMTP_SENDER': 'correlia@example.test',
        },
      ),
    ]) {
      test(
        '$name turns mail off and says so',
        () => disabled(environment, setting),
      );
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
