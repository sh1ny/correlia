@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'support/launch_gate.dart';
import 'support/natsdev.dart';
import 'support/plugin_process_identity.dart';

void main() {
  const limit = Duration(minutes: 2);
  List<String> command(int pid) =>
      File('/proc/$pid/cmdline').readAsStringSync().split('\x00');
  test('broker_token_kept_out_of_process_arguments', () async {
    const token = 'broker_private_canary';
    final waits = <String, Duration>{};
    final server = await NatsTestServer.start(
      token: token,
      readyLimit: limit,
      stopLimit: limit,
      deadline: (stage, duration) {
        waits[stage] = duration;
        return Completer<void>().future;
      },
    );
    addTearDown(server.close);
    final barrier = await ServerSocket.bind(
      InternetAddress(
        '${server.scratch.path}/barrier',
        type: InternetAddressType.unix,
      ),
      0,
    );
    addTearDown(barrier.close);
    final gate = LaunchGate();
    final setup = server.createStream(
      token: token,
      setupLimit: limit,
      gate: gate,
      barrier: barrier.address.address,
    );
    final peer = await barrier.first.timeout(limit);
    addTearDown(peer.destroy);
    final serve = command(server.pid), stream = command(gate.child.pid);
    expect(serve, containsAll(['serve', '--ready-limit', '--stop-limit']));
    expect(
      stream,
      containsAll(['stream', '--setup-limit', '--exit-on-stdin-close']),
    );
    for (final (cmd, flag) in [
      (serve, '--ready-limit'),
      (serve, '--stop-limit'),
      (stream, '--setup-limit'),
    ]) {
      expect(cmd[cmd.indexOf(flag) + 1], '120000000us');
      expect(cmd.join(), isNot(contains(token)));
    }
    peer.add([1]);
    await peer.flush();
    await setup;
    expect(gate.status, 0);
    await server.close();
    expect(waits, {'ready': limit, 'setup': limit, 'stop': limit});
  });
  test(
    'bad token fails setup after reap without leaking either token',
    () async {
      const token = 'real-private-broker', wrong = 'wrong-private-broker';
      final server = await NatsTestServer.start(
        token: token,
        readyLimit: limit,
        stopLimit: limit,
      );
      addTearDown(server.close);
      final gate = LaunchGate();
      await expectLater(
        server.createStream(token: wrong, setupLimit: limit, gate: gate),
        throwsA(
          isA<NatsStartupException>().having(
            (e) => e.message,
            'setup',
            allOf(
              contains('stream setup'),
              isNot(contains(wrong)),
              isNot(contains(token)),
            ),
          ),
        ),
      );
      expect(gate.status, isNot(0));
      for (final log
          in server.scratch
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.log'))) {
        expect(
          log.readAsStringSync(),
          isNot(anyOf(contains(token), contains(wrong))),
        );
      }
    },
  );
  test('failed pin and failed startup both observe the exit', () async {
    for (final pin in [true, false]) {
      final gate = pin
          ? LaunchGate(openHandle: (_) => throw StateError('no handle'))
          : LaunchGate();
      var reached = false;
      await expectLater(
        NatsTestServer.start(
          gate: gate,
          readyLimit: limit,
          stopLimit: limit,
          afterReady: () {
            reached = true;
            throw StateError('after ready');
          },
        ),
        throwsA(
          isA<NatsStartupException>().having(
            (e) => e.message,
            'reason',
            contains(pin ? 'kill handle not established' : 'after ready'),
          ),
        ),
      );
      expect(reached, !pin);
      expect(gate.status, pin ? 97 : 0);
      expect(gate.signalled, isFalse);
    }
  });
  test(
    'ordinary and clustered helper defaults are independent of broker defaults',
    () async {
      for (final clustered in [false, true]) {
        final waits = <String, Duration>{};
        final server = await NatsTestServer.start(
          tls: clustered,
          advertiseAlternate: clustered ? '127.0.0.1:12345' : null,
          deadline: (stage, limit) {
            waits[stage] = limit;
            return Completer<void>().future;
          },
        );
        addTearDown(server.close);
        expect(command(server.pid), isNot(contains('--ready-limit')));
        await server.close();
        expect(waits, {
          'ready': Duration(seconds: clustered ? 90 : 15),
          'stop': const Duration(seconds: 5),
        });
      }
    },
  );
  test('injected setup deadline releases the held child', () async {
    final fired = Completer<void>();
    final gate = LaunchGate();
    final server = await NatsTestServer.start(
      readyLimit: limit,
      stopLimit: limit,
      deadline: (stage, _) =>
          stage == 'setup' ? fired.future : Completer<void>().future,
    );
    addTearDown(server.close);
    final barrier = await ServerSocket.bind(
      InternetAddress(
        '${server.scratch.path}/hold',
        type: InternetAddressType.unix,
      ),
      0,
    );
    addTearDown(barrier.close);
    final failed = expectLater(
      server.createStream(
        gate: gate,
        barrier: barrier.address.address,
        setupLimit: limit,
      ),
      throwsA(isA<NatsStartupException>()),
    );
    final peer = await barrier.first.timeout(limit);
    addTearDown(peer.destroy);
    fired.complete();
    await failed;
    expect(gate.status, isNotNull);
    expect(gate.signalled, isFalse);
  });
  const driver = 'test/plugin/support/natsdev_test_driver.dart';

  test('test_owned_server', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      driver,
      'owned',
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    final output = jsonDecode(result.stdout as String) as Map<String, Object?>;
    final uri = Uri.parse(output['url']! as String);
    expect(uri.host, '127.0.0.1');
    expect(uri.port, greaterThan(0));
    expect(Directory(output['storage']! as String).existsSync(), isFalse);
    final identity = PluginProcessIdentity(
      pid: output['pid']! as int,
      startTime: output['startTime']! as int,
    );
    expect(identity.isLive, isFalse);
  }, tags: ['plugin']);

  test('server_fails_to_start', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      driver,
      'failure',
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(result.stdout, contains('NATS startup'));
    expect(result.stdout, contains('NATS storage:'));
    expect(result.stdout, contains('not-a-directory'));
    expect(result.stdout, isNot(contains('broker-private-canary')));
  }, tags: ['plugin']);
}
