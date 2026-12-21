@Timeout(Duration(minutes: 20))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/runtime/config_file.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:correlia_tool/correlia_tool.dart' show createPrivateTree;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import '../../../test/support/shared_cluster.dart' show socketHostFor;
import '../../../test/support/sign_in_seed.dart';
import '../mail_sink.dart';
import '../private_server.dart';
import '../run_directory.dart';
import 'browser/site.dart';

/// The console config [webPort] serves on [host].
Future<Map<String, Object?>> _config(String host, int webPort) async {
  final http = HttpClient();
  try {
    final request = await http.getUrl(
      Uri.parse('http://$host:$webPort/assets/assets/config.json'),
    );
    final response = await request.close();
    expect(response.statusCode, 200);
    return (jsonDecode(await response.transform(utf8.decoder).join()) as Map)
        .cast<String, Object?>();
  } finally {
    http.close(force: true);
  }
}

/// A page on [origin]'s port that runs [script] once loaded.
Future<HttpServer> _foreignPage(String script) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    request.response
      ..headers.contentType = ContentType.html
      ..write('<!DOCTYPE html><title>other</title><script>$script</script>');
    await request.response.close();
  });
  return server;
}

/// Signs [email] in on [tab] at [origin] and waits for the list.
Future<void> _signInAt(
  Site site,
  ChromeTab tab,
  String origin,
  String email,
) async {
  await tab.open('$origin/sign-in');
  await tab.waitFor(signInStep);
  await site.signIn(tab, email);
  await consoleAs(tab, email);
}

/// Whether [url] answers 200 to a GET.
Future<bool> _answers200(Uri url) async {
  final http = HttpClient();
  try {
    final response = await (await http.getUrl(url)).close();
    await response.drain<void>();
    return response.statusCode == 200;
  } on IOException {
    return false;
  } finally {
    http.close(force: true);
  }
}

