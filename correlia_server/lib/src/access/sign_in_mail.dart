/// The sign-in mail setting, the SMTP mailer and the mail queue (D7, D8,
/// D16).
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'mail_send_job.dart';
import 'sign_in_address.dart';
import 'sign_in_codes.dart';

/// The config block of the sign-in mail setting.
const signInMailKey = 'signInMail';

/// The passwords-file key of the mail user's password.
const signInMailPasswordKey = 'signInMailPassword';

/// The fixed subject of every sign-in mail.
const signInMailSubject = 'Your Correlia sign-in code';

/// The fixed text of a sign-in mail holding [code].
String signInMailText(String code) =>
    'Your Correlia sign-in code is $code.\n'
    '\n'
    'It works for ${codeLifetime.inMinutes} minutes. If you did not ask for '
    'it, you can ignore this mail.\n';

/// How the mailer reaches the mail server.
enum MailSecurity {
  /// Plain SMTP upgraded with STARTTLS; refused when not offered.
  starttls,

  /// TLS from the first byte.
  tls,

  /// No encryption, allowed only for a loopback host.
  none,
}

/// A checked sign-in mail setting.
final class SignInMailConfig {
  /// A setting whose values passed [readSignInMail].
  const SignInMailConfig({
    required this.host,
    required this.port,
    required this.sender,
    required this.security,
    this.user,
    this.password,
    this.maxPerHour = defaultMailPerHour,
  });

  /// The mail server's host name or address.
  final String host;

  /// The mail server's port, 1 to 65535.
  final int port;

  /// The sender address.
  final String sender;

  /// How the connection is secured.
  final MailSecurity security;

  /// The user name, only with STARTTLS or TLS.
  final String? user;

  /// The user's password from the passwords file; never logged.
  final String? password;

  /// The server-wide limit of code requests per hour.
  final int maxPerHour;
}

/// What the sign-in mail setting came to.
sealed class MailSetting {
  const MailSetting();
}

/// No `signInMail` block: code requests answer `mail_not_configured`.
final class MailNotConfigured extends MailSetting {
  /// The missing setting.
  const MailNotConfigured();
}

/// A usable setting.
final class MailConfigured extends MailSetting {
  /// The setting [config].
  const MailConfigured(this.config);

  /// The checked setting.
  final SignInMailConfig config;
}

/// A setting that breaks a rule; startup stops and names [key].
final class MailRefused extends MailSetting {
  /// The setting is refused at [key] because of [reason].
  const MailRefused(this.key, this.reason);

  /// The offending key, such as `signInMail.port`.
  final String key;

  /// Why, without the value of any password.
  final String reason;
}

const _keys = {'host', 'port', 'sender', 'security', 'user', 'maxPerHour'};

/// Reads the `signInMail` [block] of the run-mode config and the mail
/// user's [password] from the passwords file.
MailSetting readSignInMail(Object? block, {String? password}) {
  if (block == null) {
    return password == null
        ? const MailNotConfigured()
        : const MailRefused(
            signInMailPasswordKey,
            'is set but there is no signInMail setting',
          );
  }
  if (block is! Map) {
    return const MailRefused(signInMailKey, 'must be a map');
  }
  for (final key in block.keys) {
    if (!_keys.contains(key)) {
      return MailRefused('$signInMailKey.$key', 'is not a known key');
    }
  }
  MailRefused refuse(String key, String reason) =>
      MailRefused('$signInMailKey.$key', reason);

  final host = block['host'];
  if (host is! String || host.isEmpty || !_plain(host) || host.contains(' ')) {
    return refuse('host', 'must be a host name or address');
  }
  final port = block['port'];
  if (port is! int || port < 1 || port > 65535) {
    return refuse('port', 'must be a whole number from 1 to 65535');
  }
  final sender = block['sender'];
  if (sender is! String || !_plain(sender) || parseAddress(sender) == null) {
    return refuse('sender', 'must be one mail address on one line');
  }
  final security = switch (block['security']) {
    'starttls' => MailSecurity.starttls,
    'tls' => MailSecurity.tls,
    'none' => MailSecurity.none,
    _ => null,
  };
  if (security == null) {
    return refuse('security', 'must be starttls, tls or none');
  }
  if (security == MailSecurity.none && !_loopback(host)) {
    return refuse('security', 'may be none only for a loopback host');
  }
  final user = block['user'];
  if (user != null) {
    if (user is! String || user.isEmpty || !_plain(user)) {
      return refuse('user', 'must be a user name on one line');
    }
    if (security == MailSecurity.none) {
      return refuse('user', 'is allowed only with starttls or tls');
    }
    if (password == null || password.isEmpty) {
      return const MailRefused(
        signInMailPasswordKey,
        'must be set in the passwords file when signInMail.user is set',
      );
    }
  } else if (password != null) {
    return const MailRefused(
      signInMailPasswordKey,
      'is set but signInMail.user is not',
    );
  }
  final maxPerHour = block['maxPerHour'] ?? defaultMailPerHour;
  if (maxPerHour is! int || maxPerHour < 1) {
    return refuse('maxPerHour', 'must be a whole number of at least 1');
  }
  return MailConfigured(
    SignInMailConfig(
      host: host,
      port: port,
      sender: sender,
      security: security,
      user: user as String?,
      password: user == null ? null : password,
      maxPerHour: maxPerHour,
    ),
  );
}

