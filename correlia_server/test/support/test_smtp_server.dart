import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_server/src/access/sign_in_mail.dart';

/// The mail-send entry point as a server run from source finds it, for
/// tests that build their own mailer.
List<String> testMailSendCommand() =>
    mailSendCommand(script: Uri.file(File('bin/main.dart').absolute.path))!;

/// How the [TestSmtpServer] answers.
enum SmtpBehaviour {
  /// Takes every mail.
  accept,

  /// Refuses every message at its end of data.
  refuse,

  /// Accepts connections and never answers once the connection is as
  /// secure as it gets: at once in plain mode, after the STARTTLS upgrade
  /// when the server offers it, and after the handshake with implicit TLS.
  hang,
}

/// One mail the server took.
typedef TestMail = ({String from, List<String> to, String data});

/// One connection's record: every command line, as received.
final class SmtpConnectionRecord {
  /// Command lines, in order; message data is not included.
  final commands = <String>[];

  /// Whether the connection was upgraded with STARTTLS.
  var upgraded = false;

  /// Raw bytes received before and after any upgrade, for checks that no
  /// secret crossed the connection.
  final received = BytesBuilder();
}

/// A run-owned SMTP server on loopback for the mail tests. It speaks just
/// enough SMTP for the mailer: EHLO, optional STARTTLS, MAIL, RCPT, DATA,
/// RSET, NOOP and QUIT.
final class TestSmtpServer {
  TestSmtpServer._(this._server, this.behaviour, this._tls, this._implicit);

  /// Starts a server on 127.0.0.1 that offers STARTTLS with [tls] when
  /// given, or, with [implicitTls], speaks TLS from the first byte.
  static Future<TestSmtpServer> start({
    SmtpBehaviour behaviour = SmtpBehaviour.accept,
    SecurityContext? tls,
    bool implicitTls = false,
  }) async {
    if (implicitTls) {
      final server = await SecureServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
        tls!,
      );
      final smtp = TestSmtpServer._(server, behaviour, null, true);
      // A failed handshake only ends that connection.
      server.listen(smtp._serve, onError: (Object _) {});
      return smtp;
    }
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final smtp = TestSmtpServer._(server, behaviour, tls, false);
    server.listen(smtp._serve);
    return smtp;
  }

  final Stream<Socket> _server;
  final bool _implicit;
  final SecurityContext? _tls;

  /// How the server answers.
  SmtpBehaviour behaviour;

  /// The port.
  int get port => switch (_server) {
    final ServerSocket server => server.port,
    final SecureServerSocket server => server.port,
    _ => throw StateError('no port'),
  };

  /// Mails taken, in order.
  final mails = <TestMail>[];

  /// Mails the server refused at their end of data, in order.
  final refused = <TestMail>[];

  /// Every connection's record, in accept order.
  final connections = <SmtpConnectionRecord>[];

  /// Connections open now, and the most open at once.
  var open = 0;

  /// The most connections open at once.
  var mostOpen = 0;

  final _changes = StreamController<void>.broadcast();
  final _sockets = <Socket>{};

  /// Completes once [condition] holds, checked after every change.
  Future<void> until(bool Function() condition) async {
    if (condition()) return;
    await for (final _ in _changes.stream) {
      if (condition()) return;
    }
  }

  void _changed() => _changes.add(null);

  Future<void> _serve(Socket socket) async {
    final record = SmtpConnectionRecord()..upgraded = _implicit;
    // A client that resets the connection fails replies written after it;
    // the session ends on its own when the reads end.
    socket.done.ignore();
    connections.add(record);
    _sockets.add(socket);
    open++;
    if (open > mostOpen) mostOpen = open;
    _changed();
    try {
      if (behaviour == SmtpBehaviour.hang && (_tls == null || _implicit)) {
        await socket.drain<void>().catchError((_) {});
        return;
      }
      await _session(socket, record);
    } on Object {
      // A client that goes away ends its session.
    } finally {
      _sockets.remove(socket);
      socket.destroy();
      open--;
      _changed();
    }
  }

  Future<void> _session(Socket plain, SmtpConnectionRecord record) async {
    Socket socket = plain;
    var lines = _Lines(socket, record);
    void reply(String line) => socket.write('$line\r\n');

    reply('220 test.invalid ESMTP');
    String? from;
    final to = <String>[];
    while (true) {
      final line = await lines.next();
      if (line == null) return;
      record.commands.add(line);
      _changed();
      final verb = line.split(' ').first.toUpperCase();
      switch (verb) {
        case 'EHLO':
          reply('250-test.invalid');
          if (_tls != null && !record.upgraded) reply('250-STARTTLS');
          reply('250-AUTH PLAIN LOGIN');
          reply('250 8BITMIME');
        case 'HELO':
          reply('250 test.invalid');
        case 'STARTTLS' when _tls != null && !record.upgraded:
          reply('220 ready');
          await socket.flush();
          lines.detach();
          socket = await SecureSocket.secureServer(plain, _tls);
          socket.done.ignore();
          record.upgraded = true;
          _changed();
          if (behaviour == SmtpBehaviour.hang) {
            await socket.drain<void>().catchError((_) {});
            return;
          }
          lines = _Lines(socket, record);
        case 'MAIL':
          from = line;
          to.clear();
          reply('250 OK');
        case 'RCPT':
          to.add(line);
          reply('250 OK');
        case 'DATA':
          reply('354 go on');
          final data = StringBuffer();
          while (true) {
            final body = await lines.next();
            if (body == null) return;
            if (body == '.') break;
            data.writeln(body.startsWith('..') ? body.substring(1) : body);
          }
          if (behaviour == SmtpBehaviour.refuse) {
            refused.add((from: from ?? '', to: [...to], data: '$data'));
            reply('554 refused by the test server');
          } else {
            mails.add((from: from ?? '', to: [...to], data: '$data'));
            reply('250 taken');
          }
          _changed();
        case 'AUTH':
          // Takes any credential; the tests check none is ever sent.
          if (line.split(' ').length < 3) {
            reply('334 VXNlcm5hbWU6');
            if (await lines.next() == null) return;
            reply('334 UGFzc3dvcmQ6');
            if (await lines.next() == null) return;
          }
          reply('235 accepted');
        case 'RSET' || 'NOOP':
          reply('250 OK');
        case 'QUIT':
          reply('221 bye');
          await socket.flush();
          return;
        default:
          reply('502 not implemented');
      }
    }
  }

  /// Stops listening and closes every connection.
  Future<void> close() async {
    switch (_server) {
      case final ServerSocket server:
        await server.close();
      case final SecureServerSocket server:
        await server.close();
    }
    for (final socket in [..._sockets]) {
      socket.destroy();
    }
    await _changes.close();
  }
}

