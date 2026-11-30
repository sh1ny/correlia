import 'dart:io';

import 'package:correlia_icinga2_notify/correlia_icinga2_notify.dart';

/// Runs the sender and exits without waiting for any abandoned file I/O.
Future<void> main(List<String> args) => exitWithSenderResult(runSender(args));

/// Flushes the sender's diagnostic and exits with its result.
Future<void> exitWithSenderResult(Future<int> result) async {
  final code = await result;
  await stderr.flush();
  exit(code);
}
