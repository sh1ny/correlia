import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/os/linux_libc.dart';
import 'package:test/test.dart';

void main() {
  test('a pinned handle follows exec and stops the original child', () async {
    final child = await Process.start('/bin/sh', [
      '-c',
      r"read -r token && exec /bin/sh -c 'echo $$; read -r done'",
    ]);
    addTearDown(() async {
      await child.stdin.close();
      await child.exitCode;
    });
    final handle = Pidfd.open(child.pid);
    addTearDown(handle.close);
    child.stdin.writeln('go');
    await child.stdin.flush();
    final pid = await child.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first;
    expect(pid, '${child.pid}');
    handle.send(ProcessSignal.sigkill);
    expect(await child.exitCode, -ProcessSignal.sigkill.signalNumber);
  });
}
