@Timeout(Duration(minutes: 20))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:correlia_tool/correlia_tool.dart' show createPrivateTree;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../mail_sink.dart';
import '../private_database.dart';
import '../private_server.dart';
import '../run_directory.dart';
import 'browser/site.dart' show consoleBundle, deleteConsoleBundle;
import 'browser/chrome.dart';

/// A loopback port nothing listens on once this returns.
Future<int> _port() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final number = socket.port;
  await socket.close();
  return number;
}

/// A listener on [port] that counts every byte it is sent.
final class _Foreign {
  _Foreign._(this._server) {
    _server.listen((socket) {
      _sockets.add(socket);
      socket.listen((bytes) => bytes_ += bytes.length, onError: (_) {});
    });
  }

  static Future<_Foreign> bind(int port) async =>
      _Foreign._(await ServerSocket.bind(InternetAddress.loopbackIPv4, port));

  final ServerSocket _server;
  final _sockets = <Socket>[];
  var bytes_ = 0;

  /// Bytes received on every connection.
  int get bytes => bytes_;

  Future<void> close() async {
    await _server.close();
    for (final socket in _sockets) {
      socket.destroy();
    }
  }
}

void main() {
  final serverRoot = Directory.current.absolute;
  final helper = File(p.join(serverRoot.path, 'tool', 'demo', 'demo_os.py'));
  late Directory checkout;
  late DemoRun run;
  late DemoServer server;
  late DemoMailSink sink;
  late Directory bundle;
  final sessions = <DemoServerSession>[];

  setUp(() async {
    checkout = createPrivateTree();
    run = await DemoRun.reserve(checkout, helper: helper);
    server = DemoServer(run, serverRoot);
    sink = await DemoMailSink.start();
    server.mailSink = sink;
    bundle = Directory(p.join(run.directory.path, 'console'))..createSync();
    File(p.join(bundle.path, 'index.html')).writeAsStringSync('demo');
  });

  tearDown(() async {
    for (final session in sessions.reversed) {
      await session.stop();
    }
    sessions.clear();
    await sink.close();
    await run.release();
    checkout.deleteSync(recursive: true);
  });

  tearDownAll(deleteConsoleBundle);

  Future<DemoServerSession> start(
    String phase, {
    Future<DemoPorts> Function()? pick,
    Directory? console,
  }) async {
    final session = await server.startReady(
      phase,
      ProcessRole.api,
      consoleDirectory: console ?? bundle,
      checkMode: true,
      // ignore: invalid_use_of_visible_for_testing_member
      pickPortsForTest: pick,
    );
    sessions.add(session);
    return session;
  }

  /// The alert list read on [session]'s verified transport with the
  /// console origin and no session: its HTTP status.
  Future<int> anonymousRead(DemoServerSession session) async =>
      (await session.http.post(
        session.api.resolve('alertConsole/snapshot'),
        headers: {
          'origin': server.consoleOrigin,
          'content-type': 'application/json',
        },
        body: '{}',
      )).statusCode;

  test('WT1 the demo\'s reads need its session', () async {
    final first = await start('storage');
    await server.claimFirstAdmin(first);
    expect((await first.rpc.alertConsole.snapshot()).alerts, isEmpty);
    expect(await anonymousRead(first), 401);
    final recorded = await demoAccessState(run, first);
    expect(recorded.origin, server.consoleOrigin);
    expect(recorded.origin, 'http://localhost:${first.web.port}');
    expect(recorded.live, 1);
    expect(await first.stop(), 0);

    // The resume phase's first attempt loses its api port.
    final thief = await _Foreign.bind(await _port());
    addTearDown(thief.close);
    var picks = 0;
    final resumed = await start(
      'resume',
      pick: () async => (
        api: ++picks == 1 ? thief._server.port : await _port(),
        web: await _port(),
        insights: await _port(),
      ),
    );
    expect(picks, 2);
    expect(resumed.web.port, first.web.port);
    expect(resumed.api.port, isNot(thief._server.port));
    expect((await resumed.rpc.alertConsole.snapshot()).alerts, isEmpty);
    expect(await anonymousRead(resumed), 401);
    final after = await demoAccessState(run, resumed);
    expect(after, recorded);
    expect(server.consoleOrigin, recorded.origin);
    expect(thief.bytes, 0);
  });

  test('WT1c the demo loses its web port after the first admin', () async {
    final first = await start('storage');
    await server.claimFirstAdmin(first);
    final recorded = await demoAccessState(run, first);
    expect(await first.stop(), 0);

    final foreign = await _Foreign.bind(first.web.port);
    await expectLater(
      start('resume'),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('lost its web port ${first.web.port}'),
        ),
      ),
    );
    await foreign.close();
    expect(foreign.bytes, 0);
    expect(server.consoleOrigin, recorded.origin);
    expect(
      File(
        p.join(run.directory.path, 'attempts', 'resume-a2.start'),
      ).existsSync(),
      isFalse,
    );

    // Nothing changed: the same origin, rotation and session.
    final again = await start('again');
    expect(await demoAccessState(run, again), recorded);
    expect((await again.rpc.alertConsole.snapshot()).alerts, isEmpty);
  });

  for (final step in ['requestCode', 'enterCode', 'read']) {
    test('WT3 a foreign listener gets no cookie: before $step', () async {
      final first = await start('storage');
      _Foreign? foreign;
      // The owned server goes and a foreign listener takes its api port.
      Future<void> replace(String at) async {
        if (at != step) return;
        expect(await first.child.stop(), 0);
        foreign = await _Foreign.bind(first.api.port);
      }

      final mailsBefore = sink.mails.length;
      final smtpBefore = sink.smtpConnections;
      Object? refused;
      try {
        await server.claimFirstAdmin(
          first,
          // ignore: invalid_use_of_visible_for_testing_member
          beforeStepForTest: replace,
        );
        // A new connection for each call: the read reconnects while the
        // foreign listener holds the port.
        await first.rpc.alertConsole.snapshot();
      } on Object catch (error) {
        refused = error;
      }
      addTearDown(() => foreign?.close());
      expect(refused, isNotNull);
      expect(foreign, isNotNull);
      expect(foreign!.bytes, 0);
      switch (step) {
        case 'requestCode':
          expect(sink.smtpConnections, smtpBefore);
          expect(sink.mails, hasLength(mailsBefore));
          expect(server.credential, isNull);
        case 'enterCode':
          expect(sink.mails, hasLength(mailsBefore + 1));
          expect(server.credential, isNull);
        case _:
          expect(server.credential, isNotNull);
      }
    });
  }

  group('with a browser', () {
    late Chrome chrome;
    late DemoServerSession ready;
    const person = 'browser@demo.invalid';

    setUp(() async {
      ready = await start('storage', console: await consoleBundle());
      await server.claimFirstAdmin(ready);
      await ready.rpc.people.invite(person, 'admin');
      final files = Directory(p.join(checkout.path, 'chrome'))..createSync();
      chrome = await Chrome.open(files);
      addTearDown(chrome.close);
    });

    /// Signs [person] in on the console's sign-in page with a code from
    /// the run's sink.
    Future<ChromeTab> signIn() async {
      final tab = await chrome.tab('${server.consoleOrigin}/sign-in');
      await tab.waitFor('Send me a code');
      final before = sink.mails.length;
      await tab.type('Email address', person);
      await tab.press('Send me a code');
      await tab.waitFor('Code', exact: true);
      await tab.type('Code', await sink.codeFor(person, after: before));
      await tab.press('Sign in');
      await tab.waitFor('$person · ');
      return tab;
    }

    test('WT1b the headless browser test signs in', () async {
      final tab = await signIn();
      await tab.open('${server.consoleOrigin}/alerts');
      await tab.waitFor('$person · ');
      final handles = await demoSessionHandles(run, ready, person);
      expect(handles, hasLength(1));
      // The wake-up stream opened for this session: the server answered
      // its open with success, and has not ended it.
      bool opened() {
        for (final socket in tab.openSockets) {
          for (final open in socket.messages('omsc', sent: true)) {
            if (!jsonEncode(open).contains('wakeUps') ||
                !jsonEncode(open).contains(handles.single)) {
              continue;
            }
            final cid = (open['data'] as Map?)?['cid'];
            final answered = socket
                .messages('omsr', sent: false)
                .any(
                  (m) => switch (m['data']) {
                    {'cid': final Object id, 'res': 'success'} => id == cid,
                    _ => false,
                  },
                );
            final ended = [
              ...socket.messages('msse'),
              ...socket.messages('cmsc'),
            ].any((m) => (m['data'] as Map?)?['cid'] == cid);
            if (answered && !ended) return true;
          }
        }
        return false;
      }

      await until(opened);
      // And the signed-in alert list loaded: a complete, successful
      // snapshot read.
      await until(
        () => tab.requests.any(
          (r) =>
              r.endpoint == 'alertConsole' &&
              r.method == 'POST' &&
              r.url.path.endsWith('/snapshot') &&
              r.status == 200 &&
              r.finished,
        ),
        describe: () async => '${tab.to('alertConsole')}',
      );
    });

    test('WT2b the demo sink and cookies of other hosts', () async {
      final console = await signIn();
      final session = (await chrome.cookies()).singleWhere(
        (c) => c['domain'] == 'localhost' && c['httpOnly'] == true,
      );
      final demoCookie = '${session['name']}=${session['value']}';
      // No page script reads the cookie.
      expect(
        '${await console.evaluate('document.cookie')}',
        isNot(contains('${session['value']}')),
      );

      /// The cookie headers of the navigation to [page] and of the
      /// requests the page then makes.
      Future<({String? navigation, List<String?> following})> visit(
        String page,
      ) async {
        final tab = await chrome.tab();
        await tab.open(page);
        await until(
          () => tab.requests.any(
            (r) => r.url.path == '/messages' && r.sentHeaders.isNotEmpty,
          ),
        );
        await until(() => tab.requests.every((r) => r.sentHeaders.isNotEmpty));
        final navigation = tab.requests.firstWhere((r) => r.url.path == '/');
        return (
          navigation: navigation.sentHeaders['cookie'],
          following: [
            for (final request in tab.requests)
              if (request.url.path == '/messages')
                request.sentHeaders['cookie'],
          ],
        );
      }

      final v4 = await visit('${sink.pageV4}');
      final v6 = await visit('${sink.pageV6}');
      final local = await visit('http://localhost:${sink.pagePort}/');
      for (final printed in [v4, v6]) {
        expect(printed.navigation ?? '', isNot(contains(demoCookie)));
        for (final cookie in printed.following) {
          expect(cookie ?? '', isNot(contains(demoCookie)));
        }
      }
      expect(local.navigation, contains(demoCookie));
      expect(local.following, everyElement(contains(demoCookie)));

      // The browser also holds a bundle session for 127.0.0.1.
      const bundleCookie = 'correlia_bundle=bundle-session';
      await chrome.setCookie(
        'correlia_bundle',
        'bundle-session',
        host: '127.0.0.1',
      );
      final v4b = await visit('${sink.pageV4}');
      final v6b = await visit('${sink.pageV6}');
      final localB = await visit('http://localhost:${sink.pagePort}/');
      expect(v4b.navigation, contains(bundleCookie));
      expect(v4b.following, everyElement(contains(bundleCookie)));
      for (final other in [v6b, localB]) {
        expect(other.navigation ?? '', isNot(contains(bundleCookie)));
        for (final cookie in other.following) {
          expect(cookie ?? '', isNot(contains(bundleCookie)));
        }
      }

      // A separate local client with no cookie reads the mail.
      final client = HttpClient();
      try {
        final request = await client.getUrl(sink.pageV4.resolve('messages'));
        final response = await request.close();
        final body = await response.transform(utf8.decoder).join();
        expect(response.statusCode, 200);
        expect(body, contains(person));
        expect(body, contains('sign-in code is'));
      } finally {
        client.close(force: true);
      }
    });
  });
}
