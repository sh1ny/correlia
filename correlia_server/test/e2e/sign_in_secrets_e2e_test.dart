@Tags(['e2e'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_server/src/access/sign_in_mail.dart' show mailSenders;
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';
import '../support/sign_in_seed.dart';
import '../support/test_smtp_server.dart';

const _fixtures = '../correlia_icinga2_notify/test/fixtures';
const _sender = 'correlia@example.test';
const _mailUser = 'correlia-mailer';

// Distinct sentinels, each long enough not to occur by chance.
const _serviceSecret = 'svc-sentinel-Q7ZK9WX2M4B8N6P1R5T0VJ3H';
const _mailPassword = 'mailpw-sentinel-H8J2K4L6M9N1';
const _inboxPassword = 'inboxpw-sentinel-C3D5F7G9';
// A leading zero, so a search that reads the code as a number misses it.
const _anaCode = '047193';
const _wrongCode = '918273';

const _ana = 'ana-si25@example.test';
const _ben = 'ben-si25@example.test';
const _cara = 'cara-si25@example.test';
const _dan = 'dan-si25@example.test';
const _eve = 'eve-si25@example.test';
const _fay = 'fay-si25@example.test';

/// The stored-log endpoints the access methods use; none may be stored.
const _quietEndpoints = {'signIn', 'firstAdmin', 'me', 'sessions', 'people'};

/// One call as the wire carried it: the status, every header and the body.
typedef _Reply = ({int status, String head, String body, List<String> cookies});

/// Calls `/<endpoint>/<method>` and records the whole answer under [what].
Future<_Reply> _call(
  List<(String, _Reply)> replies,
  String what,
  ChildServer child,
  String endpoint,
  String method,
  Map<String, Object?> arguments, {
  required String origin,
  String? cookie,
  String? bearer,
  Map<String, String>? query,
  String? rawBody,
  Map<String, String> headers = const {},
}) async {
  final http = HttpClient();
  try {
    final request = await http.openUrl(
      'POST',
      Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: child.apiPort,
        path: '/$endpoint/$method',
        queryParameters: query,
      ),
    );
    request.headers.contentType = ContentType.json;
    request.headers.set('origin', origin);
    if (cookie != null) {
      request.headers.set('cookie', cookie);
      request.headers.set('x-serverpod-auth-mode', 'cookie');
    }
    if (bearer != null) request.headers.add('authorization', 'Bearer $bearer');
    headers.forEach(request.headers.set);
    request.write(rawBody ?? jsonEncode(arguments));
    final response = await request.close();
    final head = StringBuffer('${response.statusCode}\n');
    response.headers.forEach((name, values) {
      for (final value in values) {
        head.writeln('$name: $value');
      }
    });
    final reply = (
      status: response.statusCode,
      head: '$head',
      body: await response.transform(utf8.decoder).join(),
      cookies: response.headers[HttpHeaders.setCookieHeader] ?? const [],
    );
    replies.add((what, reply));
    return reply;
  } finally {
    http.close(force: true);
  }
}

/// Sends [request] as raw bytes to [port] and returns all it got back; a
/// server that resets the connection gives what arrived before the reset.
Future<String> _raw(int port, String request) async {
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
  // A reset also fails the socket's done future; the reply is read below.
  socket.done.ignore();
  final bytes = BytesBuilder();
  final done = Completer<void>();
  socket.listen(
    bytes.add,
    onError: (Object _) {
      if (!done.isCompleted) done.complete();
    },
    onDone: () {
      if (!done.isCompleted) done.complete();
    },
  );
  try {
    socket.add(latin1.encode(request));
    await socket.flush();
  } on SocketException {
    // The server closed first; what it sent is still read.
  }
  await done.future.timeout(const Duration(seconds: 30));
  socket.destroy();
  return latin1.decode(bytes.takeBytes());
}

/// The six-digit code in [mail]'s text.
String _codeOf(TestMail mail) =>
    RegExp(r'(?<!\d)\d{6}(?!\d)').firstMatch(mail.text)!.group(0)!;

/// Whether [text] holds [secret]; a code matches only as a whole number,
/// not inside a longer one, a decimal or a time.
bool _holds(String text, String secret) => RegExp(r'^\d+$').hasMatch(secret)
    ? RegExp('(?<![\\d.:])$secret(?!\\d)').hasMatch(text)
    : text.contains(secret);

/// Every row of every public table, one JSON text per row.
Future<String> _tables(Connection pg) async {
  final names = await pg.execute(
    "SELECT tablename FROM pg_tables WHERE schemaname = 'public' "
    'ORDER BY tablename',
  );
  final all = StringBuffer();
  for (final [Object? name, ...] in names) {
    final rows = await pg.execute(
      'SELECT to_jsonb(t)::text FROM "$name" t',
    );
    for (final [Object? row, ...] in rows) {
      all.writeln('$name $row');
    }
  }
  return '$all';
}

/// The token line [sink] holds: `<token> <generation> <writer>`.
String _tokenIn(File sink) => sink.readAsLinesSync().last.split(' ').first;

/// A child's access environment with the sentinel service secret.
Map<String, String> _sentinelKeys(Map<String, String> extra) => {
  'SERVERPOD_SERVICE_SECRET': _serviceSecret,
  ...extra,
};

void main() {
  test(
    'SI25b child-server tests print no token',
    () => withOperatorProcess((p) async {
      final dir = await Directory.systemTemp.createTemp('correlia-si25b-');
      addTearDown(() => dir.delete(recursive: true));
      final sink = File('${dir.path}/token');
      final child = await p.startAccess(
        overrides: {'CORRELIA_TEST_TOKEN_SINK': sink.path},
      );
      final token = _tokenIn(sink);
      expect(token, startsWith('fa1.'));
      // The ordinary test config turns printing off: the child names the
      // command instead of the token.
      expect(
        child.fullLog,
        contains('Run `access first-admin-token`'),
        reason: child.output,
      );
      expect(
        child.fullLog.contains(token),
        isFalse,
        reason: 'the output holds the first-admin token',
      );
    }),
  );

  test(
    'SI26 a malformed cookie is not echoed',
    () => withOperatorProcess((p) async {
      final child = await p.startAccess();
      const value = 'not-a-session-SI26-sentinel-5F8K2';
      final replies = <(String, _Reply)>[];
      for (final cookie in [
        '${sessionCookieName()}=$value',
        '${sessionCookieName()}=cs1.$value',
        '${sessionCookieName()}=$value; ${sessionCookieName()}=$value',
      ]) {
        final reply = await _call(
          replies,
          cookie,
          child,
          'me',
          'whoAmI',
          {},
          origin: consoleOrigin(child),
          cookie: cookie,
        );
        expect(reply.status, isNot(200), reason: cookie);
        expect('${reply.head}${reply.body}', isNot(contains(value)));
      }
      expect(child.fullLog, isNot(contains(value)));
    }),
  );

  test(
    'SI25 secrets do not leak',
    () => withOperatorProcess((p) async {
      final dir = await Directory.systemTemp.createTemp('correlia-si25-');
      addTearDown(() => dir.delete(recursive: true));
      final sink = File('${dir.path}/token');
      final cookieName = sessionCookieName(_serviceSecret);
      final outputs = <(String, String)>[];
      final replies = <(String, _Reply)>[];

      // Phase 0: the first start applies the schema and records the key
      // check; with no admin, setup writes a token to the in-process sink.
      final first = await p.startAccess(
        overrides: _sentinelKeys({'CORRELIA_TEST_TOKEN_SINK': sink.path}),
      );
      final sinkToken = _tokenIn(sink);
      final origin = originOf(first);
      final tokenRun = await runAccessCommand(
        p,
        ['first-admin-token'],
        origin: origin,
        secret: _serviceSecret,
      );
      expect(tokenRun.exitCode, 0, reason: '${tokenRun.stderr}');
      final token = RegExp(
        r'First-admin token: (\S+)',
      ).firstMatch('${tokenRun.stdout}')!.group(1)!;
      expect(await first.closeStdin(), anyOf(0, 143));
      outputs.add(('first start', first.fullLog));

      // Session and query logging on for every later start.
      final pg = await p.connect();
      final settings = await pg.execute('''
        UPDATE serverpod_runtime_settings SET
          "logSettings" = ("logSettings"::jsonb
            || '{"logAllSessions": true, "logAllQueries": true}')::json,
          "logServiceCalls" = true,
          "logMalformedCalls" = true
      ''');
      expect(settings.affectedRows, 1);

      await seedInvitedWithCode(
        pg,
        _ana,
        _anaCode,
        secret: _serviceSecret,
      );
      for (final address in [_ben, _cara, _dan]) {
        await seedInvitedWithCode(
          pg,
          address,
          '000000',
          secret: _serviceSecret,
        );
      }
      final smtp = await TestSmtpServer.start(
        tls: SecurityContext()
          ..useCertificateChain('$_fixtures/server_one.pem')
          ..usePrivateKey('$_fixtures/server_one.key'),
      );
      addTearDown(smtp.close);
      // The installation's origin is recorded with the first start's web
      // port, so this process keeps that origin and serves no web pages.
      final api = await p.startAccess(
        overrides: _sentinelKeys({
          'SERVERPOD_ALLOWED_ORIGINS': origin,
          'CORRELIA_TEST_WEB_SERVER': 'off',
          'CORRELIA_TEST_SIGN_IN_MAIL': jsonEncode({
            'host': '127.0.0.1',
            'port': smtp.port,
            'sender': _sender,
            'security': 'starttls',
            'user': _mailUser,
          }),
          'SERVERPOD_PASSWORD_signInMailPassword': _mailPassword,
          // A password the server is given but never uses, as the
          // bundle's inbox password is.
          'SERVERPOD_PASSWORD_mailInboxPassword': _inboxPassword,
          'CORRELIA_TEST_MAIL_TRUST': File(
            '$_fixtures/ca_one.pem',
          ).absolute.path,
        }),
      );

      Future<_Reply> call(
        String what,
        String endpoint,
        String method,
        Map<String, Object?> arguments, {
        String? cookie,
        String? bearer,
        Map<String, String>? query,
        String? rawBody,
        Map<String, String> headers = const {},
      }) => _call(
        replies,
        what,
        api,
        endpoint,
        method,
        arguments,
        origin: origin,
        cookie: cookie,
        bearer: bearer,
        query: query,
        rawBody: rawBody,
        headers: headers,
      );

      // The first admin claims the installation by a mailed code, while no
      // admin exists yet. The api process's start replaced the token, so
      // the command gives the current one.
      final claimRun = await runAccessCommand(
        p,
        ['first-admin-token'],
        origin: origin,
        secret: _serviceSecret,
      );
      expect(claimRun.exitCode, 0, reason: '${claimRun.stderr}');
      final claimToken = RegExp(
        r'First-admin token: (\S+)',
      ).firstMatch('${claimRun.stdout}')!.group(1)!;
      final claimRequest = await call(
        'claim request',
        'firstAdmin',
        'requestCode',
        {'token': claimToken, 'address': _eve},
      );
      expect(claimRequest.status, 200, reason: claimRequest.body);
      await smtp.until(() => smtp.mails.length == 1);
      final claimCode = _codeOf(smtp.mails.single);
      final claim = await call('claim entry', 'firstAdmin', 'enterCode', {
        'token': claimToken,
        'address': _eve,
        'code': claimCode,
      });
      expect(claim.status, 200, reason: claim.body);
      final claimSecret = RegExp(
        '$cookieName=([^;]+)',
      ).firstMatch(claim.cookies.single)!.group(1)!;
      expect(
        (await call(
          'claimed whoAmI',
          'me',
          'whoAmI',
          {},
          cookie: '$cookieName=$claimSecret',
        )).status,
        200,
      );

      final admin = await seedPerson(pg, 'admin');
      final adminSecond = await seedSession(pg, admin.personId);
      final adminThird = await seedSession(pg, admin.personId);
      final operator = await seedPerson(pg, 'operator');
      final adminCookie = sessionCookie(admin, cookieName);
      final operatorCookie = sessionCookie(operator, cookieName);

      // Sign-in: a wrong entry, the right one, identity, sign-out.
      expect(
        accessErrorCode(
          _asAccess(
            await call('wrong entry', 'signIn', 'enterCode', {
              'address': _ana,
              'code': _wrongCode,
            }),
          ),
        ),
        'code_refused',
      );
      final entry = await call('entry', 'signIn', 'enterCode', {
        'address': _ana,
        'code': _anaCode,
      });
      expect(entry.status, 200, reason: entry.body);
      final sessionSecret = RegExp(
        '$cookieName=([^;]+)',
      ).firstMatch(entry.cookies.single)!.group(1)!;
      final signedIn = jsonDecode(entry.body) as Map<String, Object?>;
      final anaCookie = '$cookieName=$sessionSecret';
      expect(
        (await call('whoAmI', 'me', 'whoAmI', {}, cookie: anaCookie)).status,
        200,
      );

      // Code requests: a known address gets its mail, an unknown one the
      // same answer and no mail.
      await call('request', 'signIn', 'requestCode', {'address': _ben});
      await smtp.until(() => smtp.mails.length == 2);
      final benCode = _codeOf(smtp.mails.last);
      await call('unknown request', 'signIn', 'requestCode', {
        'address': 'nobody-si25@example.test',
      });

      // Sessions, as the admin.
      expect(
        (await call(
          'listMine',
          'sessions',
          'listMine',
          {},
          cookie: adminCookie,
        )).status,
        200,
      );
      expect(
        (await call('end', 'sessions', 'end', {
          'handle': adminSecond.handle,
        }, cookie: adminCookie)).status,
        200,
      );
      expect(
        (await call(
          'endAllOthers',
          'sessions',
          'endAllOthers',
          {},
          cookie: adminCookie,
        )).status,
        200,
      );
      expect(
        (await call(
          'stale cookie',
          'me',
          'whoAmI',
          {},
          cookie: '$cookieName=${adminThird.secret}',
        )).status,
        isNot(200),
      );

      // People: allowed and refused admin calls.
      expect(
        (await call('people list', 'people', 'list', {
          'limit': 10,
        }, cookie: adminCookie)).status,
        200,
      );
      final refusedCalls = <(String, String, Map<String, Object?>, String)>[
        ('people', 'list', {'limit': 10}, operatorCookie),
        ('people', 'endSessions', {'personId': admin.personId}, adminCookie),
        (
          'people',
          'changeRole',
          {'personId': admin.personId, 'role': 'viewer'},
          adminCookie,
        ),
        (
          'people',
          'invite',
          {'address': 'new-si25@example.test', 'role': 'owner'},
          adminCookie,
        ),
        (
          'people',
          'invite',
          {
            'address': 'new-si25@example.test',
            'role': 'viewer',
          },
          operatorCookie,
        ),
      ];
      for (final (endpoint, method, arguments, cookie) in refusedCalls) {
        final reply = await call(
          'refused $method',
          endpoint,
          method,
          arguments,
          cookie: cookie,
        );
        expect(reply.status, isNot(200), reason: '$method ${reply.body}');
      }
      expect(
        (await call('endSessions', 'people', 'endSessions', {
          'personId': operator.personId,
        }, cookie: adminCookie)).status,
        200,
      );
      for (final (method, arguments) in <(String, Map<String, Object?>)>[
        ('invite', {'address': 'new-si25@example.test', 'role': 'viewer'}),
        ('changeRole', {'personId': operator.personId, 'role': 'viewer'}),
        ('remove', {'personId': operator.personId}),
      ]) {
        final reply = await call(
          method,
          'people',
          method,
          arguments,
          cookie: adminCookie,
        );
        expect(reply.status, 200, reason: '$method ${reply.body}');
      }

      // First-admin calls with the real and the sink's token, and a
      // malformed one.
      for (final (label, value) in [
        ('token', token),
        ('sink token', sinkToken),
        ('malformed token', 'fa1.$_serviceSecret'),
      ]) {
        await call('$label request', 'firstAdmin', 'requestCode', {
          'token': value,
          'address': _ana,
        });
        await call('$label entry', 'firstAdmin', 'enterCode', {
          'token': value,
          'address': _ana,
          'code': _anaCode,
        });
      }

      // Secrets in a query string, malformed bodies and wrong types.
      expect(
        (await call(
          'code in query',
          'signIn',
          'enterCode',
          {
            'address': _ben,
            'code': benCode,
          },
          query: {'code': benCode},
        )).status,
        400,
      );
      expect(
        (await call(
          'token in query',
          'firstAdmin',
          'requestCode',
          {
            'token': token,
            'address': _ana,
          },
          query: {'token': token},
        )).status,
        400,
      );
      for (final (label, body) in [
        ('truncated body', '{"address": "$_ben", "code": "$benCode"'),
        ('wrong type', '{"address": "$_ben", "code": ${int.parse(benCode)}}'),
        ('token body', '{"token": "$token", "address": 5}'),
        ('secret body', '{"address": "$_serviceSecret", "code": "$benCode"'),
      ]) {
        final reply = await call(
          label,
          'signIn',
          'enterCode',
          {},
          rawBody: body,
        );
        expect(reply.status, 400, reason: label);
      }

      // Headers that hold sentinels, and rejected credentials.
      await call(
        'sentinel headers',
        'me',
        'whoAmI',
        {},
        headers: {
          'x-correlia-note': _serviceSecret,
          'user-agent': 'agent $_mailPassword',
          'correlia-session': token,
        },
        cookie: '$cookieName=$_inboxPassword',
      );
      await call('bearer token', 'me', 'whoAmI', {}, bearer: token);
      await call('bearer secret', 'incidentOperator', 'listNotes', {
        'incidentId': '1',
      }, bearer: _serviceSecret);
      await call(
        'bearer session',
        'alertConsole',
        'snapshot',
        {},
        bearer: admin.secret,
      );

      // A malformed request target and an unlisted origin, raw.
      final host = '127.0.0.1:${api.apiPort}';
      final body = '{"address": "$_ben", "code": "$benCode"}';
      final rawAnswers = <String>[
        for (final (target, sent) in [
          ('/signIn/enterCode?code=$benCode&x=%ZZ', origin),
          ('/signIn/enter%Code/$token', origin),
          ('/signIn/enterCode', 'http://$_serviceSecret.example.test'),
        ])
          await _raw(
            api.apiPort,
            'POST $target HTTP/1.1\r\n'
            'Host: $host\r\n'
            'Origin: $sent\r\n'
            'Cookie: $cookieName=$sessionSecret\r\n'
            'Content-Type: application/json\r\n'
            'Content-Length: ${body.length}\r\n'
            'Connection: close\r\n'
            '\r\n'
            '$body',
          ),
      ];

      // A database error during an entry.
      await pg.execute('ALTER TABLE sign_in_code RENAME TO sign_in_code_si25');
      try {
        await call('database error', 'signIn', 'enterCode', {
          'address': _ben,
          'code': benCode,
        });
      } finally {
        await pg.execute(
          'ALTER TABLE sign_in_code_si25 RENAME TO sign_in_code',
        );
      }

      // A failed send.
      smtp.behaviour = SmtpBehaviour.refuse;
      await call('failed send', 'signIn', 'requestCode', {'address': _cara});
      await smtp.until(() => smtp.refused.length == 1);
      await api.waitForOutput(RegExp(r'Sign-in mail not sent: \w+'));
      final caraCode = _codeOf(smtp.refused.single);

      // The control: a signed-in alert console call is stored.
      expect(
        (await call(
          'control',
          'alertConsole',
          'snapshot',
          {},
          cookie: adminCookie,
        )).status,
        200,
      );

      // Sign-out, then a shutdown with a mail still queued.
      expect(
        (await call('signOut', 'signIn', 'signOut', {
          'expectedSession': signedIn['sessionHandle'],
          'expectedInstallation': signedIn['installationId'],
        }, cookie: anaCookie)).status,
        200,
      );
      // Every sender holds a connection that never answers, so one more
      // known-code mail stays queued until the shutdown drops it.
      smtp.behaviour = SmtpBehaviour.hang;
      final connections = smtp.connections.length;
      final holders = [
        _dan,
        for (var i = 1; i < mailSenders; i++) 'holder$i-si25@example.test',
      ];
      for (final address in holders.skip(1)) {
        await seedInvitedWithCode(
          pg,
          address,
          '000000',
          secret: _serviceSecret,
        );
      }
      final fay = await seedInvitedWithCode(
        pg,
        _fay,
        '000000',
        secret: _serviceSecret,
      );
      for (final address in holders) {
        await call('held', 'signIn', 'requestCode', {'address': address});
      }
      await smtp.until(
        () => smtp.connections.length == connections + mailSenders,
      );
      await call('queued', 'signIn', 'requestCode', {'address': _fay});
      final queuedCode = await storedCode(pg, fay, secret: _serviceSecret);
      expect(await api.closeStdin(), anyOf(0, 143), reason: api.output);
      expect(
        api.fullLog,
        contains('Sign-in mail queue closed: 1 queued mails dropped'),
      );
      expect(smtp.connections, hasLength(connections + mailSenders));
      outputs.add(('api', api.fullLog));

      // A start that fails on a bad mail setting.
      final refused = await p.startAccess(
        wait: false,
        overrides: _sentinelKeys({
          'CORRELIA_TEST_SIGN_IN_MAIL': jsonEncode({
            'host': 'mail.example.test',
            'port': 25,
            'sender': _sender,
            'security': 'none',
            'user': _mailUser,
          }),
          'SERVERPOD_PASSWORD_signInMailPassword': _mailPassword,
        }),
      );
      expect(await refused.exitCode, isNot(0));
      expect(refused.fullLog, contains('Start refused: signInMail'));
      outputs.add(('refused start', refused.fullLog));

      // Each command; the token command now refuses, as an admin exists.
      for (final (args, status) in [
        (['first-admin-token'], 1),
        (['invite', 'cmd-si25@example.test', 'viewer'], 0),
        (['end-all-sessions'], 0),
        (['end-all-sessions', '--accept-new-service-secret'], 0),
      ]) {
        final run = await runAccessCommand(
          p,
          args,
          origin: origin,
          secret: _serviceSecret,
        );
        expect(run.exitCode, status, reason: '$args ${run.stderr}');
        outputs.add(('access $args', '${run.stdout}\n${run.stderr}'));
      }
      final wrongKey = await runAccessCommand(
        p,
        ['end-all-sessions'],
        origin: origin,
        secret: '$_mailPassword-not-the-service-secret',
      );
      outputs.add(('wrong key', '${wrongKey.stdout}\n${wrongKey.stderr}'));

      // The control is stored and no access call is.
      final stored = await pg.execute(
        'SELECT DISTINCT endpoint FROM serverpod_session_log',
      );
      final endpoints = {for (final [Object? e, ...] in stored) '$e'};
      expect(endpoints, contains('alertConsole'));
      expect(endpoints.intersection(_quietEndpoints), isEmpty);

      final tables = await _tables(pg);
      final catcher = [
        for (final record in smtp.connections) ...record.commands,
      ].join('\n');
      final sentinels = {
        'service secret': _serviceSecret,
        'mail password': _mailPassword,
        'inbox password': _inboxPassword,
        'token': token,
        'sink token': sinkToken,
        'code': _anaCode,
        'wrong code': _wrongCode,
        'mailed code': benCode,
        'failed-send code': caraCode,
        'queued code': queuedCode,
        'session secret': sessionSecret,
        'claim token': claimToken,
        'claim code': claimCode,
        'claim session secret': claimSecret,
        'admin session': admin.secret,
        'admin second session': adminSecond.secret,
        'admin third session': adminThird.secret,
        'operator session': operator.secret,
      };
      // Each mail may hold its own code and nothing else.
      final ownCodes = <String, String>{};
      // Each place carries its ordinal: two calls may share a label, and
      // neither may hide the other.
      final places = <String, String>{
        for (final (n, (what, text)) in outputs.indexed)
          'output of $what #$n': text,
        'stored tables': tables,
        'catcher commands': catcher,
        for (final (n, (what, reply)) in replies.indexed) ...{
          'reply to $what #$n': [
            for (final line in reply.head.split('\n'))
              if (!line.startsWith('set-cookie:')) line,
            reply.body,
          ].join('\n'),
          'cookies of $what #$n': reply.cookies.join('\n'),
        },
        for (final (n, answer) in rawAnswers.indexed) 'raw answer $n': answer,
        // The token commands' own streams: each stdout may hold only its
        // own token; neither stderr may hold anything secret.
        'stdout of the token command': '${tokenRun.stdout}',
        'stderr of the token command': '${tokenRun.stderr}',
        'stdout of the claim token command': '${claimRun.stdout}',
        'stderr of the claim token command': '${claimRun.stderr}',
      };
      for (final (n, mail) in [...smtp.mails, ...smtp.refused].indexed) {
        places['mail $n'] = '${mail.data}\n${mail.text}';
        ownCodes['mail $n'] = _codeOf(mail);
      }
      expect(
        places.length,
        outputs.length +
            replies.length * 2 +
            rawAnswers.length +
            smtp.mails.length +
            smtp.refused.length +
            6,
        reason: 'every reply and output is scanned',
      );
      final found = <String>[];
      for (final MapEntry(key: place, value: text) in places.entries) {
        for (final MapEntry(key: name, value: secret) in sentinels.entries) {
          if (!_holds(text, secret)) continue;
          // A token command's stdout may hold its own token, the session
          // secret the entry's cookie, a code its own mail.
          final allowed =
              (name == 'token' && place == 'stdout of the token command') ||
              (name == 'claim token' &&
                  place == 'stdout of the claim token command') ||
              (name == 'session secret' &&
                  place.startsWith('cookies of entry #')) ||
              (name == 'claim session secret' &&
                  place.startsWith('cookies of claim entry #')) ||
              ownCodes[place] == secret;
          if (!allowed) found.add('$name in $place');
        }
      }
      // Each token command printed its token where it may.
      expect('${tokenRun.stdout}', contains(token));
      expect('${claimRun.stdout}', contains(claimToken));
      expect(found, isEmpty);
    }),
  );
}

/// [reply] in the form [accessErrorCode] reads.
AccessReply _asAccess(_Reply reply) => (
  status: reply.status,
  body: reply.body,
  stage: null,
  lookup: null,
  setCookie: reply.cookies.join('\n'),
);
