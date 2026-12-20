import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// What the proxy does with one request it matched.
enum ProxyAction {
  /// Keeps the request until the test releases it; it never reaches the
  /// server before that.
  hold,

  /// Forwards the request, passes the reply's headers to the browser and
  /// then closes the connection, so the body never arrives.
  cutAfterHeaders,

  /// Forwards the request and closes the browser's connection once the
  /// server starts its reply, so not even the headers arrive.
  dropReply,
}

/// One request the proxy saw, in arrival order.
final class ProxiedRequest {
  ProxiedRequest(this.method, this.path, this.headers, this.body, this.at);

  final String method;

  /// The path, such as `/signOut/signOut`.
  final String path;

  /// Header names in lower case; repeated headers joined with `, `.
  final Map<String, String> headers;
  final String body;
  final DateTime at;

  /// The RPC endpoint the path names, such as `signOut`.
  String get endpoint => path.split('/').where((s) => s.isNotEmpty).first;

  /// Whether the request went on to the server.
  bool forwarded = false;

  /// For a held request: forwards it now.
  void Function()? release;

  /// Whether reply bytes reached the browser.
  bool answered = false;

  /// Whether this is a CORS preflight, not a call.
  bool get isPreflight => method == 'OPTIONS';

  /// Whether this request upgrades to a WebSocket stream connection.
  bool get isStream => headers['upgrade']?.toLowerCase() == 'websocket';

  /// Completes when the browser's connection that sent this request
  /// closes.
  final ended = Completer<void>();

  /// The session cookie value the request carried under [name], if any.
  String? cookie(String name) {
    for (final part in (headers['cookie'] ?? '').split(';')) {
      final [key, ...value] = part.trim().split('=');
      if (key == name) return value.join('=');
    }
    return null;
  }

  @override
  String toString() => '$method $path';
}

/// A rule the test arms: the next [count] requests [matches] accepts get
/// [action].
final class ProxyRule {
  ProxyRule(
    this.matches,
    this.action, {
    this.count = 1,
    this.preflights = false,
  });

  final bool Function(ProxiedRequest request) matches;
  final ProxyAction action;
  int count;

  /// Whether this rule also acts on CORS preflights, which otherwise pass.
  final bool preflights;

  /// The requests this rule took.
  final taken = <ProxiedRequest>[];
}

/// A loopback HTTP/1.1 proxy in front of the API, owned by one test.
///
/// It reads each request whole before it decides, logs it, and applies the
/// first armed rule that matches. WebSocket upgrades pass through as raw
/// bytes after their request is logged.
final class ApiProxy {
  ApiProxy._(this._server, this.target);

