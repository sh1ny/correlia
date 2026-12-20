import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/access/sign_in_mail.dart';
import 'package:test/test.dart';

import '../../support/test_smtp_server.dart';

const _fixtures = '../correlia_icinga2_notify/test/fixtures';
const _password = 'correlia-unit-send-password-5c4b3a';
const _address = 'ana@example.test';
const _code = '482913';

/// How soon after the deadline the mail server must see the connection
/// closed: a bound on a kill, not a wait.
const _closeBound = Duration(seconds: 2);

SignInMailConfig _config(
  TestSmtpServer smtp,
  MailSecurity security, {
  String? user,
  String? password,
}) => SignInMailConfig(
  host: '127.0.0.1',
  port: smtp.port,
  sender: 'correlia@example.test',
  security: security,
  user: user,
  password: password,
);

SecurityContext _serverOne() => SecurityContext()
  ..useCertificateChain('$_fixtures/server_one.pem')
  ..usePrivateKey('$_fixtures/server_one.key');

void main() {
  group('a send killed at its deadline closes its connection', () {
    final cases = <String, (Future<TestSmtpServer> Function(), MailSecurity)>{
      'plain': (
        () => TestSmtpServer.start(behaviour: SmtpBehaviour.hang),
        MailSecurity.none,
      ),
      'STARTTLS': (
        () => TestSmtpServer.start(
          behaviour: SmtpBehaviour.hang,
          tls: _serverOne(),
        ),
        MailSecurity.starttls,
      ),
      'TLS': (
        () => TestSmtpServer.start(
          behaviour: SmtpBehaviour.hang,
          tls: _serverOne(),
          implicitTls: true,
        ),
        MailSecurity.tls,
      ),
    };
    for (final MapEntry(key: mode, value: (start, security)) in cases.entries) {
      test(mode, () async {
        final smtp = await start();
        addTearDown(smtp.close);
        final mailer = SmtpSignInMailer(
          _config(smtp, security),
          command: testMailSendCommand(),
          testTrust: File('$_fixtures/ca_one.pem').absolute.path,
        );
        final deadline = Completer<void>();
        final sending = mailer.send(_address, _code, deadline.future);

        // The connection is as secure as the mode makes it, and the
        // server will never answer on it.
        await smtp.until(
          () =>
              smtp.open == 1 &&
              (security == MailSecurity.none ||
                  smtp.connections.single.upgraded),
        );
        final clock = Stopwatch()..start();
        deadline.complete();

        expect(await sending, isA<MailAbandoned>());
        await smtp.until(() => smtp.open == 0).timeout(_closeBound);
        expect(clock.elapsed, lessThan(_closeBound));
        expect(smtp.connections, hasLength(1));
      });
    }
  });

  test('the deadline kills a child that never reads its input', () async {
    final smtp = await TestSmtpServer.start();
    addTearDown(smtp.close);
    // A job far larger than a pipe holds, so writing it blocks until the
    // child reads, which this child never does.
    final mailer = SmtpSignInMailer(
      _config(smtp, MailSecurity.none, user: 'u' * (1 << 20)),
      command: ['sleep', '300'],
    );
    final deadline = Completer<void>();
    final sending = mailer.send(_address, _code, deadline.future);
    // Let the process start and the write fill its pipe.
    await pumpEventQueue(times: 50);
    deadline.complete();
    expect(
      await sending.timeout(_closeBound, onTimeout: () => const MailSent()),
      isA<MailAbandoned>(),
    );
  });

  test('the password reaches the process only on its input', () async {
    final smtp = await TestSmtpServer.start();
    addTearDown(smtp.close);
    final report = File(
      '${Directory.systemTemp.createTempSync('mail_send_probe_').path}'
      '/report.json',
    );
    addTearDown(() => report.parent.deleteSync(recursive: true));
    final mailer = SmtpSignInMailer(
      _config(smtp, MailSecurity.starttls, user: 'mailer', password: _password),
      command: [
        Platform.resolvedExecutable,
        File('test/support/mail_send_probe.dart').absolute.path,
        report.path,
      ],
    );

    final outcome = await mailer.send(
      _address,
      _code,
      Completer<void>().future,
    );

    expect(outcome, isA<MailSent>());
    final seen = jsonDecode(report.readAsStringSync()) as Map<String, Object?>;
    expect(jsonEncode(seen['args']), isNot(contains(_password)));
    expect(jsonEncode(seen['environment']), isNot(contains(_password)));
    expect(
      seen['environment'],
      isNot(contains('SERVERPOD_PASSWORD_signInMailPassword')),
    );
    expect(seen['stdin'], contains(_password));
  });

  test('a failed send reports its class only', () async {
    final smtp = await TestSmtpServer.start(behaviour: SmtpBehaviour.refuse);
    addTearDown(smtp.close);
    final outcome = await SmtpSignInMailer(
      _config(smtp, MailSecurity.none),
      command: testMailSendCommand(),
    ).send(_address, _code, Completer<void>().future);

    expect(outcome, isA<MailFailed>());
    final failed = outcome as MailFailed;
    expect(failed.errorClass, matches(RegExp(r'^\w+$')));
  });

  test('a missing entry point is found missing', () {
    final empty = Directory.systemTemp.createTempSync('mail_send_missing_');
    addTearDown(() => empty.deleteSync(recursive: true));
    expect(
      mailSendCommand(script: Uri.file('${empty.path}/main.dart')),
      isNull,
    );
    expect(
      mailSendCommand(
        script: Uri.file('${empty.path}/main'),
        executable: '${empty.path}/main',
      ),
      isNull,
    );
    File('${empty.path}/$mailSendName').writeAsStringSync('');
    expect(
      mailSendCommand(
        script: Uri.file('${empty.path}/main'),
        executable: '${empty.path}/main',
      ),
      ['${empty.path}/$mailSendName'],
    );
  });
}
