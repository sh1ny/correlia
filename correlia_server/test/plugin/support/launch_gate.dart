import 'dart:async';
import 'dart:io';

import 'package:correlia_server/src/os/linux_libc.dart';

/// Pins a single process before authorizing exec through its stdin pipe.
///
/// A pidfd helps only a living launcher. Fixtures that ignore stdin must first
/// connect to our lease and exit on failed connect or EOF. Listen before
/// authorizing the launch and accept afterwards, so death on either side of
/// the authorization cannot leave an uncooperative process behind.
final class LaunchGate {
  LaunchGate({
    this.leasePath,
    this.openHandle = Pidfd.open,
    this.authorize = true,
    this.onAuthorize,
  });
  final String? leasePath;
  final Pidfd Function(int) openHandle;
  final bool authorize;
  final void Function()? onAuthorize;
  Pidfd? _handle;
  ServerSocket? _listener;
  Socket? _lease;
  final _accepted = Completer<void>();
  Future<void> get accepted => _accepted.future;
  bool signalled = false;
  int? status;
  late final Process child;
  late final Future<int> reaped;

  Future<Process> start(
    String executable,
    List<String> args,
    Map<String, String> environment,
  ) async {
    if (leasePath case final path?) {
      _listener = await ServerSocket.bind(
        InternetAddress(path, type: InternetAddressType.unix),
        0,
      );
    }
    try {
      child = await Process.start(
        '/bin/sh',
        [
          '-c',
          r'IFS= read -r g; [ "$g" = go ] && exec "$@"; exit 97',
          'gate',
          executable,
          ...args,
        ],
        environment: environment,
        includeParentEnvironment: false,
      );
    } on Object {
      await _listener?.close();
      rethrow;
    }
    reaped = child.exitCode.then((code) async {
      status = code;
      _handle?.close();
      _lease?.destroy();
      await _listener?.close();
      return code;
    });
    try {
      _handle = openHandle(child.pid);
    } on Object {
      final drained = Future.wait([
        child.stdout.drain<void>(),
        child.stderr.drain<void>(),
      ]);
      child.stdin.writeln('stop');
      await child.stdin.close();
      await reaped;
      await drained;
      throw StateError('kill handle not established');
    }
    if (authorize) {
      onAuthorize?.call();
      child.stdin.writeln('go');
      await child.stdin.flush();
      _listener?.listen(
        (socket) {
          if (_lease != null || status != null) {
            socket.destroy();
            return;
          }
          _lease = socket;
          _accepted.complete();
        },
        onError: (Object error) {
          forceStop();
        },
      );
    }
    return child;
  }

  void forceStop() {
    if (status == null && _handle != null) {
      signalled = true;
      _handle!.send(ProcessSignal.sigkill);
    }
  }

  void releaseLease() => _lease?.destroy();
}