/// A server of [op]'s database started in development mode from a copy
/// of the shipped config at [shipped]: its origin list and web server as
/// shipped, its database pointed at the test's own and its `signInMail`
/// at [smtp], in a folder under `.serverpod/test-ma10h/`, so the socket
/// path stays short. Returns the console origin the config lists and the
/// bound API port.
Future<({String origin, int apiPort})> _shippedConfigServer(
  OperatorProcess op,
  String shipped,
  TestSmtpServer smtp,
  Directory bundle,
) async {
  final serverRoot = Directory.current.absolute.path;
  final origins = allowedOriginsAsWritten(const {}, shipped);
  expect(origins, hasLength(1), reason: '$shipped lists one console origin');
  final origin = origins!.single;
  final root = Directory(
    p.join(
      serverRoot,
      '.serverpod',
      'test-ma10h',
      '$pid-${DateTime.now().microsecondsSinceEpoch}',
    ),
  )..createSync(recursive: true);
  // Only this run's own root: another run may use the same parent.
  addTearDown(() => root.deleteSync(recursive: true));
  final database = op.database;
  final host = socketHostFor(
    database.socketPath,
    workingDirectory: root.path,
  );
  final config = {
    for (final MapEntry(:key, :value)
        in (loadYaml(File(shipped).readAsStringSync()) as YamlMap).entries)
      '$key': value,
    // Never the shipped database: it may be another Postgres.
    'database': {
      'host': host,
      'port': database.port,
      'name': database.name,
      'user': 'postgres',
      'isUnixSocket': true,
    },
    'signInMail': {
      'host': '127.0.0.1',
      'port': smtp.port,
      'sender': 'correlia@example.test',
      'security': 'none',
    },
  };
  Directory(p.join(root.path, 'config')).createSync();
  // JSON is YAML.
  File(
    p.join(root.path, 'config', 'development.yaml'),
  ).writeAsStringSync(jsonEncode(config));
  for (final name in ['migrations', 'schema']) {
    Link(p.join(root.path, name)).createSync(p.join(serverRoot, name));
  }
  Directory(p.join(root.path, 'web')).createSync();
  Link(p.join(root.path, 'web', 'app')).createSync(bundle.absolute.path);
  final passwords =
      loadYaml(
            File(
              p.join(serverRoot, 'config', 'passwords.yaml'),
            ).readAsStringSync(),
          )
          as YamlMap;
  final apiPort = await _freePort();
  final log = File(p.join(root.path, 'server.log'));
  final process = await Process.start(
    '/bin/sh',
    [
      '-c',
      r'log=$1; shift; exec "$@" >"$log" 2>&1',
      'sh',
      log.path,
      Platform.resolvedExecutable,
      '--packages=${p.join(serverRoot, '..', '.dart_tool', 'package_config.json')}',
      p.join(serverRoot, 'bin', 'main.dart'),
      '--mode',
      'development',
      '--apply-migrations',
      '--process-role',
      'all',
    ],
    workingDirectory: root.path,
    environment:
        {
          ...op.environment,
          ...database.environment,
          'SERVERPOD_DATABASE_HOST': host,
          if (op.environment.containsKey('CORRELIA_INGEST_CONFIG') &&
              !op.environment.containsKey('CORRELIA_SECRET_KEY_FILE'))
            'CORRELIA_SECRET_KEY_FILE': database.secretKeyFile,
          'SERVERPOD_DATABASE_PASSWORD':
              '${(passwords['test'] as YamlMap)['database']}',
          'SERVERPOD_SERVICE_SECRET': testServiceSecret,
          'SERVERPOD_API_SERVER_PORT': '$apiPort',
          if (config.containsKey('insightsServer'))
            'SERVERPOD_INSIGHTS_SERVER_PORT': '${await _freePort()}',
          'CORRELIA_EXIT_ON_STDIN_CLOSE': '1',
        }..removeWhere(
          (key, value) => value.isEmpty || key == 'SERVERPOD_ALLOWED_ORIGINS',
        ),
  );
  unawaited(process.stdout.drain<void>());
  unawaited(process.stderr.drain<void>());
  var exited = false;
  unawaited(process.exitCode.then((_) => exited = true));
  addTearDown(() async {
    await process.stdin.close();
    await process.exitCode.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        return process.exitCode;
      },
    );
  });
  await until(
    () async {
      if (exited) fail('The server exited: ${log.readAsStringSync()}');
      return _answers200(Uri.parse('http://127.0.0.1:$apiPort/startupz'));
    },
    limit: const Duration(minutes: 3),
    describe: () async => log.readAsStringSync(),
  );
  return (origin: origin, apiPort: apiPort);
}

/// A loopback port nothing listens on once this returns.
Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

/// Signs [address] in on [origin]'s sign-in page in a new tab of [chrome]
/// with the code [code] reads, opens the incident list and waits until
/// its read answered; every API call the tab made once signed in
/// succeeded.
Future<void> _signInAndReadIncidents(
  Chrome chrome,
  String origin,
  String address,
  Future<String> Function() code,
) async {
  final tab = await chrome.tab('$origin/sign-in');
  await tab.waitFor(signInStep);
  await tab.type('Email address', address);
  await tab.press('Send me a code');
  await tab.waitFor('Code', exact: true);
  await tab.type('Code', await code());
  await tab.press('Sign in');
  await consoleAs(tab, address);
  // Before the sign-in the console's first who-am-I answers 401 by design.
  final signedIn = tab.requests.length;
  await tab.open('$origin/incidents');
  await consoleAs(tab, address);
  List<TabRequest> calls() => [
    for (final request in tab.requests.skip(signedIn))
      if (request.url.origin != origin) request,
  ];
  // The console reads alerts and incidents side by side; each call is
  // judged once it has an answer.
  await until(
    () =>
        calls().any(
          (r) =>
              r.endpoint == 'incidentConsole' &&
              r.method == 'POST' &&
              r.status == 200 &&
              r.finished,
        ) &&
        calls().every((r) => r.status != null || r.failure != null),
    describe: () async => '${tab.requests}',
  );
  final answered = calls();
  expect(answered, isNotEmpty);
  for (final call in answered) {
    expect(call.failure, isNull, reason: '$call');
    expect(call.status, inInclusiveRange(200, 299), reason: '$call');
  }
}

