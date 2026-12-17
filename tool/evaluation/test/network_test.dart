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

  test('forwarding_never_bypasses_console_guard', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final allowed = await install.http(
      18080,
      '/incidentConsole/snapshot',
      payload: {},
      origin: 'http://127.0.0.1:18082',
    );
    expect(allowed.status, 200);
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