/// Whether [value] has no control character.
bool _plain(String value) => !value.codeUnits.any((c) => c < 0x20 || c == 0x7f);

/// Whether [host] names the loopback interface.
bool _loopback(String host) {
  final bare = host.startsWith('[') && host.endsWith(']')
      ? host.substring(1, host.length - 1)
      : host;
  if (bare.toLowerCase() == 'localhost') return true;
  return InternetAddress.tryParse(bare)?.isLoopback ?? false;
}

/// How one send ended.
sealed class MailOutcome {
  const MailOutcome();
}

/// The mail server took the mail.
final class MailSent extends MailOutcome {
  /// A sent mail.
  const MailSent();
}

/// The send failed; [errorClass] names the failure without its message.
final class MailFailed extends MailOutcome {
  /// A failed send of class [errorClass].
  const MailFailed(this.errorClass);

  /// The failure's class, such as `SmtpUnsecureException`.
  final String errorClass;
}

/// The send was abandoned at its deadline.
final class MailAbandoned extends MailOutcome {
  /// An abandoned send.
  const MailAbandoned();
}

/// Sends one sign-in mail: a validated address and a code, never free text.
// ignore: one_member_abstracts
abstract interface class SignInMailer {
  /// Sends [code] to [address]; gives up when [deadline] completes.
  Future<MailOutcome> send(String address, String code, Future<void> deadline);
}

/// The mail-send entry point's name: `bin/mail_send.dart` from source, and
/// the compiled `mail_send` next to a compiled server.
const mailSendName = 'mail_send';

/// The command that starts the mail-send entry point beside the running
/// server, or null when it is missing. A server run from source runs the
/// entry point's source with the same Dart; a compiled server runs the
/// compiled entry point in its own directory.
List<String>? mailSendCommand({
  Uri? script,
  String? executable,
}) {
  final self = script ?? Platform.script;
  final binary = executable ?? Platform.resolvedExecutable;
  if (self.isScheme('file') && self.path.endsWith('.dart')) {
    final source = File.fromUri(self.resolve('$mailSendName.dart'));
    return source.existsSync() ? [binary, source.path] : null;
  }
  final compiled = File.fromUri(
    File(binary).absolute.parent.uri.resolve(mailSendName),
  );
  return compiled.existsSync() ? [compiled.path] : null;
}

/// The SMTP mailer of D8: each send runs in its own child process, started
/// from [command] with an empty environment and given its job, password
/// included, on standard input. At the deadline the process is killed, and
/// with it its connection.
final class SmtpSignInMailer implements SignInMailer {
  /// A mailer for [config] that starts [command] per send. [testTrust],
  /// given only by the test hooks, names a PEM file of issuers the send
  /// trusts besides the system's.
  const SmtpSignInMailer(this.config, {required this.command, this.testTrust});

  /// The checked setting.
  final SignInMailConfig config;

  /// The mail-send entry point and its arguments, none of them secret.
  final List<String> command;

  /// A PEM file of extra trusted issuers, for tests only.
  final String? testTrust;

  @override
  Future<MailOutcome> send(
    String address,
    String code,
    Future<void> deadline,
  ) async {
    final Process process;
    try {
      process = await Process.start(
        command.first,
        command.skip(1).toList(),
        environment: const {},
        includeParentEnvironment: false,
      );
    } on Object catch (error) {
      return MailFailed(error.runtimeType.toString());
    }
    final result = Completer<MailOutcome>();
    final lines = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .toList();
    unawaited(process.stderr.drain<void>().catchError((_) {}));
    unawaited(
      process.exitCode.then((_) async {
        final outcome = switch (await lines.catchError((_) => <String>[])) {
          [mailSendSent, ...] => const MailSent(),
          [final line, ...] when line.startsWith(mailSendFailed) => MailFailed(
            line.substring(mailSendFailed.length),
          ),
          _ => const MailFailed('exit'),
        };
        if (!result.isCompleted) result.complete(outcome);
      }),
    );
    unawaited(
      deadline.then((_) {
        if (result.isCompleted) return;
        result.complete(const MailAbandoned());
        // Killed here, not after the input is written: a child that never
        // reads would otherwise hold the write, and the sender, forever.
        process.kill(ProcessSignal.sigkill);
      }),
    );
    try {
      process.stdin.writeln(
        encodeMailSendJob((
          host: config.host,
          port: config.port,
          security: config.security.name,
          user: config.user,
          password: config.password,
          sender: config.sender,
          address: address,
          subject: signInMailSubject,
          text: signInMailText(code),
          trust: testTrust,
        )),
      );
      unawaited(process.stdin.close().catchError((Object _) {}));
    } on Object {
      // A process that is already gone shows in its exit.
    }
    unawaited(process.stdin.done.catchError((Object _) {}));
    final outcome = await result.future;
    // The process is gone, and with it its connection, before the sender
    // moves on.
    await process.exitCode;
    return outcome;
  }
}

