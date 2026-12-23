import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';

import 'child_server.dart';
import 'incident_operator_process.dart';
import 'smtp_receiver.dart';

/// The one browser origin the test servers accept.
const browserOrigin = 'http://localhost:4173';

/// Status, body and headers of one raw call.
typedef RawReply = ({int status, String body, HttpHeaders headers});

/// Real server processes with a private mailbox and browser cookies turned on.
final class SignInProcess {
  SignInProcess._(this.operator, this.mail);

  /// The database, the machine credentials and the running servers.
  final OperatorProcess operator;

  /// The mailbox every server sends to.
  final SmtpReceiver mail;

  final _clients = <Client>[];

  /// Starts a server.
  Future<ChildServer> start({
    String role = 'all',
    bool wait = true,
    Map<String, String> overrides = const {},
  }) => operator.start(
    role: role,
    wait: wait,
    overrides: {
      'CORRELIA_SMTP_PORT': '${mail.port}',
      'CORRELIA_SMTP_SENDER': 'correlia@example.test',
      'SERVERPOD_AUTH_COOKIE_SECURE': 'false',
      'SERVERPOD_ALLOWED_ORIGINS': browserOrigin,
      ...overrides,
    },
  );

  /// A client of [child], signed in when it has a session [token].
  Client client(ChildServer child, [String? token]) {
    final client = Client('http://127.0.0.1:${child.apiPort}/')
      ..authKeyProvider = token == null ? null : _Bearer(token);
    _clients.add(client);
    return client;
  }

  /// The first-admin token [child] printed at startup.
  static Future<String> installerToken(ChildServer child) async {
    await child.waitForOutput(_installerToken);
    return _installerToken.firstMatch(child.output)![1]!;
  }

  /// Makes [email] the first admin and returns their session token.
  Future<String> claimAdmin(ChildServer child, String email) async {
    final token = await installerToken(child);
    final caller = client(child).firstAdmin;
    await caller.requestCode(token, email);
    return (await caller.claim(token, email, mail.codesFor(email).last)).token;
  }

  /// Signs the invited [email] in and returns the session token.
  Future<String> signIn(ChildServer child, String email) async {
    final caller = client(child).codeSignIn;
    await caller.requestCode(email);
    return (await caller.signIn(email, mail.codesFor(email).last)).token;
  }

  void _close() {
    for (final client in _clients) {
      client.close();
    }
  }
}

/// Finds [code] in a log, but not as part of a time, a longer number or an ID.
RegExp wholeCode(String code) => RegExp('(?<![\\w.])$code(?!\\w)');

final _installerToken = RegExp(r'First admin setup token: ([\w-]{43})');

final class _Bearer implements ClientAuthKeyProvider {
  const _Bearer(this._token);

  final String _token;

  @override
  Future<String?> get authHeaderValue async => 'Bearer $_token';
}

/// Posts [body] to [path] on [child] exactly as given.
Future<RawReply> rawCall(
  ChildServer child,
  String path,
  Map<String, Object?> body, {
  Map<String, String> headers = const {},
}) async {
  final http = HttpClient();
  try {
    final request = await http.postUrl(
      Uri.parse('http://127.0.0.1:${child.apiPort}/$path'),
    );
    request.headers.contentType = ContentType.json;
    headers.forEach(request.headers.set);
    request.write(jsonEncode(body));
    final response = await request.close();
    return (
      status: response.statusCode,
      body: await response.transform(utf8.decoder).join(),
      headers: response.headers,
    );
  } finally {
    http.close(force: true);
  }
}

/// Runs [action] with its own database, mailbox and servers.
Future<void> withSignInProcess(
  Future<void> Function(SignInProcess) action,
) => withOperatorProcess((operator) async {
  operator.receiver.listen((request) async {
    await request.drain<void>();
    request.response.statusCode = HttpStatus.noContent;
    await request.response.close();
  });
  final process = SignInProcess._(operator, await SmtpReceiver.start());
  try {
    await action(process);
  } finally {
    process._close();
    await process.mail.close();
  }
});
