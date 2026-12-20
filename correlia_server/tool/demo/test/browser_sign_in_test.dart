@Timeout(Duration(minutes: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:path/path.dart' as p;
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../private_database.dart';
import '../private_server.dart';
import '../run_directory.dart';
import 'browser/site.dart';

/// A free loopback port.
Future<int> _port() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final number = socket.port;
  await socket.close();
  return number;
}

/// The demo's own server, with its own database and secret, serving the
/// console on [webPort]; stopped and released at teardown.
Future<({DemoServerSession server, DemoRun run})> _demoOn(int webPort) async {
  final serverRoot = Directory.current.absolute;
  final checkout = Directory.systemTemp.createTempSync('si19k-demo-');
  final run = await DemoRun.reserve(
    checkout,
    helper: File(p.join(serverRoot.path, 'tool', 'demo', 'demo_os.py')),
  );
  addTearDown(() async {
    await run.release();
    checkout.deleteSync(recursive: true);
  });
  final server = await DemoServer(run, serverRoot).startReady(
    'si19k',
    ProcessRole.api,
    consoleDirectory: await consoleBundle(),
    checkMode: true,
    // ignore: invalid_use_of_visible_for_testing_member
    pickPortsForTest: () async =>
        (api: await _port(), web: webPort, insights: await _port()),
  );
  addTearDown(server.stop);
  return (server: server, run: run);
}

/// The handle of [personId]'s newest live session, as the console sends it.
Future<String> _handleOf(Site site, int personId) async {
  final rows = await site.pg.execute(
    Sql.named(
      'SELECT handle FROM person_session WHERE "personId"=@id '
      'AND "endedAt" IS NULL ORDER BY id DESC LIMIT 1',
    ),
    parameters: {'id': personId},
  );
  return base64Url.encode(rows.single[0]! as List<int>).replaceAll('=', '');
}

/// The stream opens [tab] sent on its open connections that name [handle].
int _streamsUnder(ChromeTab tab, String handle) => [
  for (final socket in tab.openSockets)
    for (final open in socket.messages('omsc', sent: true))
      if (jsonEncode(open).contains(handle)) open,
].length;

void main() {
  tearDownAll(deleteConsoleBundle);

  test(
    'SI18f two tabs, one stream connection and an account switch',
    () => withOperatorProcess((p) async {
      final site = await Site.start(p);
      final chrome = await openChrome(site);
      final w = await seedAccount(site.pg, 'admin');
      final v = await seedAccount(site.pg, 'viewer');
      await site.alert('si18f-listed');
      final b = await site.open(chrome, '/sign-in');
      await site.askCode(b, w.email);
      final a = await site.open(chrome, '/sign-in');
      await site.signIn(a, v.email);
      await consoleAs(a, v.email);
      // A sign-in lands on the incidents; the alert shows in the alert list.
      await a.open(site.page('/alerts'));
      await a.waitFor('si18f-listed');
      await streamsOpen(a);
      final vSockets = [...a.openSockets];
      await b.frames();
      expect(await b.shows('Code', exact: true), isTrue);
      expect(await b.shows(v.email), isFalse);

      await site.enterCode(b, await site.codeFor(w.email));
      await consoleAs(b, w.email);
      final wHandle = await _handleOf(site, w.personId);
      await until(
        () => _streamsUnder(a, wHandle) >= 2,
        describe: () async => 'tab A streams under W',
      );
      // The old connection closes once the new one carries W's streams.
      await until(
        () => vSockets.every((s) => s.closed),
        describe: () async =>
            'old connections closed: ${[for (final s in vSockets) '${s.url} closed=${s.closed}']}; '
            'open: ${[for (final s in a.openSockets) '${s.url} ${s.frames.length}']}',
      );
      expect(a.openSockets.toSet().intersection(vSockets.toSet()), isEmpty);
      await site.alert('si18f-wake');

      await a.waitFor('si18f-wake');
      await consoleAs(a, w.email);
      final received = [
        for (final socket in a.openSockets) ...socket.messages('msm'),
      ];
      expect(received, isNotEmpty);
      for (var i = 0; i < 5; i++) {
        await a.frames();
        expect(await a.shows(v.email), isFalse);
      }
    }),
  );

  test(
    'SI29c a restart on another port while a sign-out is pending',
    () => withOperatorProcess((p) async {
      final site = await Site.start(p);
      final chrome = await openChrome(site);
      final viewer = await seedPerson(site.pg, 'viewer');
      final other = await seedPerson(site.pg, 'viewer');
      final old = await openAs(site, chrome, viewer);
      final held = site.proxy.arm(
        (r) => r.endpoint == 'signIn',
        ProxyAction.hold,
      );
      await old.press('Sign out');
      await until(() => held.taken.isNotEmpty);
      expect(
        (await old.storage()).keys,
        contains('pendingSignOut:${viewer.handle}'),
      );
      await old.destroy();
      final used = await lastUse(site.pg, viewer.sessionId);
      final events = await countRows(site.pg, 'access_event');

      final restarted = await site.restart(wait: false);
      await restarted.waitForOutput(RegExp('Not ready: allowedOrigins'));
      expect(await restarted.statusOf('/readyz'), isNot(200));
      final before = site.proxy.requests.length;
      final tab = await site.open(chrome, '/alerts');
      await until(
        () => tab
            .apiCalls(site.proxy.port)
            .any((r) => r.status != null || r.failure != null),
      );
      await tab.frames();
      expect(listReads(tab.requests).where((r) => r.status == 200), isEmpty);
      expect(await tab.shows(viewer.email), isFalse);
      expect(await lastUse(site.pg, viewer.sessionId), used);
      expect(held.taken.single.forwarded, isFalse);

      final reset = await runAccessCommand(p, [
        'end-all-sessions',
        '--accept-new-console-origin',
      ], origin: site.origin);
      expect(reset.exitCode, 0, reason: '${reset.stderr}');
      expect(await site.sessionState(viewer.sessionId), startsWith('ended'));
      expect(await site.sessionState(other.sessionId), startsWith('ended'));
      expect(await countRows(site.pg, 'sign_in_code'), 0);
      final recorded = await site.pg.execute(
        'SELECT "consoleOrigin" FROM access_key_check',
      );
      expect(recorded.single[0], site.origin);
      expect(await countRows(site.pg, 'access_event'), events + 1);
      await restarted.waitForOutput(RegExp('Key check matches'));
      await restarted.waitUntilReady();

      await tab.waitFor(signInStep);
      expect(await tab.shows(viewer.email), isFalse);
      expect(
        site.proxy.requests
            .skip(before)
            .where((r) => r.endpoint == 'alertConsole' && r.answered),
        isEmpty,
      );
    }),
  );

  group('SI19k another installation on the same origin', () {
    for (final variant in ['held', 'destination changed', 'control']) {
      test(
        variant,
        () => withOperatorProcess((p) async {
          final site = await Site.start(p);
          final chrome = await openChrome(site);
          final viewer = await seedPerson(site.pg, 'viewer');
          final installation = await installationIdOf(site.pg);
          final key = 'pendingSignOut:${viewer.handle}';
          final page = await openAs(site, chrome, viewer);
          final held = site.proxy.arm(
            (r) => r.endpoint == 'signIn',
            ProxyAction.hold,
          );
          await page.press('Sign out');
          await until(() => held.taken.isNotEmpty);
          expect((await page.storage())[key], contains(installation));
          if (variant == 'control') {
            // The retry reaches A: it ends S at once.
            held.taken.single.release!();
            await until(
              () async =>
                  await site.sessionState(viewer.sessionId) ==
                  'ended:signed out',
            );
            await until(
              () async => !(await page.storage()).containsKey(key),
            );
            return;
          }
          await page.destroy();

          // A stops; the demo serves A's origin with its own database.
          final webPort = site.api.webPort;
          final oldApi = site.api.apiPort;
          await site.api.stop();
          final demo = await _demoOn(webPort);
          final before = site.proxy.requests.length;
          ProxyRule? retry;
          if (variant == 'destination changed') {
            // The page loads while the proxy still points at A's old API;
            // the retry's preflight is held and then, with the retry, sent
            // to the demo.
            site.proxy.target = oldApi;
            retry = site.proxy.arm(
              (r) => r.endpoint == 'signIn' && r.isPreflight,
              ProxyAction.hold,
              preflights: true,
            );
          } else {
            site.proxy.target = demo.server.api.port;
          }
          final tab = await site.open(chrome, '/alerts');
          if (retry != null) {
            await until(() => retry!.taken.isNotEmpty);
            site.proxy.target = demo.server.api.port;
            retry.taken.single.release!();
          }
          await tab.waitFor(signInStep);
          await tab.waitFor('Sign-out is not confirmed yet');
          final answered = [
            for (final request in tab.requests)
              if (request.endpoint == 'signIn' &&
                  request.method == 'POST' &&
                  request.status != null)
                request,
          ];
          expect(answered, isNotEmpty);
          for (final request in answered) {
            expect(request.body, contains(installation));
            expect(request.responseHeaders.keys, isNot(contains('set-cookie')));
          }
          expect((await tab.storage())[key], contains(installation));
          expect(await site.sessionState(viewer.sessionId), 'live');
          expect((await demoAccessState(demo.run, demo.server)).live, 0);
          expect(
            site.proxy.requests
                .skip(before)
                .where(
                  (r) =>
                      (r.endpoint == 'alertConsole' ||
                          r.endpoint == 'incidentConsole') &&
                      r.answered,
                ),
            isEmpty,
          );
          expect(held.taken.single.forwarded, isFalse);

          // The demo stops and A serves again: the next retry ends S.
          await demo.server.stop();
          await site.restart();
          final again = await site.open(chrome, '/alerts');
          await until(
            () async =>
                await site.sessionState(viewer.sessionId) == 'ended:signed out',
          );
          await until(() async => !(await again.storage()).containsKey(key));
          await again.waitFor(signInStep);
          for (final opened in [tab, again]) {
            expect(
              listReads(
                opened.requests,
              ).where((r) => r.method == 'POST' && r.status == 200),
              isEmpty,
            );
          }
        }),
      );
    }
  });

  test(
    'CS6b a token from the command',
    () => withOperatorProcess((p) async {
      final site = await Site.start(p);
      // The test config turns token printing off, as the bundle does: the
      // log names the command and holds no token.
      expect(site.api.fullLog, contains('Run `access first-admin-token`'));
      final token = await firstAdminToken(site);
      expect(site.api.fullLog, isNot(contains(token)));
      final chrome = await openChrome(site);
      const address = 'cs6b-admin@example.test';
      final tab = await site.open(chrome, '/first-admin');
      for (final text in [
        'Create the first admin',
        'wrote a token to the server log',
        'Token from the server log',
        'Your email address',
        'Send me a code',
        'Is there an admin already?',
        'Sign in',
      ]) {
        await tab.waitFor(text);
      }
      await tab.type('Token from the server log', token);
      await tab.type('Your email address', address);
      await tab.press('Send me a code');
      final code = await site.codeFor(address);
      for (final text in [
        'Enter the code',
        'It works for 10 minutes',
        'you become the admin and the token stops working',
        'Create the admin',
        'Use another address',
        'The token still works',
      ]) {
        await tab.waitFor(text);
      }
      await tab.type('Code', code);
      await tab.press('Create the admin');
      await consoleAs(tab, address);
      await tab.waitFor('Incidents');
      await tab.waitFor('Sign out');
    }),
  );

  test(
    'SI27c where typed secrets may live and when they go',
    () => withOperatorProcess((p) async {
      final site = await Site.start(p);
      final chrome = await openChrome(site);
      final token = await firstAdminToken(site);
      const wrongToken = 'not-the-token-SI27c-0123456789';
      const address = 'si27c-admin@example.test';
      final tab = await site.open(chrome, '/first-admin');
      const tokenField = 'Token from the server log';

      await tab.type(tokenField, wrongToken);
      await tab.type('Your email address', address);
      await tab.press('Send me a code');
      await tab.waitFor('This token is wrong');
      expect(await tab.valueOf(tokenField), isEmpty);

      await tab.type(tokenField, token);
      await tab.type('Your email address', address);
      await tab.press('Send me a code');
      final code = await site.codeFor(address);
      await tab.type('Code', '000000');
      await tab.press('Create the admin');
      await tab.waitFor('This code is wrong');
      expect(await tab.valueOf('Code'), isEmpty);

      await tab.reload();
      await tab.waitFor(tokenField);
      expect(await tab.valueOf(tokenField), isEmpty);
      await tab.type(tokenField, token);
      await tab.open(site.page('/sign-in'));
      await tab.waitFor(signInStep);
      await tab.back();
      await tab.waitFor(tokenField);
      expect(await tab.valueOf(tokenField), isEmpty);

      // The server takes one claim request a minute; the earlier claim is
      // made a minute old instead of waiting for it.
      await site.pg.execute(
        'UPDATE first_admin SET "claimLastAt" = '
        '"claimLastAt" - make_interval(secs => 61) WHERE slot = 1',
      );
      await tab.type(tokenField, token);
      await tab.type('Your email address', address);
      await tab.press('Send me a code');
      final second = await site.codeFor(address);
      await tab.type('Code', second);
      await tab.press('Create the admin');
      await consoleAs(tab, address);

      await holdsNoSecret(
        tab,
        [token, wrongToken, code, second],
        submission: (r) => r.endpoint == 'firstAdmin',
      );
      for (final request in tab.requests) {
        if (request.endpoint != 'firstAdmin') continue;
        final body = request.body ?? '';
        final carries = [
          for (final secret in [token, wrongToken, code, second])
            if (body.contains(secret)) secret,
        ];
        expect(
          carries.length,
          lessThanOrEqualTo(2),
          reason: 'one submission carries its own token and code only',
        );
      }
    }),
  );
}
