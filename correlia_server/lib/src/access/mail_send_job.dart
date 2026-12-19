/// The mail-send entry point's work: one sign-in mail, read from standard
/// input, sent through `mailer`, its outcome written to standard output
/// (D8). The server starts one process per send and kills it at the send
/// deadline, so the operating system closes the connection at once.
///
/// This library imports only `mailer` and the Dart SDK, so the entry point
/// starts fast.
library;

import 'dart:convert';
import 'dart:io';

import 'package:mailer/mailer.dart' as mailer;
import 'package:mailer/smtp_server.dart' as mailer;

/// The line the process writes when the server took the mail.
const mailSendSent = 'sent';

/// The prefix of the line the process writes when the send failed; the
/// error's class name follows it.
const mailSendFailed = 'failed ';

/// One send: where, how and what. The server checks every field before it
/// writes the job.
typedef MailSendJob = ({
  String host,
  int port,
  String security,
  String? user,
  String? password,
  String sender,
  String address,
  String subject,
  String text,
  String? trust,
});

/// [job] as the one JSON line the process reads.
String encodeMailSendJob(MailSendJob job) => jsonEncode({
  'host': job.host,
  'port': job.port,
  'security': job.security,
  'user': job.user,
  'password': job.password,
  'sender': job.sender,
  'address': job.address,
  'subject': job.subject,
  'text': job.text,
  'trust': job.trust,
});

MailSendJob _decode(String line) => switch (jsonDecode(line)) {
  {
    'host': final String host,
    'port': final int port,
    'security': final String security,
    'user': final String? user,
    'password': final String? password,
    'sender': final String sender,
    'address': final String address,
    'subject': final String subject,
    'text': final String text,
    'trust': final String? trust,
  } =>
    (
      host: host,
      port: port,
      security: security,
      user: user,
      password: password,
      sender: sender,
      address: address,
      subject: subject,
      text: text,
      trust: trust,
    ),
  _ => throw const FormatException('not a mail-send job'),
};

/// Reads one job from [input], sends it and writes one outcome line to
/// [output]: [mailSendSent], or [mailSendFailed] and the error's class.
/// Nothing else is written, so no address, code or password leaves the
/// process.
Future<void> runMailSend(Stream<List<int>> input, IOSink output) async {
  String outcome;
  try {
    final job = _decode(await input.transform(utf8.decoder).join());
    if (job.trust case final trust?) {
      SecurityContext.defaultContext.setTrustedCertificates(trust);
    }
    final server = mailer.SmtpServer(
      job.host,
      port: job.port,
      ssl: job.security == 'tls',
      allowInsecure: job.security == 'none',
      username: job.user,
      password: job.password,
    );
    final message = mailer.Message()
      ..from = mailer.Address(job.sender)
      ..recipients.add(job.address)
      ..subject = job.subject
      ..text = job.text;
    await mailer.send(message, server);
    outcome = mailSendSent;
  } on Object catch (error) {
    outcome = '$mailSendFailed${error.runtimeType}';
  }
  output.writeln(outcome);
  await output.flush();
}
