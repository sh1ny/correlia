import 'dart:io';

import '../../tool/demo/server_entry.dart' as server;

Future<void> main(List<String> arguments) async {
  final gate = await File(arguments.first).open(mode: FileMode.append);
  try {
    stdout.writeln('before-postmaster');
    await stdout.flush();
    await gate.lock(FileLock.blockingExclusive);
  } finally {
    await gate.close();
  }
  await server.main(arguments.sublist(1));
}
