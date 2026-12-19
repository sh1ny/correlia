import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'launch_gate.dart';
import 'plugin_fixture_suite.dart';

/// A failure to start the test-owned NATS server.
final class NatsStartupException implements Exception {
  /// Creates a startup failure with bounded diagnostics.
  NatsStartupException(this.message);

  /// The startup diagnostic.
  final String message;

  @override
  String toString() => 'NATS startup: $message';
}

typedef NatsDeadline = Future<void> Function(String stage, Duration limit);
String _flag(Duration limit) => '${limit.inMicroseconds}us';

/// A test-owned embedded NATS server. Pass the broker token to both children
/// through their environments, never argv: other local users can read argv.
final class NatsTestServer {
  NatsTestServer._(this._server, this.scratch, this.url);
  final _Managed _server;
  final Directory scratch;
  final Uri url;
  bool _closed = false;
  int get pid => _server.gate.child.pid;
  File get rootCertificate => File('${scratch.path}/root.pem');
  static Future<NatsTestServer> start({
    String? storePath,
    String? token,
    int? maxPayload,
    int port = 0,
    bool tls = false,
    String? advertiseAlternate,
    Duration? readyLimit,
    Duration? stopLimit,
    LaunchGate? gate,
    NatsDeadline? deadline,
    void Function()? afterReady,
  }) async {
    final scratch = Directory.systemTemp.createTempSync('correlia-nats-');
    final diagnostics = BoundedDiagnostics(pluginDiagnosticTailBytes);
    final managed = _Managed(
      gate ?? LaunchGate(),
      stopLimit ?? const Duration(seconds: 5),
      deadline,
    );
    try {
      final checkout = Directory.current.parent.path;
      final clustered = advertiseAlternate != null;
      final binary = clustered
          ? '${scratch.path}/natsdev-fixture'
          : '$checkout/build/plugins/natsdev';
      if (clustered) {
        final compiled = await Process.run('mise', [
          'exec',
          '--',
          'go',
          '-C',
          '$checkout/tool/natsdev',
          'test',
          '-mod=readonly',
          '-c',
          '-o',
          binary,
        ]);
        if (compiled.exitCode != 0) {
          throw NatsStartupException(
            'cannot compile topology fixture: ${compiled.stderr}',
          );
        }
      }
      await managed.start(
        binary,
        clustered
            ? [r'-test.run=^TestNatsDevTopologyFixture$']
            : [
                'serve',
                '--port',
                '$port',
                '--store',
                storePath ?? '${scratch.path}/store',
                if (readyLimit != null) ...['--ready-limit', _flag(readyLimit)],
                if (stopLimit != null) ...['--stop-limit', _flag(stopLimit)],
                if (maxPayload != null) ...['--max-payload', '$maxPayload'],
                if (tls) ...['--demo-tls-ca', '${scratch.path}/root.pem'],
              ],
        {
          'CORRELIA_NATSDEV_TOKEN': ?token,
          if (advertiseAlternate case final alternate?) ...{
            'CORRELIA_NATSDEV_TEST_ALTERNATE': alternate,
            'CORRELIA_NATSDEV_TEST_PORT': '$port',
            'CORRELIA_NATSDEV_TEST_ROOT': scratch.path,
          },
        },
        diagnostics: diagnostics,
      );
      final line = await managed.wait(
        'ready',
        readyLimit ?? Duration(seconds: clustered ? 90 : 15),
        managed.first.future,
      );
      if (!line.startsWith('ready ')) {
        throw const FormatException('unexpected readiness line');
      }
      final url = Uri.parse(line.substring(6));
      if (url.scheme != (tls ? 'tls' : 'nats') ||
          url.host != '127.0.0.1' ||
          !url.hasPort ||
          url.port == 0) {
        throw const FormatException('invalid loopback URL');
      }
      afterReady?.call();
      return NatsTestServer._(managed, scratch, url);
    } on Object catch (error) {
      await managed.close();
      if (scratch.existsSync()) scratch.deleteSync(recursive: true);
      final reason = switch (error) {
        StateError(:final message) ||
        NatsStartupException(:final message) => message,
        _ => 'broker failed to start',
      };
      final tail = diagnostics.text.trim();
      final message = tail.isEmpty ? reason : '$reason: $tail';
      throw NatsStartupException(
        token == null || token.isEmpty
            ? message
            : message.replaceAll(token, '[redacted]'),
      );
    }
  }

  /// Holds stdin until stream creation finishes. On cancellation, close the
  /// lease before using a second guard to bound reaping.
  Future<void> createStream({
    String? token,
    Duration? setupLimit,
    String? barrier,
    LaunchGate? gate,
  }) async {
    final limit = setupLimit ?? const Duration(seconds: 10);
    final managed = _Managed(gate ?? LaunchGate(), limit, _server.deadline);
    try {
      await managed.start(
        '${Directory.current.parent.path}/build/plugins/natsdev',
        [
          'stream',
          '--url',
          url.toString(),
          '--exit-on-stdin-close',
          if (setupLimit != null) ...['--setup-limit', _flag(limit)],
          if (barrier != null) ...['--hold-before-setup', barrier],
          if (url.scheme == 'tls') ...['--tls-ca', rootCertificate.path],
        ],
        {'CORRELIA_NATSDEV_TOKEN': ?token},
      );
      await managed.wait('setup', limit, () async {
        if (await managed.first.future != 'stream CORRELIA_EVENTS' ||
            await managed.gate.reaped != 0) {
          throw const FormatException('stream setup');
        }
      }());
    } on Object {
      throw NatsStartupException('stream setup failed');
    } finally {
      await managed.close();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _server.close();
    } finally {
      if (scratch.existsSync()) scratch.deleteSync(recursive: true);
    }
  }
}

final class _Managed {
  _Managed(this.gate, this.stopLimit, this.deadline);
  final LaunchGate gate;
  final Duration stopLimit;
  final NatsDeadline? deadline;
  final first = Completer<String>();
  Future<void>? drained;
  Future<void> start(
    String executable,
    List<String> args,
    Map<String, String> environment, {
    BoundedDiagnostics? diagnostics,
  }) async {
    final child = await gate.start(executable, args, environment);
    final output = child.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach((line) {
          if (!first.isCompleted) first.complete(line);
        })
        .whenComplete(() {
          if (!first.isCompleted) first.complete('');
        });
    drained = Future.wait([
      output,
      diagnostics?.consume(child.stderr) ?? child.stderr.drain<void>(),
    ]);
  }

  Future<T> wait<T>(String stage, Duration limit, Future<T> value) {
    final trigger = deadline?.call(stage, limit);
    if (trigger == null) return value.timeout(limit);
    return Future.any([
      value,
      trigger.then<T>((_) => throw TimeoutException(stage)),
    ]);
  }

  Future<void> close() async {
    if (drained == null) return;
    try {
      await gate.child.stdin.close();
    } on IOException {
      /* Exited before cleanup. */
    }
    try {
      await wait('stop', stopLimit, gate.reaped);
    } on TimeoutException {
      gate.forceStop();
    }
    await gate.reaped;
    await drained;
  }
}
