import 'dart:io';

import 'package:test/test.dart';

import 'install.dart';

const _hangGuard = Timeout(Duration(minutes: 8));
final _probe = File('evaluation/test/network_probe.py').absolute.path;

void main() {
  test('separate_peer_cannot_dial_any_listener', () async {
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

  test('private_dependencies_leave_host_decoys_untouched', () async {
    expect(
      Platform.environment['RUNNER_ENVIRONMENT'],
      'github-hosted',
      reason:
          'Host database and broker ports must only be claimed on a disposable runner',
    );
    final install = await EvaluationInstall.create();
    final decoys = <ServerSocket>[];
    final connections = <int, int>{};
    for (final port in [5432, 4222]) {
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
    final session = await install.startSignedIn();
    expect(
      (await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
        bearer: session,
      )).status,
      200,
    );
    await install.withMail(['down']);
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
    expect(connections, {5432: 1, 4222: 1});
  }, timeout: _hangGuard);

  test('forwarding_never_bypasses_console_guard', () async {
    final install = await EvaluationInstall.create();
    final session = await install.startSignedIn();
    for (final (bearer, status) in [(null, 401), (session, 200)]) {
      final read = await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
        origin: 'http://127.0.0.1:18082',
        bearer: bearer,
      );
      expect(read.status, status);
      expect(read.body.contains('openTotal'), bearer != null);
    }
    for (final (host, origin) in [
      ('not-loopback.invalid', 'http://127.0.0.1:18082'),
      ('127.0.0.1:18080', 'https://not-loopback.invalid'),
    ]) {
      final blocked = await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
        host: host,
        origin: origin,
        bearer: session,
      );
      expect(blocked.status, isNot(200));
      expect(blocked.body, isNot(contains('openTotal')));
    }
  }, timeout: _hangGuard);

  for (final busy in [18080, 18082]) {
    test(
      'either_port_collision_fails_without_partial_listener ($busy)',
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
        final free = busy == 18080 ? 18082 : 18080;
        await expectLater(
          Socket.connect(InternetAddress.loopbackIPv4, free),
          throwsA(
            isA<SocketException>().having(
              (e) => e.osError?.errorCode,
              'errno',
              111,
            ),
          ),
        );
      },
      timeout: _hangGuard,
    );
  }
}
