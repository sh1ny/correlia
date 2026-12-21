@Timeout(Duration(minutes: 20))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:correlia_tool/correlia_tool.dart' show createPrivateTree;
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
  final checkout = createPrivateTree();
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

/// One method stream of a tab: its connection and Serverpod's stream id.
typedef _Stream = ({TabSocket socket, String cid});

/// The live streams [tab] opened under [handle]: an open on an open
/// connection that names it, answered `success` for its own stream id,
/// with no close or stream exception for that id since.
List<_Stream> _liveStreamsUnder(ChromeTab tab, String handle) => [
  for (final socket in tab.openSockets)
    for (final open in socket.messages('omsc', sent: true))
      if (open['data'] case {'cid': final String cid}
          when jsonEncode(open).contains(handle) &&
              _ofStream(socket.messages('omsr', sent: false), cid).any(
                (answer) => answer['res'] == 'success',
              ) &&
              _ofStream([
                ...socket.messages('cmsc'),
                ...socket.messages('msse', sent: false),
              ], cid).isEmpty)
        (socket: socket, cid: cid),
];

/// The data of each of [messages] that belongs to stream [cid].
List<Map<String, Object?>> _ofStream(
  List<Map<String, Object?>> messages,
  String cid,
) => [
  for (final message in messages)
    if (message['data'] case final Map<String, Object?> data
        when data['cid'] == cid)
      data,
];

/// How many messages [stream] has received.
int _received(_Stream stream) =>
    _ofStream(stream.socket.messages('msm', sent: false), stream.cid).length;

/// The config fetches [tab] made, in order.
List<TabRequest> _configFetches(ChromeTab tab) => [
  for (final request in tab.requests)
    if (request.url.path.endsWith('/config.json')) request,
];

/// How long the page waits for a config fetch before giving it up.
const _configAbort = Duration(seconds: 5);

/// A bound above the longest gap between two sign-out attempts of one key:
/// its 60-second backoff, the 15-second send abort and the 5-second config
/// abort. A wait for the page's next attempt uses it, because how many
/// attempts failed while A restarted, and so the backoff, depends on how
/// long the restart took.
const _nextAttempt = Duration(minutes: 3);

