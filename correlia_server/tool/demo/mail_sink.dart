import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One mail the sink took: its recipients and decoded text.
typedef DemoMail = ({List<String> to, String text});

/// The run-owned mail sink of one demo run (D26).
///
/// It takes mail over plain SMTP on `127.0.0.1` and shows it on one page
/// port bound on both `127.0.0.1` and `[::1]`. It trusts every local
/// caller, as the single-user host does: it has no password. Nothing it
/// takes is written to a terminal or a log.
final class DemoMailSink {
  DemoMailSink._(this._smtp, this._pages);

  /// Binds the SMTP listener and the page port on both loopback addresses.
  static Future<DemoMailSink> start() async {
    final smtp = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    try {
      final pages = await _bindPages();
      final sink = DemoMailSink._(smtp, pages);
      smtp.listen(sink._serveSmtp);
      for (final page in pages) {
        page.listen(sink._servePage);
      }
      return sink;
    } on Object {
      await smtp.close();
      rethrow;
    }
  }

  /// One port free on both loopback addresses; a few tries cover a port
  /// that another process holds on `[::1]` only.
  static Future<List<HttpServer>> _bindPages() async {
    Object? last;
    for (var attempt = 0; attempt < 8; attempt++) {
      final v4 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      try {
        final v6 = await HttpServer.bind(
          InternetAddress.loopbackIPv6,
          v4.port,
          v6Only: true,
        );
        return [v4, v6];
      } on SocketException catch (error) {
        last = error;
        await v4.close(force: true);
      }
    }
    throw StateError('No page port free on 127.0.0.1 and [::1]: $last');
  }

  final ServerSocket _smtp;
  final List<HttpServer> _pages;
  final _sockets = <Socket>{};
  final _changes = StreamController<void>.broadcast();

  /// Mails taken, in order.
  final mails = <DemoMail>[];

  /// SMTP connections accepted, in order.
  var smtpConnections = 0;

  /// Page requests served, as `METHOD path` in order.
  final pageRequests = <String>[];

  /// The SMTP port the server's `signInMail` block names.
  int get smtpPort => _smtp.port;

  /// The page port, the same on both addresses.
  int get pagePort => _pages.first.port;

  /// The page on `127.0.0.1`.
  Uri get pageV4 => Uri.parse('http://127.0.0.1:$pagePort/');

  /// The page on `[::1]`.
  Uri get pageV6 => Uri.parse('http://[::1]:$pagePort/');

  /// The sign-in code of the latest mail to [address] after [after] mails,
  /// waiting up to [within] for it.
  Future<String> codeFor(
    String address, {
    int after = 0,
    Duration within = const Duration(seconds: 30),
  }) async {
    final deadline = DateTime.now().add(within);
    while (true) {
      for (final mail in mails.skip(after).toList().reversed) {
        if (!mail.to.contains(address)) continue;
        final code = RegExp(r'sign-in code is (\d{6})').firstMatch(mail.text);
        if (code != null) return code.group(1)!;
      }
      final left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) {
        throw StateError('No sign-in mail reached the demo sink in time');
      }
      await _changes.stream.first.timeout(left, onTimeout: () {});
    }
  }

  Future<void> _serveSmtp(Socket socket) async {
    smtpConnections++;
    _sockets.add(socket);
    socket.done.ignore();
    final lines = socket
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter());
    void reply(String line) => socket.write('$line\r\n');
    final to = <String>[];
    StringBuffer? data;
    try {
      reply('220 demo.invalid ESMTP');
      await for (final line in lines) {
        if (data != null) {
          if (line == '.') {
            mails.add((to: [...to], text: _decode('$data')));
            data = null;
            to.clear();
            reply('250 taken');
            _changes.add(null);
          } else {
            data.writeln(line.startsWith('..') ? line.substring(1) : line);
          }
          continue;
        }
        switch (line.split(' ').first.toUpperCase()) {
          case 'EHLO':
            reply('250-demo.invalid');
            reply('250 8BITMIME');
          case 'HELO':
            reply('250 demo.invalid');
          case 'MAIL':
            to.clear();
            reply('250 OK');
          case 'RCPT':
            final address = RegExp(r'<([^>]*)>').firstMatch(line)?.group(1);
            if (address != null) to.add(address);
            reply('250 OK');
          case 'DATA':
            data = StringBuffer();
            reply('354 go on');
          case 'RSET' || 'NOOP':
            to.clear();
            reply('250 OK');
          case 'QUIT':
            reply('221 bye');
            await socket.flush();
            return;
          default:
            reply('502 not implemented');
        }
      }
    } on Object {
      // A client that goes away ends its session.
    } finally {
      _sockets.remove(socket);
      socket.destroy();
    }
  }

  /// The text of a raw mail, decoded from base64 when its header says so.
  static String _decode(String raw) {
    final parts = raw.split('\n\n');
    final head = parts.first.toLowerCase();
    final body = parts.skip(1).join('\n\n');
    if (head.contains('content-transfer-encoding: base64')) {
      return utf8.decode(
        base64.decode(body.replaceAll(RegExp(r'\s'), '')),
        allowMalformed: true,
      );
    }
    return body;
  }

  Future<void> _servePage(HttpRequest request) async {
    pageRequests.add('${request.method} ${request.uri.path}');
    final response = request.response
      ..headers.set('cache-control', 'no-store')
      ..headers.set('x-content-type-options', 'nosniff');
    try {
      await request.drain<void>();
      switch ((request.method, request.uri.path)) {
        case ('GET', '/'):
          response
            ..headers.contentType = ContentType.html
            ..write(_page);
        case ('GET', '/messages'):
          response
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode([
                for (final mail in mails.reversed)
                  {'to': mail.to, 'text': mail.text},
              ]),
            );
        default:
          response.statusCode = HttpStatus.notFound;
      }
    } on Object {
      response.statusCode = HttpStatus.badRequest;
    } finally {
      await response.close().catchError((_) {});
    }
  }

  /// Stops listening and closes every connection.
  Future<void> close() async {
    await _smtp.close();
    for (final page in _pages) {
      await page.close(force: true);
    }
    for (final socket in [..._sockets]) {
      socket.destroy();
    }
    await _changes.close();
  }
}

/// The sink's page: it lists the mail it took, newest first, from its own
/// `/messages` request.
const _page = '''
<!DOCTYPE html>
<html lang="en">
<meta charset="utf-8">
<title>Demo mail</title>
<h1>Demo mail</h1>
<p>Every local program can read this page; it has no password.</p>
<ul id="mail"></ul>
<script>
fetch("/messages").then((r) => r.json()).then((all) => {
  const list = document.getElementById("mail");
  for (const mail of all) {
    const item = document.createElement("li");
    const to = document.createElement("strong");
    to.textContent = mail.to.join(", ");
    const text = document.createElement("pre");
    text.textContent = mail.text;
    item.append(to, text);
    list.append(item);
  }
  if (all.length === 0) list.textContent = "No mail yet.";
});
</script>
''';
