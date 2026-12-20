@Tags(['e2e'])
@Timeout(Duration(minutes: 8))
library;

import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/access/sign_in_mail.dart'
    show mailSenders, signInMailSubject;
import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';
import '../support/sign_in_seed.dart';
import '../support/test_smtp_server.dart';

const _fixtures = '../correlia_icinga2_notify/test/fixtures';
const _ana = 'ana@example.test';
const _ben = 'ben@example.test';
const _anaCode = '482913';
const _benCode = '730561';
const _sender = 'correlia@example.test';
const _mailUser = 'correlia-mailer';
const _mailPassword = 'mail-password-SI12b-0123456789';

/// The test-hook environment that gives a child the sign-in mail [setting],
/// and the mail password when given.
Map<String, String> _mail(
  Map<String, Object?> setting, {
  String? password,
}) => {
  'CORRELIA_TEST_SIGN_IN_MAIL': jsonEncode(setting),
  'SERVERPOD_PASSWORD_signInMailPassword': ?password,
};

/// A setting for [smtp] with [extra] keys over plain, unauthenticated
/// loopback delivery.
Map<String, Object?> _setting(
  TestSmtpServer smtp, [
  Map<String, Object?> extra = const {},
]) => {
  'host': '127.0.0.1',
  'port': smtp.port,
  'sender': _sender,
  'security': 'none',
  ...extra,
};

/// Asks for a sign-in code for [address] from [child]; the usual answer
/// is 200 with nothing in the body.
Future<void> _request(
  ChildServer child,
  String address, {
  String? origin,
}) async {
  final reply = await accessRpc(child, 'signIn', 'requestCode', {
    'address': address,
  }, origin: origin ?? consoleOrigin(child));
  expect(reply.status, 200, reason: child.output);
}

/// The six-digit code in [mail]'s text.
String _codeOf(TestMail mail) =>
    RegExp(r'\b\d{6}\b').firstMatch(mail.text)!.group(0)!;

/// The stored challenge and code digest (hex) of [personId].
Future<(int, String)> _stored(Connection pg, int personId) async {
  final row = (await pg.execute(
    Sql.named(
      'SELECT challenge, encode("codeHmac", \'hex\') FROM sign_in_code '
      'WHERE "personId" = @id',
    ),
    parameters: {'id': personId},
  )).single;
  return (row[0]! as int, row[1]! as String);
}

/// The digest the service stores for [code] of [personId] at [challenge].
String _digest(int personId, int challenge, String code) => Hmac(
  sha256,
  derivedAccessKey(),
).convert(utf8.encode('sign-in:$personId:$challenge:$code')).toString();

/// [child]'s log lines that contain [text].
List<String> _lines(ChildServer child, String text) =>
    child.output.split('\n').where((line) => line.contains(text)).toList();