/// The clock of the mail queue: the time a mail waits and the send
/// deadline.
abstract interface class MailClock {
  /// The current instant.
  DateTime now();

  /// Completes once [duration] has passed.
  Future<void> after(Duration duration);
}

/// The wall clock.
final class SystemMailClock implements MailClock {
  /// The wall clock.
  const SystemMailClock();

  @override
  DateTime now() => DateTime.now();

  @override
  Future<void> after(Duration duration) => Future<void>.delayed(duration);
}

/// Slots in the queue of one process.
const mailQueueSlots = 100;

/// Senders per process.
const mailSenders = 4;

/// How long one send may take.
const mailSendDeadline = Duration(seconds: 30);

/// A queued mail this old or older is dropped when a sender takes it.
const mailMaxAge = Duration(minutes: 2);

/// The mail queue of D16: [capacity] slots reserved before the request's
/// transaction, [senders] senders, a [sendDeadline] per send and a
/// [maxAge] after which a queued mail is dropped.
final class SmtpMailQueue implements MailQueue {
  /// A queue that sends through [mailer] and logs through [log].
  SmtpMailQueue({
    required this.mailer,
    required this.log,
    this.clock = const SystemMailClock(),
    this.capacity = mailQueueSlots,
    this.senders = mailSenders,
    this.sendDeadline = mailSendDeadline,
    this.maxAge = mailMaxAge,
  });

  /// The mailer.
  final SignInMailer mailer;

  /// Log lines; never an address or a code.
  final void Function(String line) log;

  /// The queue's clock.
  final MailClock clock;

  /// Slots, reserved and queued together.
  final int capacity;

  /// Sends at once.
  final int senders;

  /// The deadline of one send.
  final Duration sendDeadline;

  /// The age at which a queued mail is dropped.
  final Duration maxAge;

  final _queued = Queue<({String address, String code, DateTime at})>();
  var _reserved = 0;
  var _active = 0;
  var _closed = false;
  final _stop = Completer<void>();

  @override
  MailSlot? reserve() {
    if (_closed || _reserved + _queued.length >= capacity) return null;
    _reserved++;
    return _QueueSlot(this);
  }

  void _enqueue(String address, String code) {
    _reserved--;
    if (_closed) return;
    _queued.add((address: address, code: code, at: clock.now()));
    if (_active < senders) {
      _active++;
      unawaited(_sender());
    }
  }

  Future<void> _sender() async {
    try {
      while (!_closed && _queued.isNotEmpty) {
        final mail = _queued.removeFirst();
        if (clock.now().difference(mail.at) >= maxAge) {
          log(
            'Sign-in mail dropped: it waited ${maxAge.inMinutes} minutes or '
            'more in the queue',
          );
          continue;
        }
        final outcome = await mailer.send(
          mail.address,
          mail.code,
          Future.any([clock.after(sendDeadline), _stop.future]),
        );
        switch (outcome) {
          case MailSent():
            break;
          case MailFailed(:final errorClass):
            log('Sign-in mail not sent: $errorClass');
          case MailAbandoned() when _closed:
            log('Sign-in mail not sent: abandoned when the queue closed');
          case MailAbandoned():
            log(
              'Sign-in mail not sent: abandoned after '
              '${sendDeadline.inSeconds} seconds',
            );
        }
      }
    } finally {
      _active--;
    }
  }

  /// Drops every queued mail and logs how many, and abandons the sends
  /// under way; later mails are refused.
  void close() {
    _closed = true;
    if (!_stop.isCompleted) _stop.complete();
    final dropped = _queued.length;
    _queued.clear();
    log('Sign-in mail queue closed: $dropped queued mails dropped');
  }
}

final class _QueueSlot implements MailSlot {
  _QueueSlot(this.queue);

  final SmtpMailQueue queue;
  var _used = false;

  @override
  void send(String address, String code) {
    if (_used) return;
    _used = true;
    queue._enqueue(address, code);
  }

  @override
  void release() {
    if (_used) return;
    _used = true;
    queue._reserved--;
  }
}