  static Future<ApiProxy> start(int target) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final proxy = ApiProxy._(server, target);
    server.listen(proxy._accept);
    return proxy;
  }

  final ServerSocket _server;

  /// The API port requests go on to; a test may move it.
  int target;
  final _sockets = <Socket>{};
  final rules = <ProxyRule>[];

  /// Every request seen, in order.
  final requests = <ProxiedRequest>[];

  int get port => _server.port;

  /// Arms [action] for the next [count] requests [matches] accepts.
  ProxyRule arm(
    bool Function(ProxiedRequest request) matches,
    ProxyAction action, {
    int count = 1,
    bool preflights = false,
  }) {
    final rule = ProxyRule(
      matches,
      action,
      count: count,
      preflights: preflights,
    );
    rules.add(rule);
    return rule;
  }

  /// The calls to [endpoint], preflights left out.
  List<ProxiedRequest> to(String endpoint, [String? method]) => [
    for (final request in requests)
      if (!request.isPreflight &&
          request.endpoint == endpoint &&
          (method == null || request.path.endsWith('/$method')))
        request,
  ];

  Future<void> _accept(Socket client) async {
    _sockets.add(client);
    // Either side may close while the other still writes; a broken pipe
    // is part of what the tests do, not a failure.
    unawaited(client.done.then((_) {}, onError: (_) {}));
    Socket? upstream;
    final buffer = BytesBuilder();
    var raw = false;
    var paused = false;
    // How the reply to the request just forwarded is treated.
    ProxyAction? replyAction;
    ProxiedRequest? current;
    // A held request, not yet forwarded.
    ProxiedRequest? waiting;
    final replyBuffer = BytesBuilder();

    void closeBoth() {
      client.destroy();
      upstream?.destroy();
    }

    // The server may close an idle connection while a request is held;
    // the release then opens a new one.
    void upstreamClosed(Socket socket) {
      if (!identical(upstream, socket)) return;
      upstream = null;
      if (waiting != null) return;
      client.destroy();
      _end(current);
    }

    Future<Socket> connect() async {
      if (upstream case final Socket socket) return socket;
      final socket = await Socket.connect(InternetAddress.loopbackIPv4, target);
      _sockets.add(socket);
      unawaited(socket.done.then((_) {}, onError: (_) {}));
      upstream = socket;
      socket.listen(
        (data) {
          if (raw) {
            client.add(data);
            return;
          }
          switch (replyAction) {
            case null:
              client.add(data);
              _noteAnswered(current, data);
            case ProxyAction.dropReply:
              closeBoth();
            case ProxyAction.cutAfterHeaders:
              replyBuffer.add(data);
              final bytes = replyBuffer.toBytes();
              final end = _headEnd(bytes);
              if (end != null) {
                client.add(bytes.sublist(0, end));
                unawaited(client.flush().whenComplete(closeBoth));
              }
            case ProxyAction.hold:
              client.add(data);
          }
        },
        onDone: () => upstreamClosed(socket),
        onError: (_) => upstreamClosed(socket),
      );
      return socket;
    }

    late void Function() drain;

    Future<void> forward(ProxiedRequest request, Uint8List bytes) async {
      final Socket socket;
      try {
        socket = await connect();
      } on SocketException {
        // No server listens: the browser sees its connection close, as it
        // would without the proxy.
        client.destroy();
        _end(request);
        return;
      }
      request.forwarded = true;
      current = request;
      socket.add(bytes);
    }

    drain = () {
      while (!paused && !raw) {
        final bytes = buffer.toBytes();
        final parsed = _parseRequest(bytes);
        if (parsed == null) return;
        final (:request, :length) = parsed;
        buffer.clear();
        buffer.add(bytes.sublist(length));
        final whole = Uint8List.fromList(bytes.sublist(0, length));
        requests.add(request);
        // Rules act on calls; a preflight passes untouched unless a rule
        // asks for preflights.
        final rule = rules.where(
          (r) =>
              r.count > 0 &&
              (!request.isPreflight || r.preflights) &&
              r.matches(request),
        );
        final action = rule.isEmpty ? null : rule.first.action;
        if (rule.isNotEmpty) {
          rule.first
            ..count -= 1
            ..taken.add(request);
        }
        final upgrade =
            request.headers['upgrade']?.toLowerCase() == 'websocket';
        switch (action) {
          case ProxyAction.hold:
            paused = true;
            waiting = request;
            request.release = () {
              request.release = null;
              waiting = null;
              unawaited(
                forward(request, whole).then((_) {
                  paused = false;
                  drain();
                }),
              );
            };
          case _:
            replyAction = action;
            replyBuffer.clear();
            if (upgrade) raw = true;
            unawaited(
              forward(request, whole).then((_) {
                if (raw && buffer.length > 0) {
                  upstream!.add(buffer.takeBytes());
                }
              }),
            );
        }
      }
    };

    client.listen(
      (data) {
        if (raw) {
          if (upstream case final Socket socket) {
            socket.add(data);
          } else {
            buffer.add(data);
          }
          return;
        }
        buffer.add(data);
        drain();
      },
      onDone: () {
        upstream?.destroy();
        _end(current);
        _end(waiting);
      },
      onError: (_) {
        upstream?.destroy();
        _end(current);
        _end(waiting);
      },
    );
  }

  static void _end(ProxiedRequest? request) {
    if (request != null && !request.ended.isCompleted) {
      request.ended.complete();
    }
  }

  static void _noteAnswered(ProxiedRequest? request, List<int> data) {
    if (request != null && data.isNotEmpty) request.answered = true;
  }

  /// The end of the head in [bytes], past its blank line, once known.
  static int? _headEnd(List<int> bytes) {
    for (var i = 0; i + 3 < bytes.length; i++) {
      if (bytes[i] == 13 &&
          bytes[i + 1] == 10 &&
          bytes[i + 2] == 13 &&
          bytes[i + 3] == 10) {
        return i + 4;
      }
    }
    return null;
  }

  static ({ProxiedRequest request, int length})? _parseRequest(
    List<int> bytes,
  ) {
    final end = _headEnd(bytes);
    if (end == null) return null;
    final head = latin1.decode(bytes.sublist(0, end - 4)).split('\r\n');
    final [method, path, ...] = head.first.split(' ');
    final headers = <String, String>{};
    for (final line in head.skip(1)) {
      final colon = line.indexOf(':');
      if (colon < 0) continue;
      final name = line.substring(0, colon).trim().toLowerCase();
      final value = line.substring(colon + 1).trim();
      headers[name] = headers.containsKey(name)
          ? '${headers[name]}, $value'
          : value;
    }
    final length = int.tryParse(headers['content-length'] ?? '') ?? 0;
    if (bytes.length < end + length) return null;
    final body = utf8.decode(
      bytes.sublist(end, end + length),
      allowMalformed: true,
    );
    return (
      request: ProxiedRequest(method, path, headers, body, DateTime.now()),
      length: end + length,
    );
  }

  Future<void> close() async {
    for (final request in requests) {
      request.release = null;
    }
    for (final socket in _sockets) {
      socket.destroy();
    }
    await _server.close();
  }
}
