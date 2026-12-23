import 'dart:async';
import 'dart:io';

import 'package:correlia_server/src/people/sign_in_mail.dart';
import 'package:correlia_server/src/people/sign_in_runtime.dart';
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

  test('local mail uses an offered STARTTLS without a login', () async {
    final receiver = await receive(tls: SmtpTls.startTls, auth: 'LOGIN');
    await SmtpSignInMail.local(
      port: receiver.port,
      sender: 'correlia@example.test',
    ).sendCode('sam@example.test', '123456');
    await receiver.ended;
    expect(receiver.conversation, [
      'connect',
      'EHLO',
      'STARTTLS',
      'TLS',
      'EHLO',
      ..._submission.skip(1),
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

  test('refused STARTTLS sends nothing private', () async {
    final receiver = await receive(tls: SmtpTls.refused, auth: 'LOGIN');
    await expectLater(submit(receiver), failsWith(_noTls));
    await receiver.ended;
    // The library greets the server again without TLS and must stop there.
    expect(receiver.conversation, ['connect', 'EHLO', 'STARTTLS', 'HELO']);
  });

  test('implicit TLS refuses a trusted certificate for another name', () async {
    final receiver = await receive(tls: SmtpTls.implicit, auth: 'LOGIN');
    await expectLater(
      submit(receiver, host: 'localhost', implicitTls: true),
      failsWith(_noTls),
    );
    await receiver.ended;
    expect(receiver.conversation, ['connect']);
  });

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
      final output = <String>[];
      await _capture(
        output,
        () => expectLater(
          submit(receiver, password: 'another-password'),
          failsWith('the mail server refused the login'),
        ),
      );
      await receiver.ended;
      expect(output, isEmpty);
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

  test('deadline returns while held and a late error stays private', () async {
    final receiver = await receive(tls: SmtpTls.startTls, auth: 'LOGIN');
    receiver.answer = SmtpAnswer.held;
    final timers = _ManualTimers();
    final outcomes = <String>[];
    final leaks = <String>[];
    final returned = Completer<void>();
    unawaited(
      runZonedGuarded(
        () => _capture(leaks, () => submit(receiver))
            .then(
              (_) => outcomes.add('sent'),
              onError: (Object e) => outcomes.add('$e'),
            )
            .whenComplete(returned.complete),
        (error, _) => leaks.add('$error'),
        zoneSpecification: ZoneSpecification(
          // Dart's sockets use timers without a delay to run their next step.
          createTimer: (_, parent, zone, delay, callback) =>
              delay == Duration.zero
              ? parent.createTimer(zone, delay, callback)
              : timers.create(delay, callback),
        ),
      ),
    );

    await receiver.held;
    expect(timers.dueWithin(const Duration(seconds: 14)), isEmpty);

    // Only the deadline of the whole send fires. The library's timer for the
    // held reply, which started later, does not.
    timers.fireAt(const Duration(seconds: 15));
    await returned.future;
    expect(outcomes, ['the mail server did not answer in time']);

    receiver.release();
    await receiver.ended;
    await pumpEventQueue();
    expect(outcomes, hasLength(1));
    expect(leaks, isEmpty);
  });
}

/// Runs [body] and adds all it prints or logs to [output], even afterwards.
///
/// The operator log is one static, so it stays captured until the test ends.
Future<void> _capture(List<String> output, Future<void> Function() body) {
  final log = SignInRuntime.log;
  addTearDown(() => SignInRuntime.log = log);
  SignInRuntime.log = output.add;
  final sink = _RecordingStdout(output);
  return IOOverrides.runZoned(
    () => runZoned(
      body,
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => output.add(line),
      ),
    ),
    stdout: () => sink,
    stderr: () => sink,
  );
}

/// Keeps the arguments of every call, whichever way it writes.
final class _RecordingStdout implements Stdout {
  _RecordingStdout(this._output);

  final List<String> _output;

  @override
  void noSuchMethod(Invocation invocation) =>
      _output.add('${invocation.positionalArguments}');
}

/// Timers that all count from the start and fire only when the test says so.
final class _ManualTimers {
  final _timers = <_ManualTimer>[];

  Timer create(Duration delay, void Function() callback) {
    final timer = _ManualTimer(delay, callback);
    _timers.add(timer);
    return timer;
  }

  /// The waiting timers that would fire within [span] of the start.
  Iterable<Duration> dueWithin(Duration span) => [
    for (final timer in _timers)
      if (timer.isActive && timer.due <= span) timer.due,
  ];

  /// Fires the oldest waiting timer with a delay of [due].
  void fireAt(Duration due) =>
      _timers.firstWhere((t) => t.isActive && t.due == due).fire();
}

final class _ManualTimer implements Timer {
  _ManualTimer(this.due, this._callback);

  final Duration due;
  final void Function() _callback;

  @override
  bool isActive = true;

  @override
  int get tick => 0;

  @override
  void cancel() => isActive = false;

  void fire() {
    isActive = false;
    _callback();
  }
}
