import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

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
    final connection = _Connection();
    try {
      final sending = IOOverrides.runWithIOOverrides(
        () => send(
          message,
          // The server is on this computer, so the connection needs no TLS.
          SmtpServer(
            InternetAddress.loopbackIPv4.address,
            port: port,
            allowInsecure: true,
          ),
          timeout: stepLimit,
        ),
        connection,
      );
      // The library itself can wait for a silent server without end, and a
      // plain timeout would leave it sending after this call has failed.
      await sending.timeout(
        totalLimit,
        onTimeout: () {
          connection.abort();
          return sending;
        },
      );
    } on Object catch (error) {
      switch (error) {
        case _ when connection.aborted:
        case TimeoutException() || SmtpNoGreetingException():
          throw const SignInMailFailure(
            'the mail server did not answer in time',
          );
        case SocketException():
          throw const SignInMailFailure('the mail server cannot be reached');
        case MailerException():
          throw const SignInMailFailure('the mail server refused the message');
        default:
          rethrow;
      }
    }
  }
}

/// Keeps hold of the one socket a delivery opens, so it can be closed.
final class _Connection extends IOOverrides {
  Socket? _socket;

  /// Whether the delivery ran out of time.
  bool aborted = false;

  /// Closes the socket, now or as soon as it opens.
  void abort() {
    aborted = true;
    _socket?.destroy();
  }

  @override
  Future<Socket> socketConnect(
    Object? host,
    int port, {
    Object? sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) async {
    final socket = _socket = _PlainSocket(
      await super.socketConnect(
        host,
        port,
        sourceAddress: sourceAddress,
        sourcePort: sourcePort,
        timeout: timeout,
      ),
    );
    if (aborted) socket.destroy();
    return socket;
  }
}

/// A socket that never becomes a TLS one.
///
/// The library switches to TLS whenever a server offers it. The switch takes
/// the connection away from this socket, and closing it would do nothing. Only
/// the members the library uses are here.
final class _PlainSocket extends StreamView<Uint8List> implements Socket {
  _PlainSocket(this._socket) : super(_socket);

  final Socket _socket;

  @override
  void write(Object? object) {
    if (object == 'STARTTLS\r\n') {
      destroy();
      throw const SignInMailFailure(
        'the mail server offers TLS, which Correlia does not use',
      );
    }
    _socket.write(object);
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) => _socket.addStream(stream);

  @override
  Future<void> flush() => _socket.flush();

  @override
  Future<void> close() => _socket.close();

  @override
  void destroy() => _socket.destroy();

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
