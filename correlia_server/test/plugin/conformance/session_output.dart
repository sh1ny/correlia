part of 'conformance_suite.dart';

/// Count payload bytes across transports but keep their lines independent.
final class SessionOutput {
  SessionOutput(this.report, this.scanner, this.order);
  final CheckReport report;
  final SecretScanner scanner;
  final EndOrder order;
  final stdoutSeen = Completer<void>(), stderrSeen = Completer<void>();
  final forwardedDone = Completer<void>(), exitDone = Completer<void>();
  final _logs = <String, List<int>>{};
  static const bound = 1 << 20;
  int _stdout = 0;
  bool boundary = false;
  int? observedExit;
  void pipe(PluginPipe stream, List<int>? bytes) {
    if (bytes == null) {
      report.pipeEnds++;
      return;
    }
    if (stream == PluginPipe.handshake) {
      scanner.output('handshake line', bytes);
      return;
    }
    _capture(
      stream == PluginPipe.stdout ? 'stdout pipe' : 'stderr pipe',
      stream == PluginPipe.stdout,
      bytes,
    );
  }

  void _capture(String stream, bool stdout, List<int> bytes) {
    if (bytes.isEmpty) return;
    scanner.output(stream, bytes);
    final remaining = bound - (stdout ? _stdout : report.retainedStderr);
    if (bytes.length > remaining) {
      report.failures.add('$stream: output over bound');
    }
    final length = min(remaining, bytes.length);
    if (stdout) {
      _stdout += length;
      report.failures.add('$stream: extra stdout after handshake');
    } else {
      report.retainedStderr += length;
      if (length > 0) (_logs[stream] ??= []).addAll(bytes.take(length));
    }
  }

  void forwarded(List<int>? envelope, Object? error) {
    if (envelope == null) {
      if (error != null &&
          !boundary &&
          !(error is GrpcError && error.code == StatusCode.unimplemented)) {
        report.failures.add('forwarded stream failed before shutdown');
      }
      if (order == EndOrder.exitFirst && !exitDone.isCompleted) {
        unawaited(exitDone.future.then((_) => _streamEnd()));
      } else {
        _streamEnd();
      }
      return;
    }
    try {
      final (:channel, :payload) = decodeStdioData(envelope);
      final stdout = channel == StdioChannel.stdout;
      _capture('forwarded ${channel.name}', stdout, payload);
      report.forwardedCounts.update(
        channel.name,
        (n) => n + payload.length,
        ifAbsent: () => payload.length,
      );
      final seen = stdout ? stdoutSeen : stderrSeen;
      if (!seen.isCompleted) seen.complete();
    } on FormatException catch (e) {
      report.failures.add('forwarded stream: ${e.message}');
    }
  }

  void _streamEnd() {
    report.ends.add('stream');
    report.forwardedEnded = true;
    forwardedDone.complete();
  }

  void exit(int code) {
    observedExit = code;
    report.exitCode = code;
    void notify() {
      report.ends.add('exit');
      exitDone.complete();
    }

    if (order == EndOrder.streamFirst && !forwardedDone.isCompleted) {
      unawaited(forwardedDone.future.then((_) => notify()));
    } else {
      notify();
    }
  }

  void judge() {
    for (final entry in _logs.entries) {
      var line = 1, start = 0;
      final bytes = entry.value;
      for (var i = 0; i <= bytes.length; i++) {
        if (i < bytes.length && bytes[i] != 10) continue;
        if (i > start) {
          try {
            final value = jsonDecode(
              const Utf8Decoder().convert(bytes, start, i),
            );
            if (value is! Map) throw const FormatException();
          } on FormatException {
            report.failures.add(
              '${entry.key} line $line: expected JSON object',
            );
            break;
          }
        }
        start = i + 1;
        line++;
      }
    }
  }
}
