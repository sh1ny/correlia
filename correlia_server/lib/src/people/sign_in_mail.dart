import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:email_validator/email_validator.dart';
import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';

import '../ingest/bootstrap.dart' show BootstrapError, readBootstrapFile;

/// Why a sign-in code did not reach the mail server.
///
/// Carries only a category. Library errors can repeat the address or the
/// server's reply, so they never leave [SmtpSignInMail].
final class SignInMailFailure implements Exception {
  /// Creates a failure of [category].
  const SignInMailFailure(this.category);

  /// The fixed text for the server log.
  final String category;

  @override
  String toString() => category;
}

/// Sends one sign-in code to one mailbox.
abstract interface class SignInMail {
  /// Completes once the mail server accepted the message.
  ///
  /// Throws a [SignInMailFailure] otherwise.
  Future<void> sendCode(String address, String code);
}

/// The sender of a server whose installer configured no mail server.
final class NoSignInMail implements SignInMail {
  /// Creates the sender.
  const NoSignInMail();

  @override
  Future<void> sendCode(String address, String code) async =>
      throw const SignInMailFailure('no mail server is configured');
}

/// Sends codes through the installer's mail server.
final class SmtpSignInMail implements SignInMail {
  /// Creates a sender for the server on loopback [port], without a login.
  ///
  /// The connection uses TLS only if the server offers STARTTLS.
  SmtpSignInMail.local({
    required int port,
    required this.sender,
  }) : server = SmtpServer(
         InternetAddress.loopbackIPv4.address,
         port: port,
         allowInsecure: true,
       );

  /// Creates a sender that requires verified TLS for [host] and a login.
  ///
  /// With [implicitTls] the connection starts with TLS, as on port 465.
  /// Otherwise the server must offer STARTTLS. The login is LOGIN or PLAIN.
  SmtpSignInMail.remote({
    required String host,
    required int port,
    required this.sender,
    required String username,
    required String password,
    required bool implicitTls,
  }) : server = SmtpServer(
         host,
         port: port,
         username: username,
         password: password,
         ssl: implicitTls,
       );

  /// The mail server, how to connect to it and the login.
  final SmtpServer server;

  /// The address the mail comes from.
  final String sender;

  /// The longest wait for one delivery.
  static const _limit = Duration(seconds: 15);

  /// Reads the installer's mail settings and password file.
  ///
  /// Any of the host, username and password file settings, even an empty one,
  /// asks for a remote server and then all five are required. Mail is optional:
  /// the first missing or unusable setting is logged by name and codes are then
  /// not sent, while everything else keeps working.
  static Future<SignInMail> fromEnvironment(
    Map<String, String> environment,
    void Function(String line) log,
  ) async {
    const host = 'CORRELIA_SMTP_HOST';
    const port = 'CORRELIA_SMTP_PORT';
    const sender = 'CORRELIA_SMTP_SENDER';
    const username = 'CORRELIA_SMTP_USERNAME';
    const passwordFile = 'CORRELIA_SMTP_PASSWORD_FILE';
    const remoteOnly = [host, username, passwordFile];

    SignInMail unusable(String setting) {
      log('Sign-in codes cannot be sent: $setting is missing or invalid');
      return const NoSignInMail();
    }

    String value(String setting) => environment[setting] ?? '';

    final remote = remoteOnly.any(environment.containsKey);
    if (remote) {
      for (final setting in remoteOnly) {
        if (value(setting).trim().isEmpty) return unusable(setting);
      }
    }
    final portNumber = int.tryParse(value(port));
    if (portNumber == null || portNumber < 1 || portNumber > 65535) {
      return unusable(port);
    }
    // Top-level domains are allowed for local senders such as
    // `correlia@localhost`, international addresses are not. Quoted names are
    // valid too, but the mail library refuses some of them.
    if (!EmailValidator.validate(value(sender), true, false) ||
        value(sender).contains('"')) {
      return unusable(sender);
    }
    if (!remote) {
      return SmtpSignInMail.local(port: portNumber, sender: value(sender));
    }
    final password = await _readPassword(value(passwordFile));
    if (password == null) return unusable(passwordFile);
    return SmtpSignInMail.remote(
      host: value(host),
      port: portNumber,
      sender: value(sender),
      username: value(username),
      password: password,
      implicitTls: portNumber == 465,
    );
  }

  /// The one line in the private file at [path], or null if it is unusable.
  static Future<String?> _readPassword(String path) async {
    try {
      final bytes = await readBootstrapFile(
        path,
        'smtp_password',
        cap: 4096,
        private: true,
      );
      final line = ascii.decode(bytes).replaceFirst(RegExp(r'\r?\n$'), '');
      return line.isEmpty || line.contains(RegExp(r'[\r\n]')) ? null : line;
    } on BootstrapError {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// Completes once the mail server accepted the message.
  ///
  /// Throws a [SignInMailFailure] otherwise, at the latest after 15 seconds.
  /// That ends only the wait. The send is not cancelled: the message can still
  /// arrive, and a server that stalls the TLS handshake keeps the socket open
  /// until the connection dies. The late result is dropped.
  @override
  Future<void> sendCode(String address, String code) async {
    final message = Message()
      ..from = Address(sender)
      ..recipients.add(Address(address))
      ..subject = 'Your Correlia sign-in code'
      ..text =
          'Your sign-in code is $code. It works once and expires in 10 '
          'minutes.\n\nIf you did not ask for it, ignore this message.\n';
    try {
      // The library applies its limit to each step. The same limit around the
      // whole send never cuts a slow reply short of the full wait.
      await send(message, server, timeout: _limit).timeout(_limit);
    } on Object catch (error) {
      throw SignInMailFailure(switch (error) {
        TimeoutException() ||
        SmtpNoGreetingException() => 'the mail server did not answer in time',
        TlsException() || SmtpUnsecureException() =>
          'the mail server could not establish a trusted TLS connection',
        SmtpClientAuthenticationException() =>
          'the mail server refused the login',
        SocketException() => 'the mail server cannot be reached',
        MailerException() => 'the mail server refused the message',
        _ => 'the sign-in mail could not be sent',
      });
    }
  }
}
