import 'dart:isolate';
import 'dart:typed_data';

import 'package:correlia_icinga2_notify/correlia_icinga2_notify.dart';
import 'package:correlia_icinga2_notify/src/custom_ca_file.dart';

import '../../bin/main.dart' show exitWithSenderResult;
import '../manual_deadline.dart';
import '../sender_test.dart' show argv, creds;

Future<Uint8List> _pendingRead(SendPort started) => readCaInWorker(() async {
  final pending = ReceivePort();
  started.send(null);
  try {
    await pending.first;
    throw StateError('The test should not release the pending reader.');
  } finally {
    pending.close();
  }
});

Future<void> main(List<String> args) async {
  final started = ReceivePort();
  final pending = started.first;
  final ready = started.sendPort;
  final timer = ManualDeadline(const Duration(minutes: 2));
  final delivery = timer.hold(
    () => exitWithSenderResult(
      runSender(
        argv(baseUrl: args.single, over: {'--ca-file': '/creds/ca'}),
        deadline: timer.duration,
        environmentIsEmpty: () => true,
        files: creds()..loadCa = () => _pendingRead(ready),
      ),
    ),
  );
  await pending;
  timer.fire();
  await delivery;
}
