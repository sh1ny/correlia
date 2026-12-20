import 'dart:io';

import 'package:correlia_server/src/access/mail_send_job.dart';

/// The demo server's mail-send entry point: the server starts the
/// `mail_send.dart` beside its own entry point once per send (D8), so the
/// private demo entry needs this copy of `bin/mail_send.dart`.
Future<void> main() async {
  await runMailSend(stdin, stdout);
  exit(0);
}
