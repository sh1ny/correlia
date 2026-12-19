import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:postgres/postgres.dart' as pg;

/// What a [PgWireProxy] does with a simple query whose text contains
/// [marker].
sealed class ProxyRule {
  const ProxyRule(this.marker);

  /// Text the query must contain.
  final String marker;
}

/// Never forwards the query; later messages of the connection wait behind
/// it, so nothing more reaches the server.
final class DropQuery extends ProxyRule {
  /// Drops the first query containing [marker].
  DropQuery(super.marker);

  /// Completes when the query was dropped.
  final dropped = Completer<Duration>();
}

/// Holds the query, and every later message of its connection, until
/// [release] completes; records when it came and when it went on.
final class HoldQuery extends ProxyRule {
  /// Holds the first query containing [marker] until [release].
  HoldQuery(super.marker, this.release);

  /// Lets the query go on to the server.
  final Future<void> release;

  /// When the proxy received the query from the process.
  final received = Completer<Duration>();

  /// When the proxy forwarded it to the server.
  final released = Completer<Duration>();
}

/// Forwards the query at once but withholds every server reply that
/// follows it until [release] completes.
final class WithholdReply extends ProxyRule {
  /// Withholds the replies after the first query containing [marker].
  WithholdReply(super.marker, this.release);

  /// Lets the withheld replies go on to the process.
  final Future<void> release;

  /// When the query was forwarded to the server.
  final forwarded = Completer<Duration>();
}

/// A PostgreSQL wire proxy on a Unix socket for fault tests: it reads the
/// client's messages and applies [rules] to simple queries, each rule once.
///
/// Closing either side closes the other, so a connection the process
/// discards ends its backend as a direct connection would; a held message
/// is then never sent.
final class PgWireProxy {
  PgWireProxy._(this._server, this._dir, this._upstream);

  /// Starts a proxy in front of the Unix socket [upstream].
  static Future<PgWireProxy> start(pg.Endpoint upstream) async {
    if (!upstream.isUnixSocket) {
      throw ArgumentError.value(upstream, 'upstream', 'not a Unix socket');
    }
    final dir = await Directory.systemTemp.createTemp('correlia-pg-proxy-');
    final path = '${dir.path}/.s.PGSQL.${upstream.port}';
    final server = await ServerSocket.bind(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
    );
    final proxy = PgWireProxy._(server, dir, upstream);
    server.listen(proxy._accept);
    return proxy;
  }

  final ServerSocket _server;
  final Directory _dir;
  final pg.Endpoint _upstream;
  final _clock = Stopwatch()..start();
  final _sockets = <Socket>[];

  /// Rules not yet applied, first match wins.
  final rules = <ProxyRule>[];

  /// The endpoint to connect to instead of the upstream.
  pg.Endpoint get endpoint => pg.Endpoint(
    host: '${_dir.path}/.s.PGSQL.${_upstream.port}',
    port: _upstream.port,
    database: _upstream.database,
    username: _upstream.username,
    password: _upstream.password,
    isUnixSocket: true,
  );

  /// Time on the proxy's clock, which starts with the proxy.
  Duration get now => _clock.elapsed;

  Future<void> _accept(Socket client) async {
    final Socket server;
    try {
      server = await Socket.connect(
        InternetAddress(_upstream.host, type: InternetAddressType.unix),
        0,
      );
    } on Object {
      client.destroy();
      return;
    }
    _sockets.addAll([client, server]);
    var closed = false;
    void closeBoth() {
      if (closed) return;
      closed = true;
      client.destroy();
      server.destroy();
    }

    // A write to a side that already went away ends both, never the test.
    for (final socket in [client, server]) {
      unawaited(
        socket.done.then((_) => closeBoth(), onError: (_) => closeBoth()),
      );
    }

    // Messages go on in order: a held one holds back the rest.
    var toServer = Future<void>.value();
    var toClient = Future<void>.value();
    Future<void>? replyGate;
    final reader = _MessageReader();

    client.listen(
      (data) {
        for (final message in reader.add(data)) {
          final rule = message.query == null ? null : _match(message.query!);
          toServer = toServer.then((_) async {
            if (closed) return;
            switch (rule) {
              case DropQuery(:final dropped):
                dropped.complete(now);
                // Nothing after it reaches the server.
                await Completer<void>().future;
              case HoldQuery(:final received, :final released, :final release):
                received.complete(now);
                await release;
                if (closed) return;
                released.complete(now);
                server.add(message.bytes);
              case WithholdReply(:final forwarded, :final release):
                replyGate = release;
                server.add(message.bytes);
                forwarded.complete(now);
              case null:
                server.add(message.bytes);
            }
          });
        }
      },
      onDone: closeBoth,
      onError: (Object _) => closeBoth(),
    );
    server.listen(
      (data) {
        toClient = toClient.then((_) async {
          if (replyGate case final gate?) await gate;
          if (!closed) client.add(data);
        });
      },
      onDone: closeBoth,
      onError: (Object _) => closeBoth(),
    );
  }

  ProxyRule? _match(String query) {
    for (final rule in rules) {
      if (query.contains(rule.marker)) {
        rules.remove(rule);
        return rule;
      }
    }
    return null;
  }

  /// Stops listening, ends every proxied connection and removes the socket.
  Future<void> close() async {
    await _server.close();
    for (final socket in _sockets) {
      socket.destroy();
    }
    await _dir.delete(recursive: true);
  }
}

/// One client message: its bytes, and the text of a simple query.
typedef _Message = ({Uint8List bytes, String? query});

/// Splits the client's byte stream into protocol messages. The first
/// message, the startup packet, has no type byte.
final class _MessageReader {
  final _buffer = BytesBuilder(copy: false);
  var _pending = Uint8List(0);
  var _started = false;

  List<_Message> add(List<int> data) {
    _buffer
      ..add(_pending)
      ..add(data);
    var bytes = _buffer.takeBytes();
    final out = <_Message>[];
    while (true) {
      final head = _started ? 5 : 4;
      if (bytes.length < head) break;
      final view = ByteData.sublistView(bytes);
      final length = view.getInt32(_started ? 1 : 0);
      final total = _started ? length + 1 : length;
      if (bytes.length < total) break;
      final message = Uint8List.sublistView(bytes, 0, total);
      String? query;
      if (!_started) {
        // An SSL or GSS request is answered before the real startup.
        final code = view.getInt32(4);
        if (code != 80877103 && code != 80877104) _started = true;
      } else if (message[0] == 0x51) {
        query = utf8.decode(message.sublist(5, total - 1));
      }
      out.add((bytes: Uint8List.fromList(message), query: query));
      bytes = Uint8List.sublistView(bytes, total);
    }
    _pending = Uint8List.fromList(bytes);
    return out;
  }
}