/// The next code [smtp] received for [address].
Future<String> _smtpCode(TestSmtpServer smtp, String address) async {
  String? code;
  await until(() {
    for (final mail in smtp.mails.reversed) {
      if (!mail.to.any((to) => to.contains(address))) continue;
      code = RegExp(r'sign-in code is (\d{6})').firstMatch(mail.text)?[1];
      if (code != null) return true;
    }
    return false;
  }, describe: () async => 'a code for $address');
  return code!;
}

void main() {
  tearDownAll(deleteConsoleBundle);

  group('a closed Chrome leaves no process in its folder', () {
    for (final killFirst in [false, true]) {
      test(
        killFirst ? 'after its browser process was killed' : 'closed',
        () async {
          final files = Directory.systemTemp.createTempSync('chrome-close-');
          addTearDown(() => files.deleteSync(recursive: true));
          final chrome = await Chrome.open(files);
          await chrome.tab('data:text/html,<p>open</p>');
          if (killFirst) {
            // As close() does when the browser does not answer.
            Process.killPid(chrome.browserPid, ProcessSignal.sigkill);
          }
          await chrome.close();
          expect(processesUsing(files), isEmpty);
        },
      );
    }
  });

  test(
    'MA10d another origin cannot set or clear the session',
    () => withOperatorProcess((p) async {
      final site = await Site.start(p);
      final chrome = await openChrome(site);
      final viewer = await seedPerson(site.pg, 'viewer');
      const otherAddress = 'ma10d-other@example.test';
      const code = '604127';
      await seedInvitedWithCode(site.pg, otherAddress, code);
      final home = await openAs(site, chrome, viewer);
      await consoleAs(home, viewer.email);
      final cookie = await site.cookie(chrome);
      final used = await lastUse(site.pg, viewer.sessionId);
      final sessions = await countRows(site.pg, 'person_session');
      final api = site.proxiedApi;
      final page = await _foreignPage('''
        window.results = Promise.allSettled([
          fetch("${api}signIn/enterCode", {
            method: "POST", credentials: "include",
            headers: {"content-type": "application/json"},
            body: JSON.stringify({address: "$otherAddress", code: "$code"}),
          }),
          fetch("${api}signIn/signOut", {
            method: "POST", credentials: "include",
            headers: {"content-type": "application/json"},
            body: JSON.stringify({handle: "${viewer.handle}"}),
          }),
        ]).then((all) => all.map((r) => r.status));
      ''');
      addTearDown(() => page.close(force: true));
      final before = site.proxy.requests.length;

      final other = await chrome.tab('http://localhost:${page.port}/');
      await until(
        () async =>
            await other.evaluate(
              'window.results ? window.results.then(() => true) : false',
            ) ==
            true,
      );
      final outcomes = await other.evaluate('window.results');
      expect(outcomes, ['rejected', 'rejected']);

      final seen = site.proxy.requests.skip(before).toList();
      expect(seen, hasLength(2));
      for (final request in seen) {
        expect(request.method, 'OPTIONS');
      }
      final preflights = [
        for (final request in other.requests)
          if (request.method == 'OPTIONS') request,
      ];
      for (final preflight in preflights) {
        expect(preflight.status, 200);
        expect(
          preflight.responseHeaders.keys,
          isNot(contains('access-control-allow-origin')),
        );
      }
      expect(await lastUse(site.pg, viewer.sessionId), used);
      expect(await countRows(site.pg, 'person_session'), sessions);
      expect(await site.sessionState(viewer.sessionId), 'live');
      expect(await site.cookie(chrome), cookie);
    }),
  );

  group("MA10j the console's API address follows the origin's host", () {
    test(
      'the origin moves to 127.0.0.1',
      () => withOperatorProcess((p) async {
        final site = await Site.start(p);
        final viewer = await seedAccount(site.pg, 'viewer');
        await site.alert('ma10j-listed');
        final moved = await site.restart(
          wait: false,
          overrides: {
            'SERVERPOD_ALLOWED_ORIGINS': 'http://127.0.0.1:{webPort}',
            'SERVERPOD_API_SERVER_PUBLIC_HOST': '127.0.0.1',
          },
        );
        final origin = 'http://127.0.0.1:${moved.webPort}';
        await moved.waitForOutput(RegExp('Not ready: allowedOrigins'));
        final reset = await runAccessCommand(p, [
          'end-all-sessions',
          '--accept-new-console-origin',
        ], origin: origin);
        expect(reset.exitCode, 0, reason: '${reset.stderr}');
        await moved.waitUntilReady();

        expect(await _config('127.0.0.1', moved.webPort), {
          'apiUrl': 'http://127.0.0.1:${moved.apiPort}/',
        });
        final chrome = await openChrome(site);
        final tab = await chrome.tab();
        await _signInAt(site, tab, origin, viewer.email);
        // A sign-in lands on the incidents; the alert shows in the alert list.
        await tab.open('$origin/alerts');
        await tab.waitFor('ma10j-listed');
        await streamsOpen(tab);

        final cookies = await chrome.cookies();
        final session = cookies.singleWhere(
          (c) => c['name'] == sessionCookieName(),
        );
        expect(session['domain'], '127.0.0.1');
        final later = [
          for (final request in tab.requests)
            if (request.url.port == moved.apiPort &&
                request.endpoint == 'alertConsole' &&
                request.method != 'OPTIONS')
              request,
        ];
        expect(later, isNotEmpty);
        // Chrome reports the headers it sent shortly after the request.
        await until(() => later.every((r) => r.sentHeaders.isNotEmpty));
        for (final request in later) {
          expect(request.url.host, '127.0.0.1');
          expect(request.status, 200);
          expect(request.sentHeaders['cookie'], contains(session['value']));
        }
        expect(tab.openSockets.single.url.host, '127.0.0.1');
      }),
    );

    test(
      'apiServer.publicHost stays localhost',
      () => withOperatorProcess((p) async {
        final api = await p.startAccess(
          wait: false,
          overrides: {
            'SERVERPOD_ALLOWED_ORIGINS': 'http://127.0.0.1:{webPort}',
            'SERVERPOD_API_SERVER_PUBLIC_HOST': 'localhost',
          },
        );
        expect(await api.exitCode.timeout(const Duration(minutes: 2)), 1);
        expect(api.output, contains('console_api_host'));
        expect(api.output, isNot(contains('Ready to serve')));
      }),
    );
  });

  group('MA10k an IPv6 console origin', () {
    test(
      'the origin and listeners on ::1',
      () => withOperatorProcess((p) async {
        final site = await Site.start(
          p,
          overrides: {
            'SERVERPOD_ALLOWED_ORIGINS': 'http://[::1]:{webPort}',
            'SERVERPOD_API_SERVER_PUBLIC_HOST': '[::1]',
            'CORRELIA_TEST_LISTEN_ADDRESSES': jsonEncode({
              'apiServer': '::1',
              'webServer': '::1',
            }),
          },
        );
        final origin = 'http://[::1]:${site.api.webPort}';
        expect(await _config('[::1]', site.api.webPort), {
          'apiUrl': 'http://[::1]:${site.api.apiPort}/',
        });
        final viewer = await seedAccount(site.pg, 'viewer');
        await site.alert('ma10k-listed', host: '[::1]');
        final chrome = await openChrome(site);
        final tab = await chrome.tab();
        await _signInAt(site, tab, origin, viewer.email);
        final navigated = tab.requests.length;
        await tab.open('$origin/incidents');
        await consoleAs(tab, viewer.email);
        // The incident list loaded over IPv6 after this navigation: a
        // complete, successful snapshot POST to the API on ::1.
        await until(
          () => tab.requests
              .skip(navigated)
              .any(
                (r) =>
                    r.endpoint == 'incidentConsole' &&
                    r.method == 'POST' &&
                    r.url.host == '::1' &&
                    r.url.port == site.api.apiPort &&
                    r.status == 200 &&
                    r.failure == null &&
                    r.finished,
              ),
          describe: () async => '${tab.requests.skip(navigated)}',
        );
        for (final request in tab.requests) {
          if (request.url.port == site.api.apiPort) {
            expect(request.url.host, '::1');
          }
        }
      }),
    );

    for (final (name, overrides) in [
      (
        'the listeners keep the wildcard address',
        {
          'SERVERPOD_ALLOWED_ORIGINS': 'http://[::1]:{webPort}',
          'SERVERPOD_API_SERVER_PUBLIC_HOST': '[::1]',
        },
      ),
      (
        'a 127.0.0.1 origin with the listeners on ::1',
        {
          'SERVERPOD_ALLOWED_ORIGINS': 'http://127.0.0.1:{webPort}',
          'SERVERPOD_API_SERVER_PUBLIC_HOST': '127.0.0.1',
          'CORRELIA_TEST_LISTEN_ADDRESSES': jsonEncode({
            'apiServer': '::1',
            'webServer': '::1',
          }),
        },
      ),
    ]) {
      test(
        name,
        () => withOperatorProcess((p) async {
          final api = await p.startAccess(wait: false, overrides: overrides);
          expect(await api.exitCode.timeout(const Duration(minutes: 2)), 1);
          expect(api.output, contains('console_origin_bind'));
          expect(api.output, isNot(contains('Ready to serve')));
          final pg = await p.connect();
          expect(await countRows(pg, 'access_key_check'), 0);
        }),
      );
    }
  });
  group('MA10h each shipped origin list works', () {
    for (final (name, shipped) in [
      ('native', 'config/development.yaml'),
      ('bundle', '../tool/evaluation/development.yaml'),
    ]) {
      test(
        name,
        () => withOperatorProcess((op) async {
          final smtp = await TestSmtpServer.start();
          addTearDown(smtp.close);
          final server = await _shippedConfigServer(
            op,
            shipped,
            smtp,
            await consoleBundle(),
          );
          final config = await _config(
            Uri.parse(server.origin).host,
            Uri.parse(server.origin).port,
          );
          expect(
            config['apiUrl'],
            'http://${Uri.parse(server.origin).host}:${server.apiPort}/',
          );
          final person = await seedAccount(await op.connect(), 'viewer');
          final files = Directory.systemTemp.createTempSync('ma10h-chrome-');
          addTearDown(() => files.deleteSync(recursive: true));
          final chrome = await Chrome.open(files);
          addTearDown(chrome.close);
          await _signInAndReadIncidents(
            chrome,
            server.origin,
            person.email,
            () => _smtpCode(smtp, person.email),
          );
        }),
      );
    }

    test('demo', () async {
      final serverRoot = Directory.current.absolute;
      final checkout = createPrivateTree();
      final run = await DemoRun.reserve(
        checkout,
        helper: File(p.join(serverRoot.path, 'tool', 'demo', 'demo_os.py')),
      );
      addTearDown(() async {
        await run.release();
        checkout.deleteSync(recursive: true);
      });
      final sink = await DemoMailSink.start();
      addTearDown(sink.close);
      final server = DemoServer(run, serverRoot)..mailSink = sink;
      final ready = await server.startReady(
        'ma10h',
        ProcessRole.api,
        consoleDirectory: await consoleBundle(),
        checkMode: true,
      );
      addTearDown(ready.stop);
      await server.claimFirstAdmin(ready);
      const person = 'ma10h@demo.invalid';
      await ready.rpc.people.invite(person, 'viewer');
      final files = Directory(p.join(checkout.path, 'chrome'))..createSync();
      final chrome = await Chrome.open(files);
      addTearDown(chrome.close);
      final before = sink.mails.length;
      await _signInAndReadIncidents(
        chrome,
        server.consoleOrigin,
        person,
        () => sink.codeFor(person, after: before),
      );
    });
  });
}
