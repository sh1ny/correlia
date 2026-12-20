@Timeout(Duration(minutes: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:postgres/postgres.dart' show Sql;
import 'package:test/test.dart';

import 'browser/site.dart';

/// Tab B's list reads among the proxy's requests are not told apart from
/// tab A's, so the tests that hold one tab's read look at the tab's own
/// network record for the order.
bool _isListRead(ProxiedRequest request) =>
    !request.isPreflight &&
    (request.endpoint == 'alertConsole' ||
        request.endpoint == 'incidentConsole');

bool _isListCall(String method, Uri url) =>
    method == 'POST' &&
    switch (url.pathSegments.firstOrNull) {
      'alertConsole' || 'incidentConsole' => true,
      _ => false,
    };

bool _isSignOut(ProxiedRequest request) =>
    !request.isPreflight &&
    (request.path.endsWith('/signIn/signOut') ||
        (request.endpoint == 'signIn' && request.body.contains('"signOut"')));

bool _isEnterCode(ProxiedRequest request) =>
    !request.isPreflight &&
    (request.path.endsWith('/enterCode') ||
        request.body.contains('"enterCode"'));

bool _isWhoAmI(ProxiedRequest request) =>
    !request.isPreflight && request.endpoint == 'me';

/// Checks that Tab reaches every field, button and link of [tab] in
/// reading order. Tab wraps around the page, so the cycle it walks is
/// compared from the first control on.
Future<void> _checkTabOrder(ChromeTab tab) async {
  final controls = await _controls(tab);
  final cycle = <String>[];
  for (var i = 0; i < 20; i++) {
    await tab.key('Tab');
    final name = await tab.focused();
    if (cycle.contains(name)) break;
    cycle.add(name);
  }
  final start = cycle.indexOf(controls.first);
  expect(start, isNonNegative, reason: 'Tab never reached ${controls.first}');
  expect([...cycle.skip(start), ...cycle.take(start)], controls);
}

/// The names of every field, button and link, in reading order: top to
/// bottom, then left to right. Chrome's accessibility tree does not list
/// its nodes in page order.
Future<List<String>> _controls(ChromeTab tab) async {
  final placed = <({num top, num left, String name})>[];
  for (final node in await tab.nodes()) {
    if (!const {'textbox', 'button', 'link'}.contains(node.role)) continue;
    final box = await tab.send('DOM.getBoxModel', {
      'backendNodeId': node.backend,
    });
    final quad = ((box['model']! as CdpMessage)['border']! as List<Object?>)
        .cast<num>();
    placed.add((top: quad[1], left: quad[0], name: node.name));
  }
  placed.sort(
    (a, b) => (a.top - b.top).abs() > 4
        ? a.top.compareTo(b.top)
        : a.left.compareTo(b.left),
  );
  return [for (final control in placed) control.name];
}

/// Checks that no control of [tab] reaches past the viewport's sides.
Future<void> _fitsWidth(ChromeTab tab) async {
  final width = (await tab.evaluate('window.innerWidth'))! as num;
  final scroll =
      (await tab.evaluate('document.scrollingElement.scrollWidth'))! as num;
  expect(scroll, lessThanOrEqualTo(width));
  for (final node in await tab.nodes()) {
    if (node.backend == null || node.name.isEmpty) continue;
    if (!const {'textbox', 'button', 'link', 'heading'}.contains(node.role)) {
      continue;
    }
    final CdpMessage box;
    try {
      box = await tab.send('DOM.getBoxModel', {'backendNodeId': node.backend});
    } on StateError {
      continue;
    }
    final quad = ((box['model']! as CdpMessage)['border']! as List<Object?>)
        .cast<num>();
    expect(quad[0], greaterThanOrEqualTo(0), reason: node.name);
    expect(quad[2], lessThanOrEqualTo(width), reason: node.name);
  }
}

/// A static server for a copy of the console on another port, whose
/// config names [apiUrl].
Future<HttpServer> _consoleCopy(Directory bundle, String apiUrl) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final path = request.uri.path;
    if (path.endsWith('/config.json')) {
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'apiUrl': apiUrl}));
      await request.response.close();
      return;
    }
    var file = File(p.join(bundle.path, path.substring(1)));
    if (path == '/' || !file.existsSync()) {
      file = File(p.join(bundle.path, 'index.html'));
    }
    final type = switch (p.extension(file.path)) {
      '.html' => ContentType.html,
      '.js' || '.mjs' => ContentType('text', 'javascript'),
      '.json' => ContentType.json,
      '.wasm' => ContentType('application', 'wasm'),
      _ => ContentType.binary,
    };
    request.response.headers.contentType = type;
    await request.response.addStream(file.openRead());
    await request.response.close();
  });
  return server;
}

