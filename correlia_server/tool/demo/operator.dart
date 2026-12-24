import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';

import 'private_server.dart';

const _admin = 'demo-admin@example.test';
const _operator = 'demo-operator@example.test';
final _setupToken = RegExp(r'First admin setup token: ([\w-]{43})$');

/// The run's one signed-in operator. The session stays in memory.
final class DemoOperator implements ClientAuthKeyProvider {
  DemoOperator._(this._token, this.actor);

  final String _token;

  /// How records name this person.
  final String actor;

  @override
  Future<String?> get authHeaderValue async => 'Bearer $_token';

  /// Claims the first admin on [session], invites an operator and signs them in.
  ///
  /// [client] ends without a session. A failure carries no detail, because the
  /// setup token and the codes pass through here.
  static Future<DemoOperator> signIn(
    DemoServerSession session,
    Client client,
    DemoMailbox mail, {
    required Duration limit,
    String Function(String mailed)? typedCodeForTest,
  }) async {
    Future<DemoOperator> enter() async {
      final line = await session.child.waitForLine(
        _setupToken,
        diagnostic: true,
        timeout: limit,
      );
      final setup = _setupToken.firstMatch(line)![1]!;
      await client.firstAdmin.requestCode(setup, _admin);
      final admin = await client.firstAdmin.claim(
        setup,
        _admin,
        await mail.codeFor(_admin),
      );
      client.authKeyProvider = DemoOperator._(admin.token, '');
      await client.people.invite(_operator, PersonRole.incidentOperator);
      await client.modules.serverpod_auth_core.status.signOutDevice();
      client.authKeyProvider = null;

      await client.codeSignIn.requestCode(_operator);
      final code = await mail.codeFor(_operator);
      final token = (await client.codeSignIn.signIn(
        _operator,
        typedCodeForTest?.call(code) ?? code,
      )).token;
      client.authKeyProvider = DemoOperator._(token, '');
      final person = await client.me.get();
      client.authKeyProvider = null;
      return DemoOperator._(token, 'person:${person.id}');
    }

    try {
      return await enter().timeout(limit);
    } on Object {
      client.authKeyProvider = null;
      throw StateError('Could not sign in the demo operator');
    }
  }
}

/// A loopback mail server that keeps the newest code for each address.
final class DemoMailbox {
  DemoMailbox._(this._server) {
    _server.listen(_serve);
  }

  /// Listens on a free loopback port.
  static Future<DemoMailbox> start() async =>
      DemoMailbox._(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));

  final ServerSocket _server;
  final _open = <Socket>{};
  final _codes = <String, Completer<String>>{};

  /// The port the server sends its mail to.
  int get port => _server.port;

  Completer<String> _slot(String address) =>
      _codes.putIfAbsent(address, Completer.new);

  /// The one code mailed to [address].
  Future<String> codeFor(String address) => _slot(address).future;

  Future<void> _serve(Socket socket) async {
    _open.add(socket);
    socket.done.ignore();
    void reply(String line) => socket.write('$line\r\n');
    final lines = StreamIterator(
      socket
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter()),
    );
    var recipient = '';
    try {
      reply('220 demo.invalid');
      while (await lines.moveNext()) {
        final line = lines.current;
        if (line.startsWith('RCPT TO:')) {
          recipient = RegExp('<(.*)>').firstMatch(line)![1]!;
          reply('250 ok');
        } else if (line == 'DATA') {
          reply('354 go on');
          final message = <String>[];
          while (await lines.moveNext() && lines.current != '.') {
            message.add(lines.current);
          }
          if (_code(message) case final code?
              when !_slot(recipient).isCompleted) {
            _slot(recipient).complete(code);
          }
          reply('250 kept');
        } else if (line == 'QUIT') {
          reply('221 bye');
          return;
        } else {
          reply('250 ok');
        }
      }
    } on IOException {
      // The sender gave up.
    } finally {
      _open.remove(socket);
      await lines.cancel();
      socket.destroy();
    }
  }

  static String? _code(List<String> message) {
    final split = message.indexOf('');
    final head = message.take(split).join('\n').toLowerCase();
    final body = message.skip(split + 1);
    final text = head.contains('content-transfer-encoding: base64')
        ? utf8.decode(base64Decode(body.join()))
        : body.join('\n');
    return RegExp(r'code is ([0-9]{6})').firstMatch(text)?[1];
  }

  /// Stops listening and drops open connections.
  Future<void> close() async {
    await _server.close();
    for (final socket in [..._open]) {
      socket.destroy();
    }
  }
}
