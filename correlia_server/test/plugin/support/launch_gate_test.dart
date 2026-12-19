@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:convert';
import 'dart:io';
import 'package:correlia_server/src/os/linux_libc.dart';
import 'package:test/test.dart';
import 'launch_gate.dart';
import 'natsdev.dart';
import '../../support/jetstream_inspector.dart';
import 'plugin_fixture_suite.dart';

void main() {
  test('stream_setup_held_when_its_launcher_dies', () async {
    const limit = Duration(minutes: 2);
    final server = await NatsTestServer.start(
      readyLimit: limit,
      stopLimit: limit,
    );
    addTearDown(server.close);
    final code = await orphanProbe(
      server.scratch,
      'stream',
      '${Directory.current.parent.path}/build/plugins/natsdev',
      [
        'stream',
        '--url',
        server.url.toString(),
        '--setup-limit',
        '120s',
        '--exit-on-stdin-close',
      ],
    );
    expect(code, anyOf('exit 0', 'exit 1'));
    final observer = await JetStreamInspector.connect(server.url);
    addTearDown(observer.close);
    await expectLater(
      observer.messages(),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'no stream',
          contains('10059'),
        ),
      ),
    );
  });
  for (final entry in {
    'connected': 'uncooperative_fixture_outlives_an_authorized_launch_s_parent',
    'pre': 'launcher_dies_after_authorizing_an_uncooperative_fixture',
  }.entries) {
    test(entry.value, () async {
      final dir = Directory.systemTemp.createTempSync('lease-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final suite = PluginFixtureSuite.create();
      addTearDown(suite.dispose);
      final fixture =
          (await suite.build()).binaries[PluginFixtureBinary.outputProduction]!;
      final pre = entry.key == 'pre';
      expect(
        await orphanProbe(dir, entry.key, fixture.path, [
          '--mode',
          pre ? 'ignore-stdin' : 'stall-handshake-leased',
        ]),
        'exit 98',
      );
      expect(File('${dir.path}/marker.entered').existsSync(), !pre);
      expect(
        File('${dir.path}/marker.exit').readAsStringSync(),
        pre ? 'lease-connect-failed' : 'lease-ended',
      );
    });
  }
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('gate-');
  });
  tearDown(() => dir.deleteSync(recursive: true));
  List<String> target() => [
    '-c',
    r'touch "$1"; printf x; cat',
    'sh',
    '${dir.path}/marker',
  ];
  test('kill_handle_taken_before_the_plugin_runs', () async {
    final order = <String>[];
    final gate = LaunchGate(
      openHandle: (pid) {
        final handle = Pidfd.open(pid);
        order.add('handle');
        return handle;
      },
      onAuthorize: () => order.add('go'),
    );
    final process = await gate.start('/bin/sh', target(), {});
    final out = process.stdout
        .map((bytes) {
          order.add('data');
          return bytes;
        })
        .transform(utf8.decoder)
        .join();
    final err = process.stderr.drain<void>();
    process.stdin.write('payload');
    await process.stdin.close();
    expect(await process.exitCode, 0);
    await err;
    expect(await out, 'xpayload');
    expect(order.take(3), ['handle', 'go', 'data']);
    expect(gate.signalled, isFalse);
  });
  test('kill_handle_cannot_be_taken', () async {
    final gate = LaunchGate(openHandle: (_) => throw StateError('injected'));
    await expectLater(
      gate.start('/bin/sh', target(), {}),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'failure',
          'kill handle not established',
        ),
      ),
    );
    expect(gate.status, 97);
    expect(gate.signalled, isFalse);
    expect(File('${dir.path}/marker').existsSync(), isFalse);
  });
  test('launch_gate_closed_without_authorization', () async {
    final gate = LaunchGate(authorize: false);
    final child = await gate.start('/bin/sh', target(), {});
    final drains = Future.wait([
      child.stdout.drain<void>(),
      child.stderr.drain<void>(),
    ]);
    await child.stdin.close();
    expect(await child.exitCode, 97);
    await drains;
    expect(File('${dir.path}/marker').existsSync(), isFalse);
  });
  test('test_process_dies_before_a_launch_is_authorized', () async {
    final result = await orphanProbe(dir, 'before', '/bin/sh', target());
    expect(result, 'exit 97');
    expect(File('${dir.path}/marker').existsSync(), isFalse);
  });
}

Future<String> orphanProbe(
  Directory dir,
  String stage,
  String executable,
  List<String> args,
) async {
  final suite = PluginFixtureSuite.create();
  addTearDown(suite.dispose);
  final probe =
      (await suite.build()).binaries[PluginFixtureBinary.gateOrphanProbe]!;
  final result = await Process.run(probe.path, [
    stage,
    dir.path,
    Platform.resolvedExecutable,
    'test/plugin/support/gate_launcher.dart',
    executable,
    ...args,
  ]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return (result.stdout as String).trim();
}
