import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'install.dart';

const _source = 'a63282a7-6aa6-4d61-97c3-66ff84362db1';
const _hangGuard = Timeout(Duration(minutes: 8));
final _probe = File('evaluation/test/network_probe.py').absolute.path;

void main() {
  test('separate_peer_cannot_dial_any_listener', () async {
    final install = await EvaluationInstall.create();
    await install.prepare();
    // Every optional service too, so that all listeners exist.
    await install.checked([
      ...['-f', 'compose.yaml', '-f', 'compose.mail.yaml'],
      ...['-f', 'compose.alertmanager.yaml', 'up', '--wait'],
    ]);
    final probe = await install.execute('python3', [
      _probe,
      'inspect',
      install.project,
    ]);
    expect(probe.exitCode, 0, reason: '${probe.stderr}');
    expect('${probe.stdout}', contains('The peer reached no listener'));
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
    const name = 'PastTheDecoys';
    final accepted = await install.http(
      18082,
      '/hooks/alertmanager/$_source',
      payload: fixturePayload(name),
      bearer: await install.bearer(),
    );
    expect(accepted.status, 202, reason: accepted.body);
    await install.observe(() async {
      const delivered = "SELECT count(*) FROM outbox WHERE status='delivered'";
      return await install.sql(delivered) == '3' ? true : null;
    });
    expect(await install.broker([name]), contains('correlia.v1.ev.'));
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

  test('production_calls_need_a_session_and_its_role', () async {
    final install = await EvaluationInstall.create();
    final session = await install.startSignedIn();
    const spoofed = {
      'Forwarded': 'for=127.0.0.1;host=127.0.0.1:18080',
      'X-Forwarded-For': '127.0.0.1',
      'X-Forwarded-Host': '127.0.0.1:18080',
      'X-Real-IP': '127.0.0.1',
    };
    for (final (bearer, status) in [(null, 401), (session, 200)]) {
      final read = await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
        origin: 'http://127.0.0.1:18082',
        bearer: bearer,
        headers: spoofed,
      );
      expect(read.status, status);
      expect(read.body.contains('openTotal'), bearer != null);
      expect(
        await subscribe(
          'ws://127.0.0.1:18080',
          bearer: bearer,
          headers: spoofed,
        ),
        bearer == null ? 'authenticationFailed' : 'success',
      );
    }

    const viewer = 'viewer@example.test';
    final invited = await install.http(
      18080,
      '/people/invite',
      payload: {'email': viewer, 'role': 'viewer'},
      bearer: session,
    );
    expect(invited.status, 200, reason: invited.body);
    final reader = await install.signIn(viewer);
    for (final (call, payload, status, content) in [
      ('incidentConsole/snapshot', <String, Object?>{}, 200, 'openTotal'),
      (
        'people/invite',
        {'email': 'x@example.test', 'role': 'admin'},
        400,
        'notAdmin',
      ),
    ]) {
      final answer = await install.http(
        18080,
        '/$call',
        payload: payload,
        bearer: reader,
      );
      expect(answer.status, status, reason: call);
      expect(answer.body, contains(content), reason: call);
    }

    Future<String> mails() => install.withMail([
      ...['exec', '-T', 'mail', 'wget', '-q', '-O', '-'],
      'http://127.0.0.1:8025/api/v1/messages',
    ]);
    final before = await mails();
    for (final (call, payload) in [
      ('requestCode', {'email': viewer}),
      ('signIn', {'email': viewer, 'code': '000000'}),
    ]) {
      final refused = await install.http(
        18080,
        '/codeSignIn/$call',
        payload: payload,
        origin: 'https://other.invalid',
      );
      expect(refused.status, 400, reason: call);
      expect(refused.body, contains('ConsoleAccessDenied'), reason: call);
    }
    expect(await mails() == before, isTrue, reason: 'no code was mailed');
  }, timeout: _hangGuard);

  test('smtp_by_dns_and_tls', () async {
    final install = await EvaluationInstall.create();
    await install.prepare();
    final (:settings, :password) = await install.smtpServer();
    await install.select(
      ['compose.yaml', 'compose.smtp.yaml', 'compose.fixture.yaml'],
      profiles: 'smtp-test',
      settings: settings,
    );

    // Neither the start nor local delivery needs the mail server.
    await install.withMail(['up', '--wait', 'correlia']);
    final accepted = await install.http(
      18082,
      '/hooks/alertmanager/$_source',
      payload: fixturePayload('WithoutMailServer'),
      bearer: await install.bearer(),
    );
    expect(accepted.status, 202, reason: accepted.body);
    await install.observe(() async {
      const delivered = "SELECT count(*) FROM outbox WHERE status='delivered'";
      return await install.sql(delivered) == '3' ? true : null;
    });

    await install.withMail(['up', '--wait', '--no-deps', 'smtp-test']);
    // Claims the account with the code from the one message to the installer.
    await install.claimAdmin(installer);
    final messages =
        jsonDecode(
              await install.withMail([
                ...['exec', '-T', 'smtp-test', 'wget', '-q', '-O', '-'],
                'http://127.0.0.1:8025/api/v1/messages',
              ]),
            )
            as Map<String, Object?>;
    final [message as Map<String, Object?>] = messages['messages']! as List;
    expect(message['From'], containsPair('Address', 'correlia@example.test'));
    final services = await install.withMail(['ps', '--services']);
    expect(
      services.trim().split('\n'),
      unorderedEquals(['postgres', 'nats', 'correlia', 'smtp-test']),
    );

    final ids = (await install.withMail(['ps', '-a', '-q'])).trim().split('\n');
    final inspected = await install.execute('docker', ['inspect', ...ids]);
    expect(inspected.exitCode, 0);
    final [mount] = [
      for (final container in jsonDecode('${inspected.stdout}') as List)
        for (final mount in (container as Map)['Mounts'] as List)
          if ((mount as Map)['Destination'] == '/run/smtp.password') mount,
    ];
    expect(mount, containsPair('RW', false));
    expect('${mount['Source']}', endsWith('/.private/smtp.password'));
    // A health check that is just starting cannot be read. The server can.
    final processes = await install.checked([
      ...['exec', '-T', 'correlia', 'sh', '-c'],
      'cat /proc/[0-9]*/cmdline /proc/[0-9]*/environ 2>/dev/null || true',
    ]);
    expect(processes, contains('/opt/correlia/bin/main'));
    expect(processes, contains('CORRELIA_SMTP_PASSWORD_FILE='));
    for (final (place, captured) in [
      ('metadata', '${inspected.stdout}'),
      ('rendered settings', await install.withMail(['config'])),
      ('logs', await install.withMail(['logs', '--no-log-prefix'])),
      ('processes', processes),
    ]) {
      expect(captured.contains(password), isFalse, reason: place);
    }
  }, timeout: _hangGuard);

  for (final busy in [18080, 18082]) {
    test(
      'either_port_collision_fails_without_partial_listener ($busy)',
      () async {
        final install = await EvaluationInstall.create();
        await install.prepare();
        final owner = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          busy,
        );
        addTearDown(owner.close);
        final accepted = StreamIterator(owner);
        final error = await install.compose(['up', '--wait']);
        expect(error.exitCode, isNot(0));
        expect('${error.stderr}', contains('127.0.0.1:$busy'));
        final client = await Socket.connect(owner.address, busy);
        expect(await accepted.moveNext(), isTrue);
        client.destroy();
        accepted.current.destroy();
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