void main() {
  tearDownAll(deleteConsoleBundle);

  test(
    'SI18e Back after sign-out',
    () => withOperatorProcess((p) async {
      final site = await Site.start(p);
      final chrome = await openChrome(site);
      final viewer = await seedPerson(site.pg, 'viewer');
      await site.alert('si18e-before-sign-out');
      final tab = await openAs(site, chrome, viewer);
      await tab.waitFor('si18e-before-sign-out');
      // The person moves between the lists, so Back has a console page to
      // return to.
      await tab.press('Incidents', prefix: true);
      await until(() async => (await tab.address()).path == '/incidents');

      await tab.press('Sign out');
      await tab.waitFor(signInStep);
      await until(
        () async =>
            (await site.sessionState(viewer.sessionId)).startsWith('ended'),
      );
      await tab.back();

      await tab.waitFor(signInStep);
      expect((await tab.address()).path, '/sign-in');
      expect(await tab.shows('si18e-before-sign-out'), isFalse);
      expect(await tab.shows(viewer.email), isFalse);
    }),
  );

  group('CS9o browser storage cannot be read', () {
    test(
      'after the tab has loaded',
      () => withOperatorProcess((p) async {
        final site = await Site.start(p);
        final chrome = await openChrome(site);
        final viewer = await seedPerson(site.pg, 'viewer');
        await site.alert('cs9o-listed');
        final tab = await openAs(site, chrome, viewer);
        await tab.waitFor('cs9o-listed');
        await streamsOpen(tab);
        final cookie = await site.cookie(chrome);

        await tab.setSwitch('readsThrow', true);
        await tab.waitFor(storageBlockedNotice);
        final stopped = tab.requests.length;

        expect(await tab.shows(signInStep), isTrue);
        expect((await tab.address()).path, '/sign-in');
        expect(await tab.shows('cs9o-listed'), isFalse);
        await until(() => tab.openSockets.isEmpty);
        // A new alert wakes every open stream: once a control tab shows
        // it, the wake-up has gone out, and the blocked tab had its chance
        // to react.
        final control = await site.open(chrome, '/alerts');
        await control.waitFor('cs9o-listed');
        await streamsOpen(control);
        await site.alert('cs9o-after');
        await control.waitFor('cs9o-after');
        await tab.frames();
        expect(
          [
            for (final request in tab.requests.skip(stopped))
              if (request.url.port == site.proxy.port) request,
          ],
          isEmpty,
        );
        expect(
          tab.requests.where((r) => r.url.path.endsWith('/signOut')),
          isEmpty,
        );
        expect(site.proxy.requests.where(_isSignOut), isEmpty);
        expect(await site.sessionState(viewer.sessionId), 'live');
        expect(await site.cookie(chrome), cookie);
      }),
    );

    test(
      'from the page load',
      () => withOperatorProcess((p) async {
        final site = await Site.start(p);
        final chrome = await openChrome(site);
        final viewer = await seedPerson(site.pg, 'viewer');
        await site.holdSession(chrome, viewer);
        final tab = await chrome.tab();
        await tab.switchOnLoad('readsThrow', true);
        await tab.pointApiAt(site.proxiedApi);
        await tab.open(site.page('/alerts'));

        await tab.waitFor(storageBlockedNotice);
        expect(await tab.shows(signInStep), isTrue);
        expect(listReads(tab.requests), isEmpty);
        expect(tab.sockets, isEmpty);
        expect(site.proxy.requests.where(_isListRead), isEmpty);
        expect(await site.sessionState(viewer.sessionId), 'live');
      }),
    );
  });

  group('CS9l the page goes away while the first sign-out is in flight', () {
    for (final reload in [false, true]) {
      test(
        reload ? 'the page reloads' : 'the page closes',
        () => withOperatorProcess((p) async {
          final site = await Site.start(p);
          final chrome = await openChrome(site);
          final viewer = await seedPerson(site.pg, 'viewer');
          await site.alert('cs9l-listed');
          var tab = await openAs(site, chrome, viewer);
          await tab.waitFor('cs9l-listed');
          final held = site.proxy.arm(_isSignOut, ProxyAction.hold);

          await tab.press('Sign out');
          await until(() => held.taken.isNotEmpty);
          expect(
            (await tab.storage()).keys,
            contains('pendingSignOut:${viewer.handle}'),
          );
          final before = site.proxy.requests.length;
          if (reload) {
            await tab.reload();
          } else {
            await tab.destroy();
            tab = await site.open(chrome, '/alerts');
          }

          await until(
            () async =>
                await site.sessionState(viewer.sessionId) == 'ended:signed out',
            describe: () async =>
                'session ${await site.sessionState(viewer.sessionId)}; '
                'storage ${await tab.storage()}; '
                'proxy ${site.proxy.requests.skip(before).map((r) => r.path).toList()}; '
                '${tab.diagnostic}',
          );
          await until(
            () async => !(await tab.storage()).containsKey(
              'pendingSignOut:${viewer.handle}',
            ),
          );
          await tab.waitFor(signInStep);
          final later = site.proxy.requests.skip(before).toList();
          expect(later.where(_isListRead), isEmpty);
          expect(later.where(_isSignOut), hasLength(1));
          expect(held.taken.single.forwarded, isFalse);
        }),
      );
    }

    test(
      'browser storage refuses writes',
      () => withOperatorProcess((p) async {
        final site = await Site.start(p);
        final chrome = await openChrome(site);
        final viewer = await seedPerson(site.pg, 'viewer');
        final tab = await openAs(site, chrome, viewer);
        await tab.setSwitch('writesThrow', true);
        final held = site.proxy.arm(_isSignOut, ProxyAction.hold);

        await tab.press('Sign out');
        await until(() => held.taken.isNotEmpty);
        await tab.waitFor(cannotRememberNotice);
        expect(await site.sessionState(viewer.sessionId), 'live');

        // The page aborts the held send after 15 seconds and retries once
        // its backoff ends; the proxy lets the retry through.
        await until(
          () async =>
              await site.sessionState(viewer.sessionId) == 'ended:signed out',
          limit: const Duration(seconds: 90),
        );
        expect(held.taken.single.forwarded, isFalse);
        expect(site.proxy.requests.where(_isSignOut), hasLength(2));
      }),
    );
  });

  group('CS9m an open tab misses the pending sign-out', () {
    for (final run in ['stream', 'pull', 'hidden']) {
      test(
        'tab B with ${switch (run) {
          'stream' => 'a stream open',
          'pull' => 'no stream and a pull due',
          _ => 'the page hidden',
        }}',
        () => withOperatorProcess((p) async {
          final site = await Site.start(
            p,
            overrides: {
              // Tab A's two streams fill the process, so tab B has none.
              if (run == 'pull') 'CORRELIA_TEST_STREAM_LIMIT': '2',
            },
          );
          final chrome = await openChrome(site);
          final viewer = await seedPerson(site.pg, 'viewer');
          await site.alert('cs9m-listed');
          final a = await openAs(site, chrome, viewer);
          await streamsOpen(a);
          final b = await site.open(chrome, '/alerts');
          await b.waitFor('cs9m-listed');
          if (run != 'pull') await streamsOpen(b);
          await b.setSwitch('dropStorageEvents', true);
          final cookie = await site.cookie(chrome);

          // B's next list reads wait in tab B itself, before they leave the
          // browser, until B has found the key; tab A's reads pass.
          final bReads = b.requests.length;
          await b.holdRequests(_isListCall, count: run == 'pull' ? 1 : 2);
          if (run == 'pull') {
            await until(
              () => b.heldCount == 1,
              limit: const Duration(seconds: 90),
            );
          } else {
            if (run == 'hidden') await b.setHidden(true);
            await site.alert('cs9m-late');
            await until(() => b.heldCount == 2);
          }
          await until(() => b.held.length == b.heldCount);
          final heldReads = b.held;
          expect(heldReads.every((r) => r.status == null), isTrue);
          final heldSignOut = site.proxy.arm(_isSignOut, ProxyAction.hold);
          await a.press('Sign out');
          await until(() => heldSignOut.taken.isNotEmpty);
          await a.destroy();
          if (run == 'hidden') {
            expect(await b.shows(notConfirmedNotice), isFalse);
            await b.setHidden(false);
          }

          await b.waitFor(notConfirmedNotice);
          final found = b.requests.length;
          await until(() => b.openSockets.isEmpty);
          // The held reads leave only now, under the still-live session,
          // and their answers reach tab B after it reset.
          await b.releaseHeld();
          await until(
            () => heldReads.every((r) => r.status != null || r.failure != null),
            describe: () async => heldReads.join('; '),
          );
          expect([for (final r in heldReads) r.status], everyElement(200));
          final reads = await b.storageReads();
          await until(() async => await b.storageReads() >= reads + 2);

          expect(await b.shows(signInStep), isTrue);
          expect(await b.shows('cs9m-listed'), isFalse);
          expect(await b.shows('cs9m-late'), isFalse);
          expect(await b.shows(viewer.email), isFalse);
          expect(
            [
              for (final request in b.requests.skip(found))
                if (underSession(request, viewer)) request,
            ],
            isEmpty,
          );
          expect(
            b.requests.skip(bReads).where((r) => r.endpoint == 'signIn'),
            isEmpty,
          );
          expect(site.proxy.requests.where(_isSignOut), hasLength(1));
          expect(heldSignOut.taken.single.forwarded, isFalse);
          expect(await site.sessionState(viewer.sessionId), 'live');
          expect(await site.cookie(chrome), cookie);

          final c = await site.open(chrome, '/alerts');
          await until(
            () async =>
                await site.sessionState(viewer.sessionId) == 'ended:signed out',
          );
          await c.waitFor(signInStep);
        }),
      );
    }
  });

  test(
    'CS9n a second console port on the same host',
    () => withOperatorProcess((p) async {
      final site = await Site.start(p);
      final chrome = await openChrome(site);
      final viewer = await seedPerson(site.pg, 'viewer');
      await site.alert('cs9n-listed');
      final home = await openAs(site, chrome, viewer);
      await home.waitFor('cs9n-listed');
      final cookie = await site.cookie(chrome);
      final used = await lastUse(site.pg, viewer.sessionId);
      final copy = await _consoleCopy(await consoleBundle(), site.proxiedApi);
      addTearDown(() => copy.close(force: true));
      final before = site.proxy.requests.length;

      final copyOrigin = 'http://localhost:${copy.port}';
      // The home tab keeps using the proxy; only the copy's requests count.
      List<ProxiedRequest> fromCopy() => [
        for (final request in site.proxy.requests.skip(before))
          if (request.headers['origin'] == copyOrigin) request,
      ];
      final other = await chrome.tab('$copyOrigin/alerts');
      await until(() => fromCopy().any((r) => r.isPreflight));
      // Preflights included: each has its answer before it is read.
      await until(
        () => other.requests
            .where((r) => r.url.port == site.proxy.port)
            .every((r) => r.status != null || r.failure != null),
      );

      final seen = fromCopy();
      expect(seen, isNotEmpty);
      for (final request in seen) {
        expect(request.method, 'OPTIONS', reason: '$request');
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
      expect(
        other.requests.where(
          (r) =>
              r.method == 'POST' &&
              r.url.port == site.proxy.port &&
              r.status != null,
        ),
        isEmpty,
      );
      expect(await other.shows('cs9n-listed'), isFalse);
      expect(await other.shows(viewer.email), isFalse);
      expect(await lastUse(site.pg, viewer.sessionId), used);
      expect(await site.cookie(chrome), cookie);

      // One process per installation serves the console (D29): the site's
      // stops before the one with both origins starts.
      await site.api.stop();
      final both = await p.startAccess(
        wait: false,
        overrides: {
          'SERVERPOD_ALLOWED_ORIGINS':
              'http://localhost:{webPort},http://localhost:${copy.port}',
        },
      );
      expect(await both.exitCode.timeout(const Duration(minutes: 2)), 1);
      expect(both.output, contains('allowedOrigins'));
      expect(both.output, isNot(contains('Ready to serve')));
    }),
  );

  test(
    'CS9h a tab without a stream place',
    () => withOperatorProcess((p) async {
      final site = await Site.start(p);
      final chrome = await openChrome(site);
      final viewer = await seedPerson(site.pg, 'viewer');
      final tabs = [
        for (var i = 0; i < 4; i++) await openAs(site, chrome, viewer),
      ];
      for (final tab in tabs) {
        await streamsOpen(tab);
      }
      final fifth = await site.open(chrome, '/alerts');
      await consoleAs(fifth, viewer.email);
      // Both lists open their stream on the same method; each refusal is
      // its own stream connection, ended as busy.
      await until(
        () => _busyStreams(fifth).length >= 2,
        describe: () async =>
            'two busy streams in the fifth tab, not '
            '${[for (final s in fifth.sockets) ...s.messages('msse')]}',
      );

      // The data changes in both lists; each shows it through its safety
      // reads, with no stream, within 20 seconds.
      final changed = DateTime.now();
      final incidentReads = fifth.requests.length;
      await site.alert('cs9h-change');
      final incident = await operatorIncident(site.pg, rule: 'cs9h-incident');
      await site.pg.execute(
        Sql.named(
          'UPDATE incidents SET crossed_seconds=opened_seconds,'
          'crossed_nanos=0,crossed_version=1 WHERE id=@id',
        ),
        parameters: {'id': incident},
      );
      await until(
        () => fifth.shows('cs9h-change'),
        limit: const Duration(seconds: 20),
      );
      await until(
        () => fifth.requests
            .skip(incidentReads)
            .any((r) => r.endpoint == 'incidentConsole' && r.status == 200),
        limit: const Duration(seconds: 20),
        describe: () async => 'an incident safety read after the change',
      );
      // Both lists read the change with no stream open.
      expect(_liveStreams(fifth), isEmpty);
      await fifth.press('Incidents', prefix: true);
      await until(
        () => fifth.shows('cs9h-incident'),
        limit: const Duration(seconds: 20),
      );
      expect(
        DateTime.now().difference(changed),
        lessThanOrEqualTo(const Duration(seconds: 20)),
      );
      await fifth.press('Alerts', prefix: true);

      await tabs.first.destroy();
      await until(
        () => _liveStreams(fifth).length == 2,
        limit: const Duration(seconds: 90),
      );
      final opens = _streamOpens(fifth);
      await site.alert('cs9h-after');
      await fifth.waitFor('cs9h-after');
      final names = await fifth.texts();
      // Each alert row carries one label, `<severity>: <summary>; <source>`.
      for (final alert in ['cs9h-change', 'cs9h-after']) {
        expect(names.where((n) => n.contains(': $alert; ')), hasLength(1));
      }
      await fifth.press('Incidents', prefix: true);
      await fifth.waitFor('cs9h-incident');
      // Each incident row is one button node; a repeated row would be a
      // second node with the same label.
      final rows = [
        for (final node in await fifth.nodes())
          if (node.role == 'button' && node.name.contains('cs9h-incident'))
            node.name,
      ];
      expect(rows, hasLength(1), reason: 'one incident row, not a repeat');
      // One stream per list and no duplicate subscription: nothing opened
      // again after the two that the freed place took.
      expect(_liveStreams(fifth), hasLength(2));
      expect(_streamOpens(fifth), opens);
    }),
  );

  group('SI18d a tab whose cookie was replaced', () {
    for (final suppressed in [false, true]) {
      test(
        suppressed ? 'the storage event is suppressed' : 'the storage event',
        () => withOperatorProcess((p) async {
          final site = await Site.start(p);
          final chrome = await openChrome(site);
          final admin = await seedAccount(site.pg, 'admin');
          final viewer = await seedPerson(site.pg, 'viewer');
          await site.alert('si18d-listed');
          final second = await site.open(chrome, '/sign-in');
          await site.askCode(second, admin.email);
          final first = await openAs(
            site,
            chrome,
            viewer,
            path: '/incidents',
          );
          await streamsOpen(first);
          final oldSockets = [...first.openSockets];
          expect(await second.shows('Code', exact: true), isTrue);
          if (suppressed) await first.setSwitch('dropStorageEvents', true);

          await site.enterCode(second, await site.codeFor(admin.email));
          await consoleAs(second, admin.email);
          if (suppressed) await site.alert('si18d-wake');

          await consoleAs(first, admin.email);
          await until(() => oldSockets.every((s) => s.closed));
          expect(await first.shows(viewer.email), isFalse);
          if (suppressed) {
            expect(
              first.requests.where(
                (r) => r.status == 401 && r.url.port == site.proxy.port,
              ),
              isNotEmpty,
            );
          }
          expect(await site.sessionState(viewer.sessionId), 'live');
        }),
      );
    }
  });

  group('SI18i two sign-ins at once', () {
    for (final vFirst in [true, false]) {
      test(
        vFirst ? "V's reply first" : "W's reply first",
        () => withOperatorProcess((p) async {
          final site = await Site.start(p);
          final chrome = await openChrome(site);
          final v = await seedAccount(site.pg, 'viewer');
          final w = await seedAccount(site.pg, 'viewer');
          await site.alert('si18i-listed');
          final a = await site.open(chrome, '/sign-in');
          final b = await site.open(chrome, '/sign-in');
          await site.askCode(a, v.email);
          await site.askCode(b, w.email);
          final vCode = await site.codeFor(v.email);
          final wCode = await site.codeFor(w.email);
          final held = site.proxy.arm(
            _isEnterCode,
            ProxyAction.hold,
            count: 2,
          );
          await a.type('Code', vCode);
          await b.type('Code', wCode);
          await Future.wait([a.press('Sign in'), b.press('Sign in')]);
          await until(() => held.taken.length == 2);

          ProxiedRequest of(String email) =>
              held.taken.singleWhere((r) => r.body.contains(email));
          final order = vFirst ? [v.email, w.email] : [w.email, v.email];
          final aBefore = a.requests.length;
          final bBefore = b.requests.length;
          for (final email in order) {
            final request = of(email);
            request.release!();
            await until(() => request.answered);
          }
          final last = vFirst ? w : v;
          final other = vFirst ? v : w;

          await consoleAs(a, last.email);
          await consoleAs(b, last.email);
          expect(await a.shows(other.email), isFalse);
          expect(await b.shows(other.email), isFalse);
          expect(await site.liveSessions(v.personId), 1);
          expect(await site.liveSessions(w.personId), 1);
          final cookie = await site.cookie(chrome);
          final rows = await site.pg.execute(
            'SELECT "personId" FROM person_session WHERE "endedAt" IS NULL',
          );
          expect(rows.map((r) => r[0]), containsAll([v.personId, w.personId]));
          expect(cookie, isNotNull);
          expect(await _cookieOwner(site, cookie!), last.email);
          for (final (tab, before) in [(a, aBefore), (b, bBefore)]) {
            expect(
              tab.requests
                  .skip(before)
                  .where((r) => r.endpoint == 'me' && r.status == 200),
              isNotEmpty,
              reason: 'each tab reads its identity after the replies',
            );
          }
        }),
      );
    }
  });

  group('SI19b sign-out and sign-in replies cross', () {
    for (final signInFirst in [true, false]) {
      test(
        signInFirst ? "B's sign-in reply first" : "A's sign-out reply first",
        () => withOperatorProcess((p) async {
          final site = await Site.start(p);
          final chrome = await openChrome(site);
          final s = await seedPerson(site.pg, 'viewer');
          final t = await seedAccount(site.pg, 'viewer');
          await site.alert('si19b-listed');
          // Tab B reaches T's code step while the browser has no session; a
          // signed-in browser would leave /sign-in for the console.
          final b = await site.open(chrome, '/sign-in');
          await site.askCode(b, t.email);
          final code = await site.codeFor(t.email);
          final a = await openAs(site, chrome, s, path: '/incidents');
          final held = site.proxy.arm(
            (r) => _isSignOut(r) || _isEnterCode(r),
            ProxyAction.hold,
            count: 2,
          );
          await a.press('Sign out');
          await b.type('Code', code);
          await b.press('Sign in');
          await until(() => held.taken.length == 2);

          final signOut = held.taken.singleWhere(_isSignOut);
          final entry = held.taken.singleWhere(_isEnterCode);
          final sent = {a: a.requests.length, b: b.requests.length};
          for (final request
              in signInFirst ? [entry, signOut] : [signOut, entry]) {
            request.release!();
            await until(() => request.answered);
          }

          expect(await site.sessionState(s.sessionId), startsWith('ended'));
          expect(await site.liveSessions(t.personId), 1);
          if (signInFirst) {
            // The clearing reply came last: the browser loses T's cookie.
            await b.waitFor(signInStep);
            expect(await site.cookie(chrome), isNull);
            expect(await b.shows('${t.email} · '), isFalse);
          } else {
            await consoleAs(b, t.email);
            final cookie = await site.cookie(chrome);
            expect(cookie, isNotNull);
            expect(await _cookieOwner(site, cookie!), t.email);
          }
          // After the replies no call succeeds under S's session.
          for (final tab in [a, b]) {
            expect(
              tab.requests
                  .skip(sent[tab]!)
                  .where((r) => r.status == 200 && underSession(r, s)),
              isEmpty,
            );
          }
        }),
      );
    }
  });

  test(
    'SI18h a late reply for the old account',
    () => withOperatorProcess((p) async {
      final site = await Site.start(p);
      final chrome = await openChrome(site);
      final v = await seedPerson(site.pg, 'viewer');
      final w = await seedAccount(site.pg, 'viewer');
      final held = site.proxy.arm(
        (r) => r.endpoint == 'incidentConsole' && r.method == 'POST',
        ProxyAction.hold,
      );
      // Tab B reaches W's code step while the browser has no session; a
      // signed-in browser would leave /sign-in for the console.
      final b = await site.open(chrome, '/sign-in');
      await site.askCode(b, w.email);
      await site.holdSession(chrome, v);
      final a = await site.open(chrome, '/incidents');
      await consoleAs(a, v.email);
      await until(() => held.taken.isNotEmpty);
      // The browser's side of the held read: V's incident list request.
      final heldPath = held.taken.single.path;
      final heldRead = a.requests.lastWhere(
        (r) =>
            r.method == held.taken.single.method &&
            r.url.path == heldPath &&
            r.status == null,
      );

      await site.enterCode(b, await site.codeFor(w.email));
      await consoleAs(a, w.email);
      await until(
        () => a.requests.any(
          (r) => r.endpoint == 'incidentConsole' && r.status == 200,
        ),
      );
      final late = await operatorIncident(site.pg, rule: 'si18h-late');
      // Only an incident that crossed its threshold is listed.
      await site.pg.execute(
        Sql.named(
          'UPDATE incidents SET crossed_seconds=opened_seconds,'
          'crossed_nanos=0,crossed_version=1 WHERE id=@id',
        ),
        parameters: {'id': late},
      );
      held.taken.single.release!();
      // V's late read completes in the browser with a successful answer
      // that holds the new incident; the console must drop it.
      await until(
        () => heldRead.finished || heldRead.failure != null,
        describe: () async => '$heldRead',
      );
      expect(heldRead.failure, isNull);
      expect(heldRead.status, 200);
      expect(await a.responseBody(heldRead), contains('si18h-late'));
      await a.frames();

      expect(await a.shows('si18h-late'), isFalse);
      expect(await a.shows(v.email), isFalse);
      // A fresh read as W does show it, so the label is the right check.
      final control = await site.open(chrome, '/incidents');
      await control.waitFor('si18h-late');
    }),
  );

  group('CS7d a reply lost after its headers', () {
    test(
      'a code entry while another tab shows the console',
      () => withOperatorProcess((p) async {
        final site = await Site.start(p);
        final chrome = await openChrome(site);
        final a = await seedPerson(site.pg, 'viewer');
        final b = await seedAccount(site.pg, 'viewer');
        // The sign-in tab reaches its code step before A's session exists;
        // a signed-in browser would leave /sign-in for the console.
        final tab = await site.open(chrome, '/sign-in');
        await site.askCode(tab, b.email);
        final first = await openAs(site, chrome, a);
        final cut = site.proxy.arm(_isEnterCode, ProxyAction.cutAfterHeaders);
        final before = tab.requests.length;
        await site.enterCode(tab, await site.codeFor(b.email));

        await consoleAs(tab, b.email);
        await consoleAs(first, b.email);
        expect(cut.taken, hasLength(1));
        final after = tab.requests.skip(before).toList();
        final entry = after.indexWhere(
          (r) => r.url.path.endsWith('/enterCode'),
        );
        final who = after.indexWhere((r) => r.endpoint == 'me');
        expect(entry, isNonNegative);
        expect(who, greaterThan(entry));
        expect(await tab.shows('Correlia did not answer'), isFalse);
      }),
    );

    test(
      'a first-admin code entry while another tab shows /sign-in',
      () => withOperatorProcess((p) async {
        final site = await Site.start(p);
        final chrome = await openChrome(site);
        final token = await firstAdminToken(site);
        final other = await site.open(chrome, '/sign-in');
        await other.waitFor(signInStep);
        final tab = await site.open(chrome, '/first-admin');
        const address = 'cs7d-admin@example.test';
        await tab.type('Token from the server log', token);
        await tab.type('Your email address', address);
        await tab.press('Send me a code');
        final code = await site.codeFor(address);
        final cut = site.proxy.arm(_isEnterCode, ProxyAction.cutAfterHeaders);
        await tab.type('Code', code);
        await tab.press('Create the admin');

        await consoleAs(tab, address);
        expect(cut.taken, hasLength(1));
        await other.frames();
        expect(await other.shows(signInStep), isTrue);
        expect((await other.address()).path, '/sign-in');
      }),
    );

    test(
      'a third tab signs in before whoAmI',
      () => withOperatorProcess((p) async {
        final site = await Site.start(p);
        final chrome = await openChrome(site);
        final a = await seedPerson(site.pg, 'viewer');
        final b = await seedAccount(site.pg, 'viewer');
        final c = await seedAccount(site.pg, 'viewer');
        final tab = await site.open(chrome, '/sign-in');
        final third = await site.open(chrome, '/sign-in');
        await site.askCode(tab, b.email);
        await site.askCode(third, c.email);
        final first = await openAs(site, chrome, a);
        final bCode = await site.codeFor(b.email);
        final cCode = await site.codeFor(c.email);
        final cut = site.proxy.arm(_isEnterCode, ProxyAction.cutAfterHeaders);
        final heldWho = site.proxy.arm(_isWhoAmI, ProxyAction.hold);
        await site.enterCode(tab, bCode);
        await until(() => cut.taken.isNotEmpty && heldWho.taken.isNotEmpty);
        await site.enterCode(third, cCode);
        await consoleAs(third, c.email);
        heldWho.taken.single.release!();

        await until(() => heldWho.taken.single.answered);
        final cookie = await site.cookie(chrome);
        final owner = await _cookieOwner(site, cookie!);
        for (final shown in [tab, third, first]) {
          await consoleAs(shown, owner);
        }
        for (final email in {a.email, b.email, c.email}..remove(owner)) {
          for (final shown in [tab, third, first]) {
            expect(await shown.shows(email), isFalse);
          }
        }
      }),
    );
  });

  test(
    "CS7c the first admin's reply is lost",
    () => withOperatorProcess((p) async {
      final site = await Site.start(p);
      final chrome = await openChrome(site);
      final token = await firstAdminToken(site);
      const address = 'cs7c-admin@example.test';
      final tab = await site.open(chrome, '/first-admin');
      await tab.type('Token from the server log', token);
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
      // Chrome resends a POST by itself when a reused connection closes
      // before any reply byte, and the page never sees that retry. The
      // rule drops the retry's reply too, so the page sees the loss.
      final dropped = site.proxy.arm(
        _isEnterCode,
        ProxyAction.dropReply,
        count: 2,
      );

      await tab.type('Code', code);
      submitted.addAll(
        await submission(
          tab,
          '/firstAdmin/enterCode',
          {'token': token, 'code': code},
          () async {
            await tab.key('Enter');
            await tab.waitFor(
              'Correlia did not answer. Try again in a moment.',
            );
          },
        ),
      );
      dropped.count = 0;
      expect(await tab.valueOf('Code'), isEmpty);
      expect(await tab.shows('This code is wrong'), isFalse);
      expect(dropped.taken.first.forwarded, isTrue);
      expect(
        tab.requests.where(
          (r) => r.method == 'POST' && r.url.path.endsWith('/enterCode'),
        ),
        hasLength(1),
      );
      for (final retry in dropped.taken.skip(1)) {
        expect(retry.body, dropped.taken.first.body);
      }

      // The keyboard only: focus is on the message, which follows the code
      // field, so Shift+Tab goes back to the field.
      await tab.key('Tab', modifiers: 8);
      expect(await tab.focused(), 'Code');
      await tab.send('Input.insertText', {'text': code});
      const refused = 'This token is wrong, or somebody has already used it.';
      submitted.addAll(
        await submission(
          tab,
          '/firstAdmin/enterCode',
          {'token': token, 'code': code},
          () async {
            await tab.key('Enter');
            await tab.waitFor(refused);
          },
        ),
      );
      final second = site.proxy.requests.where(_isEnterCode).last;
      expect(dropped.taken, isNot(contains(same(second))));
      expect(second.body, contains(token));
      expect(second.body, contains(address));
      expect(second.body, contains(code));
      expect(await tab.valueOf('Token from the server log'), isEmpty);
      expect(await tab.valueOf('Your email address'), isEmpty);
      expect(await tab.focused(), refused);

      await holdsNoSecret(tab, [token, code], allowed: submitted);
      await tab.press('Sign in');
      await tab.waitFor(signInStep);
      await site.signIn(tab, address);
      await consoleAs(tab, address);
    }),
  );

  test(
    'CS12 the pages in a real browser',
    () => withOperatorProcess((p) async {
      final site = await Site.start(p);
      final chrome = await openChrome(site);
      final token = await firstAdminToken(site);
      const address = 'cs12-admin@example.test';
      final tab = await chrome.tab();
      await tab.send('Page.setFontSizes', {
        'fontSizes': {'standard': 32, 'fixed': 26},
      });
      await tab.pointApiAt(site.proxiedApi);
      // A step is not a history entry, so Back from it leaves the page for
      // the sign-in page opened before it.
      await tab.open(site.page('/sign-in'));
      await tab.waitFor(signInStep);
      await tab.open(site.page('/first-admin'));
      await tab.waitFor('Token from the server log');

      await _checkTabOrder(tab);
      await _fitsWidth(tab);
      await tab.type('Token from the server log', token);
      await tab.type('Your email address', address);
      expect((await focusedInput(tab))['autocomplete'], 'email');
      // Each value is allowed only as its own argument of the requests that
      // submitted it; the mailed codes and the token anywhere else fail.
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
      // A wrong code that is not the mailed one, scanned like the others.
      final wrong = _otherCode(code);
      await tab.waitFor('Code', exact: true);
      await _checkTabOrder(tab);
      await _fitsWidth(tab);
      await tab.type('Code', wrong);
      final focused = await focusedInput(tab);
      expect(
        focused['autocomplete'],
        'one-time-code',
        reason:
            '$focused ${await tab.evaluate("JSON.stringify([...document.querySelectorAll('input')].map(e => [e.id, e.getAttribute('aria-label'), e.autocomplete, e.value, e === document.activeElement]))")}',
      );
      expect(focused['inputmode'], 'numeric');
      submitted.addAll(
        await submission(
          tab,
          '/firstAdmin/enterCode',
          {'token': token, 'code': wrong},
          () async {
            await tab.key('Enter');
            await tab.waitFor('This code is wrong');
          },
        ),
      );
      expect(await tab.valueOf('Code'), isEmpty);
      // Focus moves to the error a frame after it shows.
      await until(
        () async => (await tab.focused()).contains('This code is wrong'),
        describe: () async => 'focus on the error, not ${await tab.focused()}',
      );
      final field = (await tab.nodes()).singleWhere((n) => n.name == 'Code');
      expect(field.description, contains('This code is wrong'));

      await tab.back();
      await tab.waitFor(signInStep);
      await holdsNoSecret(tab, [token, code, wrong], allowed: submitted);
      // The server takes one claim request a minute; the earlier claim is
      // made a minute old instead of waiting for it.
      await site.pg.execute(
        'UPDATE first_admin SET "claimLastAt" = '
        '"claimLastAt" - make_interval(secs => 61) WHERE slot = 1',
      );
      await tab.open(site.page('/first-admin'));
      await tab.waitFor('Token from the server log');
      await tab.type('Token from the server log', token);
      await tab.type('Your email address', address);
      // Enter in the address field sends the claim. It goes to the focused
      // field, so nothing the browser draws over the button can take it.
      late final String second;
      submitted.addAll(
        await submission(
          tab,
          '/firstAdmin/requestCode',
          {
            'token': token,
          },
          () async {
            await tab.key('Enter');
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
            await tab.key('Enter');
            await consoleAs(tab, address);
          },
        ),
      );
      await holdsNoSecret(
        tab,
        [token, code, wrong, second],
        allowed: submitted,
      );

      await tab.press('Sign out');
      await tab.waitFor(signInStep);
      await tab.open(site.page('/sign-in'));
      await tab.waitFor(signInStep);
      await _checkTabOrder(tab);
      await _fitsWidth(tab);
      await tab.type('Email address', address);
      expect((await focusedInput(tab))['autocomplete'], 'email');
      await tab.press('Send me a code');
      final third = await site.codeFor(address);
      final wrongAgain = _otherCode(third);
      await tab.waitFor('Code', exact: true);
      await _checkTabOrder(tab);
      await tab.type('Code', wrongAgain);
      submitted.addAll(
        await submission(
          tab,
          '/signIn/enterCode',
          {'code': wrongAgain},
          () async {
            await tab.key('Enter');
            await tab.waitFor('This code is wrong');
          },
        ),
      );
      expect(await tab.valueOf('Code'), isEmpty);
      await tab.back();
      await holdsNoSecret(
        tab,
        [token, code, wrong, second, third, wrongAgain],
        allowed: submitted,
      );
      // The server takes one code request a minute from a person; the
      // earlier request is made a minute old instead of waiting for it.
      await site.pg.execute(
        Sql.named(
          'UPDATE person SET "codeLastAt" = '
          '"codeLastAt" - make_interval(secs => 61) WHERE email = @email',
        ),
        parameters: {'email': address},
      );
      // A new entry (the same address would replace this one), so Back
      // after the sign-in returns to the sign-in page before it.
      await tab.open(site.page('/'));
      await tab.waitFor(signInStep);
      await site.askCode(tab, address);
      final fourth = await site.codeFor(address);
      submitted.addAll(
        await submission(tab, '/signIn/enterCode', {'code': fourth}, () async {
          await site.enterCode(tab, fourth);
          await consoleAs(tab, address);
        }),
      );
      await tab.back();
      await consoleAs(tab, address);
      await holdsNoSecret(
        tab,
        [token, code, wrong, second, third, wrongAgain, fourth],
        allowed: submitted,
      );
    }),
  );
}

