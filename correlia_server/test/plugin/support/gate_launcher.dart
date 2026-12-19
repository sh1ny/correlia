// Launched by the Go subreaper. The probe kills only this disposable VM.
import 'dart:async';
import 'dart:io';
import 'launch_gate.dart';

Future<void> main(List<String> args) async {
  final [stage, dir, executable, ...arguments] = args;
  final leased = stage == 'connected' || stage == 'pre';
  final lease = '$dir/lease';
  final gate = LaunchGate(
    authorize: stage != 'before',
    leasePath: leased ? lease : null,
  );
  final child = await gate.start(executable, [
    ...arguments,
    if (leased) ...['--lease', lease, '--marker', '$dir/marker'],
    if (stage == 'pre') ...['--pre-connect-barrier', '$dir/pre'],
    if (stage == 'stream') ...['--hold-before-setup', '$dir/stream'],
  ], Platform.environment);
  unawaited(child.stdout.drain<void>());
  unawaited(child.stderr.drain<void>());
  if (stage == 'connected') {
    await gate.accepted;
    final entered = File('$dir/marker.entered');
    final marker = Completer<void>();
    final watcher = Directory(dir).watch().listen((_) {
      if (entered.existsSync() && !marker.isCompleted) marker.complete();
    });
    if (!entered.existsSync()) await marker.future;
    await watcher.cancel();
  }
  stdout.writeln(child.pid);
  await stdout.flush();
  await gate.reaped;
}
