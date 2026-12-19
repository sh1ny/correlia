import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart' show Protocol;
import 'package:serverpod/serverpod.dart'
    show
        CloseMethodStreamCommand,
        MethodStreamMessage,
        MethodStreamSerializableException,
        OpenMethodStreamCommand,
        OpenMethodStreamResponse,
        OpenMethodStreamResponseType,
        PingCommand,
        PongCommand,
        SerializableException,
        WebSocketMessage;
import 'package:uuid/uuid.dart';

import 'child_server.dart';

/// The header a test-mode server with test hooks sets on every RPC answer,
/// naming the last access stage the call reached.
const accessStageHeader = 'correlia-test-access-stage';

/// The header a test-mode server with test hooks sets on every RPC answer,
/// naming what the access step read: `none`, `session` or `session+person`.
const accessLookupHeader = 'correlia-test-access-lookup';

/// One RPC's answer as the wire carried it, with the test hooks' headers.
typedef AccessReply = ({
  int status,
  String body,
  String? stage,
  String? lookup,
  String? setCookie,
});

/// The console origin a child server lists, the same form a browser sends.
String consoleOrigin(ChildServer child) => 'http://localhost:${child.webPort}';

/// Calls `/<endpoint>/<method>` over HTTP the way a browser or tool would;
/// an empty [method] posts to `/<endpoint>`, so the body must name it.
///
/// [cookie] is a full `name=value` pair; [origin] null sends no `Origin`;
/// [origins] sends several. [bearer] sends an `Authorization` header and
/// [handle] a `Correlia-Session` header. [authorization] sends each raw
/// `Authorization` value as given, for malformed and repeated headers.
Future<AccessReply> accessRpc(
  ChildServer child,
  String endpoint,
  String method,
  Map<String, Object?> arguments, {
  String? cookie,
  String? origin,
  List<String>? origins,
  String? bearer,
  List<String>? authorization,
  String? handle,
  String host = '127.0.0.1',
  String? hostHeader,
  String httpMethod = 'POST',
  Map<String, String>? query,
  String? rawBody,
  bool web = false,
}) async {
  final http = HttpClient();
  try {
    final request = await http.openUrl(
      httpMethod,
      Uri(
        scheme: 'http',
        host: host,
        port: web ? child.webPort : child.apiPort,
        path: method.isEmpty ? '/$endpoint' : '/$endpoint/$method',
        queryParameters: query,
      ),
    );
    request.headers.contentType = ContentType.json;
    if (hostHeader != null) request.headers.set('host', hostHeader);
    if (cookie != null) {
      request.headers.set('cookie', cookie);
      request.headers.set('x-serverpod-auth-mode', 'cookie');
    }
    for (final value in [?origin, ...?origins]) {
      request.headers.add('origin', value);
    }
    if (bearer != null) request.headers.add('authorization', 'Bearer $bearer');
    for (final value in [...?authorization]) {
      request.headers.add('authorization', value);
    }
    if (handle != null) request.headers.set('correlia-session', handle);
    if (rawBody != null || httpMethod != 'GET') {
      request.write(rawBody ?? jsonEncode(arguments));
    }
    final response = await request.close();
    return (
      status: response.statusCode,
      body: await response.transform(utf8.decoder).join(),
      stage: response.headers.value(accessStageHeader),
      lookup: response.headers.value(accessLookupHeader),
      setCookie: response.headers[HttpHeaders.setCookieHeader]?.join('\n'),
    );
  } finally {
    http.close(force: true);
  }
}