/// Reads CRLF lines from a socket and records the raw bytes.
final class _Lines {
  _Lines(Stream<List<int>> socket, SmtpConnectionRecord record) {
    _subscription = socket.listen(
      (bytes) {
        record.received.add(bytes);
        _buffer.addAll(bytes);
        _pump();
      },
      onDone: () {
        _done = true;
        _pump();
      },
      onError: (Object _) {
        _done = true;
        _pump();
      },
    );
  }

  late final StreamSubscription<List<int>> _subscription;
  final _buffer = <int>[];
  var _done = false;
  Completer<String?>? _waiting;

  void _pump() {
    final waiting = _waiting;
    if (waiting == null) return;
    final line = _take();
    if (line != null || _done) {
      _waiting = null;
      waiting.complete(line);
    }
  }

  String? _take() {
    for (var i = 0; i + 1 < _buffer.length; i++) {
      if (_buffer[i] == 13 && _buffer[i + 1] == 10) {
        final line = utf8.decode(_buffer.sublist(0, i), allowMalformed: true);
        _buffer.removeRange(0, i + 2);
        return line;
      }
    }
    return null;
  }

  /// The next line, or null when the connection ended.
  Future<String?> next() {
    final line = _take();
    if (line != null || _done) return Future.value(line);
    final waiting = _waiting = Completer<String?>();
    return waiting.future;
  }

  /// Stops reading, for a STARTTLS upgrade.
  void detach() => _subscription.pause();
}

/// The headers and decoded text of a [TestMail].
extension TestMailParts on TestMail {
  /// Header values by lowercase name.
  Map<String, String> get headers {
    final head = data.split('\n\n').first;
    return {
      for (final line in head.split('\n'))
        if (line.contains(':'))
          line.substring(0, line.indexOf(':')).trim().toLowerCase(): line
              .substring(line.indexOf(':') + 1)
              .trim(),
    };
  }

  /// The body, decoded from base64 when the mail says so.
  String get text {
    final body = data.split('\n\n').skip(1).join('\n\n');
    if (headers['content-transfer-encoding'] == 'base64') {
      return utf8.decode(base64.decode(body.replaceAll(RegExp(r'\s'), '')));
    }
    return body;
  }
}
