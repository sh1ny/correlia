import 'dart:convert';
import 'dart:io';

/// Stands in for the mail-send entry point: writes its arguments, its
/// environment and what it read on standard input to the file named by
/// its last argument, then reports the mail sent.
Future<void> main(List<String> args) async {
  final input = await stdin.transform(utf8.decoder).join();
  File(args.last).writeAsStringSync(
    jsonEncode({
      'args': args,
      'environment': Platform.environment,
      'stdin': input,
    }),
  );
  stdout.writeln('sent');
  await stdout.flush();
  exit(0);
}
