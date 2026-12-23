import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// How a [SmtpReceiver] answers.
enum SmtpAnswer {
  /// Takes every message.
  accept,

  /// Refuses every recipient, repeating the address as real servers do.
  reject,

  /// Takes a message but answers only after [SmtpReceiver.release], with a
  /// refusal that repeats the message.
  held,
}

/// When a [SmtpReceiver] turns TLS on.
enum SmtpTls {
  /// Never.
  none,

  /// After the client asks for it.
  startTls,

  /// Never, although it offers STARTTLS: it refuses the command.
  refused,

  /// Before the greeting.
  implicit,
}

/// The private files of a test certificate authority.
const smtpCertificates = '../correlia_icinga2_notify/test/fixtures';

/// A private loopback SMTP server that keeps what it receives.
final class SmtpReceiver {
  SmtpReceiver._(this._server, this._tls, this._auth, this._login) {
    _server.listen(_serve);
  }

  /// Starts a receiver on a free loopback port.
  ///
  /// It offers [auth], `LOGIN` or `PLAIN`, even before TLS, and accepts
  /// [login] only. It takes mail without a login too, so that only the sender
  /// can insist on one. Its certificate is valid for `127.0.0.1`.
  static Future<SmtpReceiver> start({
    SmtpTls tls = SmtpTls.none,
    String? auth,
    ({String username, String password})? login,
  }) async => SmtpReceiver._(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    tls,
    auth,
    login,
  );

  final ServerSocket _server;
  final SmtpTls _tls;
  final String? _auth;
  final ({String username, String password})? _login;
  final _open = <Socket>{};
  final _arrivals = StreamController<void>.broadcast(sync: true);

  /// The answer given to new connections.
  SmtpAnswer answer = SmtpAnswer.accept;

  final _held = Completer<void>();
  final _released = Completer<void>();
  final _ended = Completer<void>();

  /// Completes when a held message is waiting for its answer.
  Future<void> get held => _held.future;

  /// Answers the held message.
  void release() => _released.complete();

  /// Completes when the first connection is over.
  Future<void> get ended => _ended.future;

  /// The accepted messages, oldest first.
  final messages = <({List<String> recipients, String data})>[];

  /// Every connection and command in order, without credentials or messages.
  final conversation = <String>[];

  /// The port to send to.
  int get port => _server.port;

  /// The six-digit code in each message to [address], oldest first.
  List<String> codesFor(String address) => [
    for (final message in messages)
      if (message.recipients.contains(address))
        RegExp(r'code is ([0-9]{6})').firstMatch(message.data)![1]!,
  ];

  /// Completes once [count] messages to [address] arrived, with their codes.
  Future<List<String>> waitForCodes(String address, int count) async {
    while (codesFor(address).length < count) {
      await _arrivals.stream.first;
    }
    return codesFor(address);
  }

  Future<Socket> _secure(Socket socket) async {
    final secure = await SecureSocket.secureServer(
      socket,
      SecurityContext()
        ..useCertificateChain('$smtpCertificates/server_one.pem')
        ..usePrivateKey('$smtpCertificates/server_one.key'),
    );
    secure.done.ignore();
    _open.add(secure);
    conversation.add('TLS');
    return secure;
  }

  static StreamIterator<String> _lines(Socket socket) => StreamIterator(
    socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter()),
  );

  Future<void> _serve(Socket plain) async {
    var socket = plain;
    _open.add(socket);
    conversation.add('connect');
    socket.done.ignore();
    final mode = answer;
    void reply(String line) => socket.write('$line\r\n');
    final recipients = <String>[];
    try {
      if (_tls == SmtpTls.implicit) socket = await _secure(socket);
      var lines = _lines(socket);
      reply('220 receiver.invalid');

      /// Asks for one base64 answer.
      Future<String> ask(String prompt) async {
        reply('334 $prompt');
        await lines.moveNext();
        return utf8.decode(base64Decode(lines.current));
      }

      while (await lines.moveNext()) {
        final line = lines.current;
        conversation.add(
          line.startsWith(RegExp('EHLO|HELO')) ? line.substring(0, 4) : line,
        );
        switch (line.split(':').first.toUpperCase()) {
          case 'RCPT TO' when mode == SmtpAnswer.reject:
            reply('550 no mailbox ${line.substring(8)}');
          case 'RCPT TO':
            recipients.add(RegExp('<(.*)>').firstMatch(line)![1]!);
            reply('250 ok');
          case 'DATA':
            reply('354 go on');
            final data = StringBuffer();
            while (true) {
              if (!await lines.moveNext()) return;
              if (lines.current == '.') break;
              data.writeln(lines.current);
            }
            if (mode == SmtpAnswer.held) {
              _held.complete();
              await _released.future;
              reply('554 ${_readable('$data').replaceAll('\n', ' ')}');
              continue;
            }
            messages.add((
              recipients: [...recipients],
              data: _readable('$data'),
            ));
            reply('250 kept');
            _arrivals.add(null);
          case final hello when hello.startsWith('EHLO'):
            reply('250-receiver.invalid');
            if (_tls case SmtpTls.startTls || SmtpTls.refused
                when socket == plain) {
              reply('250-STARTTLS');
            }
            if (_auth != null) reply('250-AUTH $_auth');
            reply('250 HELP');
          case 'STARTTLS' when _tls == SmtpTls.refused:
            reply('454 not now');
          case 'STARTTLS':
            reply('220 go on');
            socket = await _secure(socket);
            lines = _lines(socket);
          case 'AUTH LOGIN' || 'AUTH PLAIN':
            final [username, password] = line.endsWith('LOGIN')
                ? [
                    await ask(base64Encode(utf8.encode('Username:'))),
                    await ask(base64Encode(utf8.encode('Password:'))),
                  ]
                : (await ask('')).split('\u0000').sublist(1);
            if ((username: username, password: password) == _login) {
              conversation.add('logged in');
              reply('235 ok');
            } else {
              reply('535 $username may not log in with $password');
            }
          case 'QUIT':
            await socket.close();
          default:
            reply('250 ok');
        }
      }
    } on IOException {
      // The sender gave up or refused the certificate.
    } finally {
      _open
        ..remove(plain)
        ..remove(socket);
      socket.destroy();
      if (!_ended.isCompleted) _ended.complete();
    }
  }

  /// Stops listening and drops open connections.
  Future<void> close() async {
    await _server.close();
    for (final socket in [..._open]) {
      socket.destroy();
    }
  }
}

/// The message with its text decoded, the way a mail client shows it.
String _readable(String data) {
  final split = data.indexOf('\n\n');
  final head = data.substring(0, split);
  final body = data.substring(split + 2);
  return head.toLowerCase().contains('content-transfer-encoding: base64')
      ? '$head\n\n${utf8.decode(base64Decode(body.replaceAll('\n', '')))}'
      : data;
}
