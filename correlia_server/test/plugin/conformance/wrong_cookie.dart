part of 'conformance_suite.dart';

extension on ConformanceSession {
  Future<void> _wrongCookie() async {
    final launch = await host.prepareLaunchForTesting();
    final Process process;
    try {
      process = await gate.start(
        launch.executable,
        launch.arguments,
        launch.wrongCookie,
      );
    } on StateError {
      report.failures.add('kill handle not established');
      return;
    }
    final handshakeSeen = Completer<void>();
    final prefix = <int>[];
    var count = 0;
    final done = [Completer<void>(), Completer<void>()];
    void end(int index) {
      report.pipeEnds++;
      done[index].complete();
    }

    final stdout = process.stdout.listen((bytes) {
      scanner.output('stdout pipe', bytes);
      count += bytes.length;
      if (handshakeSeen.isCompleted) return;
      for (final byte in bytes) {
        if (prefix.length >= 16384) break;
        if (byte == 10) {
          final line = ascii.decode(prefix, allowInvalid: true);
          if (line.startsWith('1|') &&
              line.contains('|unix|') &&
              line.contains('|grpc|')) {
            handshakeSeen.complete();
            break;
          }
          prefix.clear();
        } else {
          prefix.add(byte);
        }
      }
    }, onDone: () => end(0));
    final stderr = process.stderr.listen(
      (bytes) => scanner.output('stderr pipe', bytes),
      onDone: () => end(1),
    );
    Future<void> close() async {
      try {
        await process.stdin.close();
      } on IOException {
        /* Exited. */
      }
    }

    final stopped = handshakeSeen.future.then((_) => close());
    try {
      await wait(WaitStage.exit, gate.reaped);
    } on TimeoutException {
      gate.forceStop();
    }
    final code = report.exitCode = await gate.reaped;
    await close();
    try {
      await wait(WaitStage.drain, Future.wait(done.map((c) => c.future)));
    } on TimeoutException {
      report.failures.add('output not drained after exit: pipe');
      await stdout.cancel();
      await stderr.cancel();
    }
    if (handshakeSeen.isCompleted) await stopped;
    final violation = switch (code) {
      _ when handshakeSeen.isCompleted => 'handshake despite wrong cookie',
      _ when count > 0 => '$count stdout bytes on wrong cookie',
      _ when gate.signalled => 'no exit on wrong cookie',
      97 || 126 || 127 => 'launch failed',
      < 0 => 'crashed on wrong cookie',
      0 => 'successful exit on wrong cookie',
      _ => null,
    };
    if (violation != null) report.failures.add(violation);
  }
}
