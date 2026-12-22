import 'dart:async';
import 'dart:io';

import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';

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

/// Sends codes through an SMTP server on this computer.
final class SmtpSignInMail implements SignInMail {
  /// Creates a sender for the server on loopback [port].
  const SmtpSignInMail({
    required this.port,
    required this.sender,
    this.stepLimit = const Duration(seconds: 5),
    this.totalLimit = const Duration(seconds: 15),
  });

  /// The port to connect to. The host is always loopback.
  final int port;

  /// The address the mail comes from.
  final String sender;

  /// The longest wait for the connection and for each reply.
  final Duration stepLimit;

  /// The longest wait for the whole delivery.
  final Duration totalLimit;

  /// Reads the installer's mail settings.
  ///
  /// Mail is optional: a missing or unusable setting is logged and codes are
  /// then not sent, while everything else keeps working.
  static SignInMail fromEnvironment(
    Map<String, String> environment,
    void Function(String line) log,
  ) {
    final port = int.tryParse(environment['CORRELIA_SMTP_PORT'] ?? '');
    final sender = environment['CORRELIA_SMTP_SENDER'];
    if (port == null || port < 1 || port > 65535 || sender == null) {
      log(
        'Sign-in codes cannot be sent: set CORRELIA_SMTP_PORT and '
        'CORRELIA_SMTP_SENDER',
      );
      return const NoSignInMail();
    }
    return SmtpSignInMail(port: port, sender: sender);
  }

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
      await send(
        message,
        // The server is on this computer, so the connection needs no TLS.
        SmtpServer(
          InternetAddress.loopbackIPv4.address,
          port: port,
          allowInsecure: true,
        ),
        timeout: stepLimit,
      ).timeout(totalLimit);
    } on TimeoutException {
      throw const SignInMailFailure('the mail server did not answer in time');
    } on SocketException {
      throw const SignInMailFailure('the mail server cannot be reached');
    } on MailerException {
      throw const SignInMailFailure('the mail server refused the message');
    }
  }
}