/// The Serverpod error code in an RPC answer's body, if it carries one.
String? accessErrorCode(AccessReply reply) {
  try {
    return switch (jsonDecode(reply.body)) {
      {'data': {'code': final String code}} => code,
      {'className': final String name} => name,
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

/// What a stream open came to.
///
/// [response] is the open's [OpenMethodStreamResponseType], or null when the
/// upgrade was refused with [upgradeStatus]. [messages] carries every later
/// message of this stream, decoded with the client protocol.
typedef StreamOpen = ({
  int upgradeStatus,
  OpenMethodStreamResponseType? response,
  Stream<WebSocketMessage> messages,
  Future<void> Function() close,
});

final _protocol = Protocol();

/// Opens one stream method on its own WebSocket connection.
///
/// [cookie] travels on the upgrade, with the cookie-mode marker in the open
/// command; [bearer] travels in-band as the generated client sends it.
Future<StreamOpen> openAccessStream(
  ChildServer child,
  String endpoint,
  String method,
  Map<String, Object?> arguments, {
  String? cookie,
  String? origin,
  List<String>? origins,
  String? bearer,
}) async {
  final http = HttpClient();
  final WebSocket socket;
  try {
    final key = base64.encode(List<int>.generate(16, (i) => i * 7 + 1));
    final request = await http.getUrl(
      Uri.parse('http://127.0.0.1:${child.apiPort}/v1/websocket'),
    );
    request.headers
      ..set('connection', 'Upgrade')
      ..set('upgrade', 'websocket')
      ..set('sec-websocket-version', '13')
      ..set('sec-websocket-key', key);
    if (cookie != null) request.headers.set('cookie', cookie);
    for (final value in [?origin, ...?origins]) {
      request.headers.add('origin', value);
    }
    final response = await request.close();
    if (response.statusCode != HttpStatus.switchingProtocols) {
      await response.drain<void>();
      http.close(force: true);
      return (
        upgradeStatus: response.statusCode,
        response: null,
        messages: const Stream<WebSocketMessage>.empty(),
        close: () async {},
      );
    }
    socket = WebSocket.fromUpgradedSocket(
      await response.detachSocket(),
      serverSide: false,
    );
  } on Object {
    http.close(force: true);
    rethrow;
  }
  final incoming = StreamController<WebSocketMessage>.broadcast();
  final opened = Completer<OpenMethodStreamResponseType?>();
  socket.listen(
    (raw) {
      if (raw is! String) return;
      final message = WebSocketMessage.fromJsonString(raw, _protocol);
      switch (message) {
        case OpenMethodStreamResponse(:final responseType)
            when !opened.isCompleted:
          opened.complete(responseType);
        case PingCommand():
          socket.add(PongCommand.buildMessage());
        default:
          incoming.add(message);
      }
    },
    onDone: () {
      if (!opened.isCompleted) opened.complete(null);
      unawaited(incoming.close());
    },
  );
  socket.add(
    OpenMethodStreamCommand.buildMessage(
      endpoint: endpoint,
      method: method,
      args: arguments,
      connectionId: const Uuid().v4obj(),
      inputStreams: const [],
      authentication: bearer == null ? null : 'Bearer $bearer',
      authMode: cookie == null ? null : 'cookie',
    ),
  );
  final response = await opened.future.timeout(const Duration(seconds: 30));
  return (
    upgradeStatus: HttpStatus.switchingProtocols,
    response: response,
    messages: incoming.stream,
    close: () async {
      await socket.close();
      http.close(force: true);
    },
  );
}

/// The next message an open stream sends that is not a ping: a stream
/// message, a serializable exception or a close, or null when the socket
/// closes first.
Future<WebSocketMessage?> nextStreamMessage(
  StreamOpen open, {
  Duration timeout = const Duration(seconds: 30),
}) => open.messages
    .cast<WebSocketMessage?>()
    .firstWhere(
      (m) =>
          m is MethodStreamMessage ||
          m is MethodStreamSerializableException ||
          m is CloseMethodStreamCommand,
      orElse: () => null,
    )
    .timeout(timeout);

/// The exception an open stream ends with, or null if it ends without one.
///
/// Wake-ups before the end are skipped.
Future<SerializableException?> streamEnd(
  StreamOpen open, {
  Duration timeout = const Duration(seconds: 60),
}) => open.messages
    .cast<WebSocketMessage?>()
    .firstWhere(
      (m) =>
          m is MethodStreamSerializableException ||
          m is CloseMethodStreamCommand,
      orElse: () => null,
    )
    .then(
      (m) => m is MethodStreamSerializableException ? m.exception : null,
    )
    .timeout(timeout);
