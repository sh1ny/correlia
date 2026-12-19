# A1. Wrong cookie

Linux x86-64, Ubuntu 24.04 on WSL2, kernel `6.18.33.2-microsoft-standard-WSL2`, glibc 2.39. Dart 3.13.7.

From the repository root, run `mise run plugins:build`. Save the following as `a1.dart` in a
scratch directory and run `mise exec -- dart "$tmp/a1.dart"` with `tmp` set to that directory.

```dart
import 'dart:io';

Future<void> main() async {
  final plugin = await Process.start('build/plugins/output-nats', [],
    environment: {'CORRELIA_PLUGIN': 'wrong', 'PLUGIN_PROTOCOL_VERSIONS': '1'},
    includeParentEnvironment: false);
  final output = plugin.stdout.fold<int>(0, (n, b) => n + b.length);
  final errors = plugin.stderr.fold<int>(0, (n, b) => n + b.length);
  final code = await plugin.exitCode;
  await plugin.stdin.close();
  final count = await output;
  stdout.writeln('exit=$code stdout=$count stderr=${await errors}');
  if (code <= 0 || const [97, 126, 127].contains(code) || count != 0) exitCode = 1;
}
```

The child exited with code 1 while stdin was open. It wrote 0 bytes to stdout and 168 to stderr.
That confirms A1. The check rejects signal deaths and the reserved launch codes 97, 126 and 127.
