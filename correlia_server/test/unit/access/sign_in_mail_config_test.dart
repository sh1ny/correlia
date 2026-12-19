import 'dart:async';

import 'package:correlia_server/src/access/first_admin_setup.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/access/sign_in_mail.dart';
import 'package:test/test.dart';

import '../../support/test_smtp_server.dart';

const _secret = 'correlia-unit-mail-password-9f8e7d';

Map<String, Object?> _block([Map<String, Object?> changes = const {}]) => {
  'host': '127.0.0.1',
  'port': 2525,
  'sender': 'correlia@example.test',
  'security': 'none',
  ...changes,
};

void main() {
  test('SI9 a configured server sends the code', () async {
    final smtp = await TestSmtpServer.start();
    addTearDown(smtp.close);
    final setting = readSignInMail(_block({'port': smtp.port}));
    final config = (setting as MailConfigured).config;
    final outcome = await SmtpSignInMailer(
      config,
      command: testMailSendCommand(),
    ).send('ana@example.test', '482913', Completer<void>().future);

    expect(outcome, isA<MailSent>());
    expect(smtp.mails, hasLength(1));
    final mail = smtp.mails.single;
    expect(mail.from, contains('<correlia@example.test>'));
    expect(mail.to, [contains('<ana@example.test>')]);
    expect(mail.headers['subject'], signInMailSubject);
    expect(mail.headers['from'], 'correlia@example.test');
    expect(mail.headers['to'], 'ana@example.test');
    expect(mail.text, signInMailText('482913').replaceAll('\n', '\r\n'));
    expect(
      mail.text,
      contains('It works for ${codeLifetime.inMinutes} minutes.'),
    );
    expect(
      smtp.connections.single.commands,
      isNot(contains(startsWith('AUTH'))),
    );
  });

  group('SI10 no setting', () {
    test('no block reads as not configured', () {
      expect(readSignInMail(null), isA<MailNotConfigured>());
    });

    test(
      'a code request answers mail_not_configured and stores nothing',
      () async {
        var opened = 0;
        final service = SignInService(
          keys: AccessKeys.fromSecret(
            'correlia-unit-service-secret-0123456789',
            'http://localhost:8082',
          ),
          codeKey: List<int>.filled(32, 1),
          transact: <T>(body) async {
            opened++;
            return TxRolledBack<T>(StateError('no transaction expected'));
          },
          mail: null,
          log: (_) {},
        );
        expect(
          await service.requestCode('ana@example.test'),
          same(const RequestMailNotConfigured()),
        );
        expect(opened, 0);
        // The first-admin half: a well-formed token and address meet the
        // same answer before any database work.
        final token = FirstAdminToken.generate().text;
        expect(
          await service.requestClaim(token, 'ana@example.test'),
          same(const RequestMailNotConfigured()),
        );
        expect(opened, 0);
      },
    );
  });

  group('SI11 an unsafe setting stops startup', () {
    final cases = <String, (Object?, String?, String)>{
      'a host that is not loopback with security none': (
        _block({'host': 'mail.example.test'}),
        null,
        'signInMail.security',
      ),
      'a user name with security none': (
        _block({'user': 'correlia'}),
        _secret,
        'signInMail.user',
      ),
      'a sender with a line break': (
        _block({'sender': 'correlia@example.test\r\nBcc: x@example.test'}),
        null,
        'signInMail.sender',
      ),
      'port 0': (_block({'port': 0}), null, 'signInMail.port'),
      'port 65536': (_block({'port': 65536}), null, 'signInMail.port'),
      'a port that is not a number': (
        _block({'port': '25'}),
        null,
        'signInMail.port',
      ),
      'an unknown security': (
        _block({'security': 'ssl'}),
        null,
        'signInMail.security',
      ),
      'an unknown key': (
        _block({'password': _secret}),
        null,
        'signInMail.password',
      ),
      'a user with no password': (
        _block({'security': 'starttls', 'user': 'correlia'}),
        null,
        'signInMailPassword',
      ),
      'a password with no user': (_block(), _secret, 'signInMailPassword'),
      'a password with no block': (null, _secret, 'signInMailPassword'),
      'a limit below 1': (
        _block({'maxPerHour': 0}),
        null,
        'signInMail.maxPerHour',
      ),
      'a block that is not a map': ('smtp', null, 'signInMail'),
    };
    for (final MapEntry(key: label, value: (block, password, key))
        in cases.entries) {
      test(label, () {
        final setting = readSignInMail(block, password: password);
        expect(setting, isA<MailRefused>(), reason: label);
        final refused = setting as MailRefused;
        expect(refused.key, key);
        expect(refused.reason, isNot(contains(_secret)));
      });
    }

    test('safe settings pass', () {
      for (final (block, password) in [
        (_block(), null),
        (_block({'host': 'localhost'}), null),
        (_block({'host': '::1'}), null),
        (_block({'host': 'mail.example.test', 'security': 'tls'}), null),
        (
          _block({
            'host': 'mail.example.test',
            'security': 'starttls',
            'user': 'correlia',
            'maxPerHour': 50,
          }),
          _secret,
        ),
      ]) {
        final setting = readSignInMail(block, password: password);
        expect(setting, isA<MailConfigured>(), reason: '$block');
      }
      final config = (readSignInMail(_block()) as MailConfigured).config;
      expect(config.maxPerHour, defaultMailPerHour);
    });
  });
}
