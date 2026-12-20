import 'dart:io';

import 'package:test/test.dart';

import '../../../correlia_server/tool/demo/test/browser/chrome.dart';
import 'install.dart';

const _hangGuard = Timeout(Duration(minutes: 8));
final _probe = File('evaluation/test/network_probe.py').absolute.path;

void main() {
  test('PK4 A separate peer cannot dial the stack', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final probe = await install.execute('python3', [
      _probe,
      'inspect',
      install.directory.path,
      install.project,
    ]);
    expect(probe.exitCode, 0, reason: '${probe.stderr}');
    expect('${probe.stdout}', contains('Live private TCP ports:'));
    stdout.write(probe.stdout);
  }, timeout: _hangGuard);

  test('PK18 Internal output works without an outbound path', () async {
    expect(
      Platform.environment['RUNNER_ENVIRONMENT'],
      'github-hosted',
      reason:
          'Host database and broker ports must only be claimed on a disposable runner',
    );
    final install = await EvaluationInstall.create();
    final decoys = <ServerSocket>[];
    final connections = <int, int>{};
    // The database, the broker and the mail catcher's SMTP port.
    for (final port in [5432, 4222, 1025]) {
      final decoy = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
      decoys.add(decoy);
      addTearDown(decoy.close);
      decoy.listen((client) async {
        connections.update(port, (count) => count + 1, ifAbsent: () => 1);
        client.add([1]);
        await client.close();
        client.destroy();
      });
    }
    await install.start();
    // The code reaches the catcher inside the private namespace.
    await install.signIn();
    expect(
      (await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
      )).status,
      200,
    );
    await install.checked(['down']);
    expect(connections, isEmpty);
    for (final decoy in decoys) {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        decoy.port,
      );
      try {
        expect(await socket.first, [1]);
      } finally {
        socket.destroy();
      }
    }
    expect(connections, {5432: 1, 4222: 1, 1025: 1});
  }, timeout: _hangGuard);

  test('PK5 Native and container console policy stays strict', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final anonymous = await install.http(
      18080,
      '/incidentConsole/snapshot',
      payload: {},
      origin: 'http://127.0.0.1:18082',
    );
    expect(anonymous.status, 401);
    expect(anonymous.body, isEmpty);
    await install.signIn();
    final allowed = await install.http(
      18080,
      '/incidentConsole/snapshot',
      payload: {},
      origin: 'http://127.0.0.1:18082',
    );
    expect(allowed.status, 200);
    for (final (host, origin) in [
      ('not-loopback.invalid', 'http://127.0.0.1:18082'),
      // HttpClient appends the port, so the host is named without one.
      ('127.0.0.1', 'https://not-loopback.invalid'),
    ]) {
      final blocked = await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
        host: host,
        origin: origin,
      );
      expect(blocked.status, 403);
      expect(blocked.body, isEmpty);
    }
  }, timeout: _hangGuard);

  for (final busy in [18080, 18082, 18025]) {
    test(
      'PK20 An occupied port prevents the local relay from starting ($busy)',
      () async {
        final install = await EvaluationInstall.create();
        expect((await install.setup()).exitCode, 0);
        final owner = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          busy,
        );
        addTearDown(owner.close);
        final error = await install.compose(['up', '--wait']);
        expect(error.exitCode, isNot(0));
        expect(
          await install.checked(['logs', 'host-relay']),
          contains('127.0.0.1:$busy'),
        );
        expect(owner.port, busy);
        for (final free in {18080, 18082, 18025}..remove(busy)) {
          await expectLater(
            Socket.connect(InternetAddress.loopbackIPv4, free),
            throwsA(
              isA<SocketException>().having(
                (e) => e.osError?.errorCode,
                'errno',
                111,
              ),
            ),
            reason: '$free',
          );
        }
      },
      timeout: _hangGuard,
    );
  }

  test('PK3 Console reads and streams work from the host', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final chrome = await Chrome.open(install.directory);
    addTearDown(chrome.close);

    // Before sign-in the console reads no list.
    final before = await chrome.tab('http://127.0.0.1:18082/incidents');
    await before.waitFor('Sign in');
    expect(
      before.requests.where((r) => r.endpoint == 'incidentConsole'),
      isEmpty,
    );

    final token = await install.firstAdminToken();
    const address = 'pk3-admin@evaluation.invalid';
    final console = await chrome.tab('http://127.0.0.1:18082/first-admin');
    await console.waitFor('Create the first admin');
    await console.type('Token from the server log', token);
    await console.type('Your email address', address);
    await console.press('Send me a code');
    await console.type('Code', await install.codeFor(address));
    await console.press('Create the admin');
    await console.waitFor('Sign out');

    final signedIn = await chrome.tab('http://127.0.0.1:18082/incidents');
    await until(
      () async => signedIn.requests.any(
        (r) =>
            r.url.port == 18080 &&
            r.url.path == '/incidentConsole/snapshot' &&
            r.status == 200,
      ),
    );
    // The server answers the console's wake-up stream open with success.
    await until(
      () async => signedIn.sockets.any(
        (socket) =>
            socket.url.host == '127.0.0.1' &&
            socket.url.port == 18080 &&
            _openedWakeUps(socket),
      ),
      describe: () async => '${[for (final s in signedIn.sockets) s.frames]}',
    );
    for (final socket in signedIn.sockets) {
      for (final (_, payload) in socket.frames) {
        expect(payload, isNot(contains('ConsoleAccess')));
        expect(payload, isNot(contains('AccessRefused')));
      }
    }
  }, timeout: _hangGuard);
}

/// Whether [socket] sent a `wakeUps` stream open that the server answered
/// with success, matched by the open's connection id.
bool _openedWakeUps(TabSocket socket) {
  final opened = {
    for (final m in socket.messages('omsc', sent: true))
      if (m['data'] case {'m': 'wakeUps', 'cid': final Object cid}) '$cid',
  };
  return socket
      .messages('omsr', sent: false)
      .any(
        (m) => switch (m['data']) {
          {'cid': final Object cid, 'res': 'success'} => opened.contains(
            '$cid',
          ),
          _ => false,
        },
      );
}