/// The stream connections of [tab] that ended with
/// `AccessUnavailable(busy)`.
Set<Object?> _busyStreams(ChromeTab tab) => {
  for (final socket in tab.sockets)
    for (final message in socket.messages('msse'))
      if (message['data'] case {
        'cid': final Object? id,
        'ex': final Object? ex,
      } when '$ex'.contains('AccessUnavailable') && '$ex'.contains('busy'))
        '${socket.id}:$id',
};

/// The streams on [tab]'s open connections that the server opened and has
/// not ended. A busy refusal opens and then ends its stream at once, so an
/// open answer alone is no working stream.
Set<String> _liveStreams(ChromeTab tab) => {
  for (final socket in tab.openSockets)
    for (final answer in socket.messages('omsr', sent: false))
      if (answer['data'] case {'cid': final Object cid, 'res': 'success'})
        if (!_streamEnded(socket, cid)) '${socket.id}:$cid',
};

/// How many stream opens [tab] has sent.
int _streamOpens(ChromeTab tab) => [
  for (final socket in tab.sockets) ...socket.messages('omsc', sent: true),
].length;

bool _streamEnded(TabSocket socket, Object cid) => [
  ...socket.messages('msse'),
  ...socket.messages('cmsc'),
].any((m) => (m['data'] as Map?)?['cid'] == cid);

/// A six-digit code that is not [code].
String _otherCode(String code) => code == '418093' ? '418094' : '418093';

/// The email of the person whose live session [cookie] carries.
Future<String> _cookieOwner(Site site, String cookie) async {
  final rows = await site.pg.execute(
    'SELECT p.email, encode(s."tokenDigest", \'hex\') FROM person_session s '
    'JOIN person p ON p.id = s."personId" WHERE s."endedAt" IS NULL',
  );
  final digest = _digestOf(cookie);
  for (final row in rows) {
    if (row[1] == digest) return row[0]! as String;
  }
  fail('No live session carries the browser cookie');
}

/// The stored digest of a session cookie `cs1.<43 base64url characters>`:
/// SHA-256 of the 32 secret bytes.
String _digestOf(String cookie) {
  expect(cookie, startsWith('cs1.'));
  final secret = cookie.substring('cs1.'.length);
  return sha256
      .convert(base64Url.decode(base64Url.normalize(secret)))
      .toString();
}