/// The service secret of the second installation in the further runs.
const _otherSecret = 'si19k-other-install-service-secret-0123456789';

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
        () => _liveStreamsUnder(a, wHandle).length >= 2,
        describe: () async => 'tab A live streams under W',
      );
      final wStreams = _liveStreamsUnder(a, wHandle);
      // The old connection closes once the new one carries W's streams.
      await until(
        () => vSockets.every((s) => s.closed),
        describe: () async =>
            'old connections closed: ${[for (final s in vSockets) '${s.url} closed=${s.closed}']}; '
            'open: ${[for (final s in a.openSockets) '${s.url} ${s.frames.length}']}',
      );
      expect(a.openSockets.toSet().intersection(vSockets.toSet()), isEmpty);
      final before = [for (final stream in wStreams) _received(stream)];
      await site.alert('si18f-wake');

      await a.waitFor('si18f-wake');
      await consoleAs(a, w.email);
      // The wake-up came on one of W's own streams, not only through a
      // safety pull, and both streams are still live.
      await until(
        () => [
          for (final (i, stream) in wStreams.indexed)
            _received(stream) - before[i],
        ].any((count) => count > 0),
        describe: () async => 'a wake-up on a stream under W',
      );
      expect(
        {for (final s in _liveStreamsUnder(a, wHandle)) s.cid},
        containsAll({for (final s in wStreams) s.cid}),
      );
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

      // The only api process restarts configured with another console
      // origin, on that origin's port.
      final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final moved = free.port;
      await free.close();
      final restarted = await site.restart(
        wait: false,
        overrides: {
          'SERVERPOD_WEB_SERVER_PORT': '$moved',
          'SERVERPOD_ALLOWED_ORIGINS': 'http://localhost:$moved',
        },
      );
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

  group('SI19k further runs: A returns on another API port', () {
    for (final variant in [
      'the old port refuses',
      'the old port answers otherInstallation',
      'the old port answers 503',
      'the first config refetch stalls',
    ]) {
      test(
        variant,
        () => withOperatorProcess(
          (p) => withOperatorProcess((other) async {
            final site = await Site.start(p);
            final chrome = await openChrome(site);
            final viewer = await seedPerson(site.pg, 'viewer');
            final installation = await installationIdOf(site.pg);
            final key = 'pendingSignOut:${viewer.handle}';
            final page = await openAs(site, chrome, viewer);
            // Another installation, B, will hold the old port; it accepts
            // A's console origin and serves no console of its own. It
            // starts first, so the held sign-out is released to it before
            // the page gives the request up.
            final b = switch (variant) {
              'the old port answers otherInstallation' ||
              'the old port answers 503' => await other.startAccess(
                webServer: false,
                overrides: {
                  'SERVERPOD_SERVICE_SECRET': _otherSecret,
                  'SERVERPOD_ALLOWED_ORIGINS': site.origin,
                },
              ),
              _ => null,
            };
            if (variant == 'the old port answers 503') {
              final pg = await other.connect();
              await pg.execute(
                Sql.named('UPDATE access_key_check SET "checkHmac" = @v'),
                parameters: {'v': Uint8List.fromList(List.filled(32, 7))},
              );
            }
            final held = site.proxy.arm(
              (r) => r.endpoint == 'signIn',
              ProxyAction.hold,
            );
            await page.press('Sign out');
            await until(() => held.taken.isNotEmpty);
            await page.waitFor(signInStep);

            // A stops and returns with the same console origin on a new
            // API port; the page's old one, the proxy, is held.
            await site.api.stop();
            final api = await site.restart();
            final newApi = 'http://localhost:${api.apiPort}/';
            await page.pointApiAt(newApi);
            expect((await page.storage())[key], contains(installation));

            final configsBefore = _configFetches(page).length;
            final stalls = variant == 'the first config refetch stalls';
            if (stalls) page.holdConfigFetches = 1;
            if (variant
                case 'the old port refuses' ||
                    'the first config refetch stalls') {
              await site.proxy.close();
            } else {
              site.proxy.target = b!.apiPort;
              held.taken.single.release!();
              final expected = variant == 'the old port answers 503'
                  ? 503
                  : 200;
              // The held sign-out POST itself, not its preflight, gets B's
              // answer.
              bool isAnswer(TabRequest r) =>
                  r.endpoint == 'signIn' &&
                  r.method == 'POST' &&
                  r.url.path.endsWith('/signOut') &&
                  r.url.port == site.proxy.port &&
                  r.status == expected &&
                  r.finished;
              await until(
                () => page.requests.any(isAnswer),
                describe: () async => [
                  for (final r in page.requests)
                    if (r.endpoint == 'signIn')
                      '${r.method} ${r.url.path} :${r.url.port} '
                          '${r.status} ${r.failure}',
                ].join('; '),
              );
              if (expected == 200) {
                final answer = page.requests.lastWhere(isAnswer);
                expect(
                  answer.responseHeaders.keys,
                  isNot(contains('set-cookie')),
                );
                expect(
                  await page.responseBody(answer),
                  contains('otherInstallation'),
                );
              }
              expect((await page.storage())[key], contains(installation));
              expect(await site.sessionState(viewer.sessionId), 'live');
            }

            if (stalls) {
              // The first refetch never finishes: the page gives it up
              // after 5 seconds and keeps the key and the old address.
              final stalled = Stopwatch()..start();
              await until(
                () => page.heldConfigFetches.isNotEmpty,
                limit: _nextAttempt,
              );
              await until(
                () => _configFetches(
                  page,
                ).skip(configsBefore).any((r) => r.failure != null),
              );
              expect(stalled.elapsed, greaterThanOrEqualTo(_configAbort));
              expect((await page.storage())[key], contains(installation));
              expect(await site.sessionState(viewer.sessionId), 'live');
            }

            // The page fetches the config again, finds A's new address
            // and sends the sign-out there with A's installation id.
            await until(
              () async =>
                  await site.sessionState(viewer.sessionId) ==
                  'ended:signed out',
              limit: _nextAttempt,
            );
            await until(
              () async => !(await page.storage()).containsKey(key),
            );
            final sent = page.requests.where(
              (r) =>
                  r.endpoint == 'signIn' &&
                  r.method == 'POST' &&
                  r.url.port == api.apiPort,
            );
            expect(sent, isNotEmpty);
            for (final request in sent) {
              expect(request.body, contains(installation));
            }
            expect(
              _configFetches(page).length,
              greaterThan(configsBefore),
              reason: 'the address was fetched again',
            );

            if (stalls) {
              // The stalled fetch finishes late with the old address; the
              // page keeps the new one: its next call reaches A.
              await page.answerHeldConfig(
                page.heldConfigFetches.single,
                site.proxiedApi,
              );
              await page.waitFor(signInStep);
              await page.type('Email address', viewer.email);
              await page.press('Send me a code');
              await site.codeFor(viewer.email);
            }
          }),
        ),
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
        'from the server log or the first-admin token command',
        'First-admin token',
        'Your email address',
        'Send me a code',
        'Is there an admin already?',
        'Sign in',
      ]) {
        await tab.waitFor(text);
      }
      await tab.type('First-admin token', token);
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
      const tokenField = 'First-admin token';

      await tab.type(tokenField, wrongToken);
      await tab.type('Your email address', address);
      await tab.press('Send me a code');
      await tab.waitFor('This token is wrong');
      expect(await tab.valueOf(tokenField), isEmpty);

      await tab.type(tokenField, token);
      await tab.type('Your email address', address);
      late final String code;
      final submitted = [
        ...await submission(
          tab,
          '/firstAdmin/requestCode',
          {
            'token': token,
          },
          () async {
            await tab.press('Send me a code');
            code = await site.codeFor(address);
          },
        ),
      ];
      await tab.type('Code', '000000');
      submitted.addAll(
        await submission(
          tab,
          '/firstAdmin/enterCode',
          {
            'token': token,
          },
          () async {
            await tab.press('Create the admin');
            await tab.waitFor('This code is wrong');
          },
        ),
      );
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
      late final String second;
      submitted.addAll(
        await submission(
          tab,
          '/firstAdmin/requestCode',
          {
            'token': token,
          },
          () async {
            await tab.press('Send me a code');
            second = await site.codeFor(address);
          },
        ),
      );
      await tab.type('Code', second);
      submitted.addAll(
        await submission(
          tab,
          '/firstAdmin/enterCode',
          {'token': token, 'code': second},
          () async {
            await tab.press('Create the admin');
            await consoleAs(tab, address);
          },
        ),
      );

      await holdsNoSecret(
        tab,
        [token, wrongToken, code, second],
        allowed: submitted,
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