void main() {
  test(
    'SI12 a failed send keeps the code out of the log',
    () => withOperatorProcess((p) async {
      final smtp = await TestSmtpServer.start(
        behaviour: SmtpBehaviour.refuse,
      );
      addTearDown(smtp.close);
      final api = await p.startAccess(overrides: _mail(_setting(smtp)));
      final pg = await p.connect();
      final ana = await seedInvitedWithCode(pg, _ana, _anaCode);

      await _request(api, _ana);
      await smtp.until(() => smtp.refused.length == 1);
      await api.waitForOutput(RegExp(r'Sign-in mail not sent: \w+'));
      final first = _codeOf(smtp.refused.single);
      final (challenge, digest) = await _stored(pg, ana);
      expect(digest, _digest(ana, challenge, first));

      // Within the minute the request gets the usual answer and changes
      // nothing.
      await _request(api, _ana);
      expect(await _stored(pg, ana), (challenge, digest));

      // A minute later the person can ask again.
      await pg.execute(
        Sql.named(
          'UPDATE person SET "codeLastAt" = "codeLastAt" - '
          "interval '61 seconds' WHERE id = @id",
        ),
        parameters: {'id': ana},
      );
      final failed = api.waitForOutput(
        RegExp(r'Sign-in mail not sent: \w+'),
        onlyNew: true,
      );
      await _request(api, _ana);
      await smtp.until(() => smtp.refused.length == 2);
      await failed;
      final second = _codeOf(smtp.refused.last);
      final (challenge2, digest2) = await _stored(pg, ana);
      expect(digest2, _digest(ana, challenge2, second));
      expect(digest2, isNot(digest));

      final failures = _lines(api, 'Sign-in mail not sent');
      expect(failures, hasLength(2), reason: api.output);
      for (final secret in [_ana, _anaCode, first, second]) {
        expect(api.fullLog, isNot(contains(secret)), reason: secret);
      }
    }),
  );

  test(
    'SI12c the log tells limits from failures',
    () => withOperatorProcess((p) async {
      final smtp = await TestSmtpServer.start(
        behaviour: SmtpBehaviour.refuse,
      );
      addTearDown(smtp.close);
      final api = await p.startAccess(
        overrides: _mail(_setting(smtp, {'maxPerHour': 1})),
      );
      final pg = await p.connect();
      await seedInvitedWithCode(pg, _ana, _anaCode);
      await seedInvitedWithCode(pg, _ben, _benCode);

      await _request(api, _ana);
      await smtp.until(() => smtp.refused.length == 1);
      await api.waitForOutput(RegExp('Sign-in mail not sent: '));
      final mailed = _codeOf(smtp.refused.single);

      await _request(api, _ben);
      await api.waitForOutput(RegExp('Sign-in mail limit reached'));

      await pg.execute('''
        INSERT INTO access_budget (name, "windowStart", used)
        VALUES ('guess', correlia_now() AT TIME ZONE 'UTC', 100)
        ON CONFLICT (name) DO UPDATE
          SET used = 100, "windowStart" = EXCLUDED."windowStart"
      ''');
      final entry = await accessRpc(api, 'signIn', 'enterCode', const {
        'address': _ben,
        'code': '000000',
      }, origin: consoleOrigin(api));
      expect(accessErrorCode(entry), 'code_refused', reason: api.output);
      await api.waitForOutput(
        RegExp('Sign-in entries refused: the guessing budget is spent'),
      );

      final lines = [
        _lines(api, 'Sign-in mail limit reached'),
        _lines(api, 'Sign-in mail not sent'),
        _lines(api, 'Sign-in entries refused'),
      ];
      for (final found in lines) {
        expect(found, hasLength(1), reason: api.output);
      }
      expect(lines.map((found) => found.single).toSet(), hasLength(3));
      for (final secret in [_ana, _ben, _anaCode, _benCode, mailed]) {
        expect(api.fullLog, isNot(contains(secret)), reason: secret);
      }
    }),
  );

  group('SI12b a mail server without STARTTLS', () {
    final trustOne = {
      'CORRELIA_TEST_MAIL_TRUST': File('$_fixtures/ca_one.pem').absolute.path,
    };
    const credentials = {'security': 'starttls', 'user': _mailUser};
    SecurityContext serverOne() => SecurityContext()
      ..useCertificateChain('$_fixtures/server_one.pem')
      ..usePrivateKey('$_fixtures/server_one.key');

    /// Asks [smtp] for one mail through a child with [setting] and
    /// [environment]; returns the child once its send is over.
    Future<ChildServer> send(
      OperatorProcess p,
      TestSmtpServer smtp,
      Map<String, Object?> setting, {
      Map<String, String> environment = const {},
    }) async {
      final child = await p.startAccess(
        overrides: {
          ...environment,
          ..._mail(_setting(smtp, setting), password: _mailPassword),
        },
      );
      final pg = await p.connect();
      await seedInvitedWithCode(pg, _ana, _anaCode);
      await _request(child, _ana);
      return child;
    }

    /// Checks that no connection [smtp] saw carried a credential, an
    /// authentication command or message content.
    void expectNothingSent(TestSmtpServer smtp, ChildServer child) {
      expect(smtp.mails, isEmpty);
      expect(smtp.connections, isNotEmpty);
      final secrets = [
        _mailPassword,
        _mailUser,
        base64.encode(utf8.encode(_mailUser)),
        base64.encode(utf8.encode('\u0000$_mailUser\u0000$_mailPassword')),
        signInMailSubject,
      ];
      for (final record in smtp.connections) {
        expect(record.upgraded, isFalse);
        for (final command in record.commands) {
          final verb = command.split(' ').first.toUpperCase();
          expect(verb, isNot(anyOf('AUTH', 'MAIL', 'RCPT', 'DATA')));
        }
        final received = latin1.decode(record.received.toBytes());
        for (final secret in secrets) {
          expect(received, isNot(contains(secret)), reason: secret);
        }
      }
      expect(child.fullLog, isNot(contains(_mailPassword)));
      expect(child.fullLog, isNot(contains(_ana)));
    }

    test(
      'when STARTTLS is not offered',
      () => withOperatorProcess((p) async {
        final smtp = await TestSmtpServer.start();
        addTearDown(smtp.close);
        final child = await send(p, smtp, credentials);
        await child.waitForOutput(RegExp(r'Sign-in mail not sent: \w+'));
        expectNothingSent(smtp, child);
      }),
    );

    test(
      'when the certificate is for another host',
      () => withOperatorProcess((p) async {
        // The certificate is for 127.0.0.1 and the child trusts its
        // issuer, but the setting names localhost.
        final smtp = await TestSmtpServer.start(tls: serverOne());
        addTearDown(smtp.close);
        final child = await send(p, smtp, {
          ...credentials,
          'host': 'localhost',
        }, environment: trustOne);
        await child.waitForOutput(RegExp(r'Sign-in mail not sent: \w+'));
        expectNothingSent(smtp, child);
      }),
    );

    test(
      'control: the same certificate and trust work for 127.0.0.1',
      () => withOperatorProcess((p) async {
        final smtp = await TestSmtpServer.start(tls: serverOne());
        addTearDown(smtp.close);
        final child = await send(
          p,
          smtp,
          credentials,
          environment: trustOne,
        );
        await Future.any([
          smtp.until(() => smtp.mails.length == 1),
          child
              .waitForOutput(RegExp('Sign-in mail not sent'), timeout: null)
              .then((_) => fail(child.output)),
        ]);
        expect(smtp.connections.single.upgraded, isTrue);
      }),
    );
  });

  test(
    'SI11 the server refuses an unsafe mail setting at startup',
    () => withOperatorProcess((p) async {
      final child = await p.startAccess(
        wait: false,
        overrides: _mail({
          'host': 'mail.example.test',
          'port': 25,
          'sender': _sender,
          'security': 'none',
        }, password: _mailPassword),
      );
      expect(await child.exitCode, isNot(0));
      expect(child.fullLog, contains('Start refused: signInMail'));
      expect(child.fullLog, isNot(contains(_mailPassword)));
    }),
  );

  for (final lease in [true, false]) {
    test(
      'SI25c a shutdown ${lease ? 'on stdin EOF' : 'on SIGTERM without a '
                'stdin lease'} drops a queued mail and logs only its count',
      () => withOperatorProcess((p) async {
        final smtp = await TestSmtpServer.start(
          behaviour: SmtpBehaviour.hang,
        );
        addTearDown(smtp.close);
        final api = await p.startAccess(
          overrides: {
            ..._mail(_setting(smtp)),
            if (!lease) 'CORRELIA_EXIT_ON_STDIN_CLOSE': '0',
          },
        );
        addTearDown(() async {
          if (!api.hasExited) await api.stop();
        });
        final pg = await p.connect();
        final busy = [for (var i = 0; i < mailSenders; i++) 's$i@example.test'];
        const queued = 'queued-si25c@example.test';
        for (final address in [...busy, queued]) {
          await seedInvitedWithCode(pg, address, '000000');
        }

        // Every sender holds a connection that never answers.
        for (final address in busy) {
          await _request(api, address);
        }
        await smtp.until(() => smtp.connections.length == mailSenders);
        final queuedId =
            (await pg.execute(
                  Sql.named('SELECT id FROM person WHERE email = @e'),
                  parameters: {'e': queued},
                )).single[0]!
                as int;
        await _request(api, queued);
        // The queued mail's code, never mailed.
        final code = await storedCode(pg, queuedId);

        final status = lease ? await api.closeStdin() : await api.stop();
        expect(status, anyOf(0, 143), reason: api.output);
        final lines = api.fullLog.split('\n');
        final dropped = lines.indexWhere(
          (l) =>
              l.contains('Sign-in mail queue closed: 1 queued mails dropped'),
        );
        final completed = lines.indexWhere(
          (l) => l.contains('SERVERPOD shutdown completed'),
        );
        expect(dropped, isNonNegative, reason: api.fullLog);
        expect(completed, greaterThan(dropped), reason: api.fullLog);
        expect(smtp.connections, hasLength(mailSenders));
        for (final secret in [code, queued, ...busy]) {
          expect(api.fullLog, isNot(contains(secret)), reason: secret);
        }
      }),
    );
  }
}
