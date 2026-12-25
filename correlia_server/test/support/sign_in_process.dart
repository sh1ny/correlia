import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'child_server.dart';
import 'incident_operator_process.dart';
import 'test_people.dart';

/// The one browser origin the test servers accept.
const browserOrigin = 'http://localhost:4173';

/// Status, body and headers of one raw call.
typedef RawReply = ({int status, String body, HttpHeaders headers});

/// Real server processes with a private mailbox and browser cookies turned on.
final class SignInProcess extends TestPeople {
  SignInProcess._(this.operator) : super(operator.mail);

  /// The database and the running servers.
  final OperatorProcess operator;

  /// Starts a server.
  Future<ChildServer> start({
    String role = 'all',
    String mode = 'test',
    bool wait = true,
    Map<String, String> overrides = const {},
  }) => operator.start(
    role: role,
    mode: mode,
    wait: wait,
    overrides: {
      'SERVERPOD_AUTH_COOKIE_SECURE': 'false',
      'SERVERPOD_ALLOWED_ORIGINS': browserOrigin,
      ...overrides,
    },
  );
}

/// Finds [code] in a log, but not as part of a time, a longer number or an ID.
RegExp wholeCode(String code) => RegExp('(?<![\\w.])$code(?!\\w)');

/// Posts [body] to [path] on [child] exactly as given.
Future<RawReply> rawCall(
  ChildServer child,
  String path,
  Map<String, Object?> body, {
  Map<String, String> headers = const {},
}) => postRaw(child.apiPort, path, body, headers: headers);

/// Posts [body] to [path] on the local [port] exactly as given.
Future<RawReply> postRaw(
  int port,
  String path,
  Map<String, Object?> body, {
  Map<String, String> headers = const {},
}) async {
  final http = HttpClient();
  try {
    final request = await http.postUrl(
      Uri.parse('http://127.0.0.1:$port/$path'),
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
  final process = SignInProcess._(operator);
  try {
    await action(process);
  } finally {
    await process.close();
  }
});
