@Timeout(Duration(minutes: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../../../test/support/sign_in_seed.dart';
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

void main() {
  tearDownAll(deleteConsoleBundle);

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
        await tab.open('$origin/incidents');
        await consoleAs(tab, viewer.email);
        final reads = [
          for (final request in tab.requests)
            if (request.endpoint == 'incidentConsole') request,
        ];
        await until(
          () =>
              reads.isNotEmpty ||
              tab.requests.any(
                (r) => r.endpoint == 'incidentConsole' && r.status == 200,
              ),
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
}
