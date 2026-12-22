import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// How a [SmtpReceiver] answers.
enum SmtpAnswer {
  /// Takes every message.
  accept,

  /// Refuses every recipient, repeating the address as real servers do.
  reject,

  /// Accepts connections but never says anything.
  silent,

  /// Answers a recipient only after [SmtpReceiver.resume].
  stalled,

  /// Offers TLS, agrees to it and then never starts it.
  tls,
}

/// A private loopback SMTP server that keeps what it receives.
final class SmtpReceiver {
  SmtpReceiver._(this._server) {
    _server.listen(_serve);
  }

  /// Starts a receiver on a free loopback port.
  static Future<SmtpReceiver> start() async =>
      SmtpReceiver._(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));

  final ServerSocket _server;
  final _open = <Socket>{};
  final _arrivals = StreamController<void>.broadcast(sync: true);

  /// The answer given to new connections.
  SmtpAnswer answer = SmtpAnswer.accept;

  final _resumed = Completer<void>();
  final _ended = Completer<void>();

  /// Completes when the first connection is over.
  Future<void> get ended => _ended.future;

  /// Lets a stalled conversation go on.
  void resume() => _resumed.complete();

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

  Future<void> _serve(Socket socket) async {
    _open.add(socket);
    conversation.add('connect');
    socket.done.ignore();
    final mode = answer;
    void reply(String line) => socket.write('$line\r\n');
    if (mode != SmtpAnswer.silent) reply('220 receiver.invalid');
    final recipients = <String>[];
    StringBuffer? data;
    try {
      await for (final line
          in socket
              .cast<List<int>>()
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        if (mode == SmtpAnswer.silent) continue;
        if (data != null) {
          if (line == '.') {
            messages.add((
              recipients: [...recipients],
              data: _readable('$data'),
            ));
            data = null;
            reply('250 kept');
            _arrivals.add(null);
          } else {
            data.writeln(line);
          }
          continue;
        }
        conversation.add(line.startsWith('EHLO') ? 'EHLO' : line);
        switch (line.split(':').first.toUpperCase()) {
          case 'RCPT TO' when mode == SmtpAnswer.reject:
            reply('550 no mailbox ${line.substring(8)}');
          case 'RCPT TO':
            if (mode == SmtpAnswer.stalled) await _resumed.future;
            recipients.add(RegExp('<(.*)>').firstMatch(line)![1]!);
            reply('250 ok');
          case 'DATA':
            data = StringBuffer();
            reply('354 go on');
          case final hello
              when mode == SmtpAnswer.tls && hello.startsWith('EHLO'):
            reply('250 STARTTLS');
          case 'QUIT':
            await socket.close();
          default:
            reply('250 ok');
        }
      }
    } on SocketException {
      // The sender gave up.
    } finally {
      _open.remove(socket);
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
