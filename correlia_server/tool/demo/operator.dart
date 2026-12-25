import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';

import 'private_database.dart';
import 'private_server.dart';

const _admin = 'demo-admin@example.test';
const _operator = 'demo-operator@example.test';

/// The address a person signs in to the demo console with.
const demoViewer = 'demo-viewer@example.test';
final _setupToken = RegExp(r'First admin setup token: ([\w-]{43})$');

/// The run's one signed-in operator. The session stays in memory.
final class DemoOperator implements ClientAuthKeyProvider {
  DemoOperator._(this._token, this.actor);

  final String _token;

  /// How records name this person.
  final String actor;

  @override
  Future<String?> get authHeaderValue async => 'Bearer $_token';

  /// Claims the first admin on [session], invites an operator and signs the
  /// session's own client in as that operator. A [mail] that keeps codes for
  /// [demoViewer] gets that person invited too.
  ///
  /// A failure leaves the client signed out and carries no detail, because the
  /// setup token and the codes pass through here.
  static Future<DemoOperator> signIn(
    DemoServerSession session,
    DemoMailbox mail, {
    required Duration limit,
    String Function(String mailed)? typedCodeForTest,
  }) async {
    mail.server = session;
    final client = session.rpc;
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
      if (mail._viewerCode != null) {
        await client.people.invite(demoViewer, PersonRole.viewer);
      }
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
      final operator = DemoOperator._(token, 'person:${person.id}');
      client.authKeyProvider = operator;
      return operator;
    }

    try {
      return await enter().timeout(limit);
    } on Object {
      client.authKeyProvider = null;
      throw StateError('Could not sign in the demo operator');
    }
  }
}

/// A loopback mail server that keeps the first code for each address.
///
/// The server saves a code only after this one took the mail, so a code counts
/// once [server] has it.
final class DemoMailbox {
  DemoMailbox._(this._server, this._viewerCode) {
    _server.listen(_serve);
  }

  /// Listens on a free loopback port. [viewerCode] always holds the newest code
  /// mailed to [demoViewer], for the person at this computer.
  static Future<DemoMailbox> start({File? viewerCode}) async => DemoMailbox._(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    viewerCode,
  );

  /// The running server that sends the mail.
  DemoServerSession? server;

  final ServerSocket _server;
  final File? _viewerCode;
  final _newest = <String, Object>{};
  var _closed = false;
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
          final kept = switch (_code(message)) {
            final code? => await _whenSaved(recipient, code),
            null => null,
          };
          reply('250 kept');
          kept?.call();
        } else if (line == 'QUIT') {
          reply('221 bye');
          return;
        } else {
          reply('250 ok');
        }
      }
    } on Object {
      // The sender gave up or the server stopped. No code is kept then.
    } finally {
      _open.remove(socket);
      await lines.cancel();
      socket.destroy();
    }
  }

  /// Notes the request saved before this [code] and returns what keeps the code
  /// once the server has replaced that request.
  Future<void Function()> _whenSaved(String recipient, String code) async {
    final session = server!;
    final message = _newest[recipient] = Object();
    final earlier = await codeRequest(session, recipient);
    Future<void> keep() async {
      // A newer code, a stopped server or the end of the run makes this one
      // useless.
      while (!_closed &&
          session.owner.isCurrent &&
          identical(_newest[recipient], message)) {
        try {
          final saved = await codeRequest(session, recipient);
          if (saved != null && saved != earlier) {
            await _keep(recipient, code);
            return;
          }
        } on TimeoutException {
          // The database was slow to answer. Look again.
        }
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }

    return () => keep().ignore();
  }

  Future<void> _keep(String recipient, String code) async {
    if (_viewerCode case final file? when recipient == demoViewer) {
      final next = File('${file.path}.new')..writeAsStringSync('');
      final private = await Process.run('/usr/bin/chmod', ['600', next.path]);
      if (private.exitCode != 0) {
        throw FileSystemException('Could not protect the code', next.path);
      }
      next
        ..writeAsStringSync('$code\n')
        ..renameSync(file.path);
    } else if (!_slot(recipient).isCompleted) {
      _slot(recipient).complete(code);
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

  /// Stops listening, drops open connections and removes the viewer's code.
  Future<void> close() async {
    _closed = true;
    await _server.close();
    for (final socket in [..._open]) {
      socket.destroy();
    }
    if (_viewerCode case final file? when file.existsSync()) file.deleteSync();
  }
}
