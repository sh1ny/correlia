import 'dart:io';

import 'package:correlia_server/src/access/mail_send_job.dart';

/// Sends one sign-in mail whose job arrives on standard input; the server
/// starts it once per send and kills it at the deadline (D8).
Future<void> main() async {
  await runMailSend(stdin, stdout);
  exit(0);
}
