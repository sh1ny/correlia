@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:async';
import 'dart:io';
import 'package:correlia_server/src/plugin/openssl_engine.dart';
import 'package:correlia_server/src/plugin/plugin_host.dart';
import 'package:correlia_server/src/plugin/plugin_rpc_connection.dart';
import 'package:grpc/grpc.dart';
import 'package:correlia_server/src/plugin_generated/correlia/plugin/v1/plugin.pbgrpc.dart'
    as v1;
import 'package:test/test.dart';
import 'conformance/controller_result.dart';
import 'support/launch_gate.dart';
import 'support/fixture_marker.dart';
import 'support/plugin_fixture_suite.dart';

void main() {
  const guard = Duration(minutes: 2);
  late StreamController<StdioChannel> channels;
  late PluginFixtureSuite suite;
  late String fixture;
  setUpAll(() async {
    suite = PluginFixtureSuite.create();
    fixture = (await suite.build())
        .binaries[PluginFixtureBinary.outputProduction]!
        .path;
  });
  tearDownAll(() => suite.dispose());
  late LaunchGate gate;
  late List<PluginPipe> done;
  late List<int> stdoutData, stderrData, handshake;
  late Completer<void> forwarded, deadline;
  Object? stdioError;
  setUp(() {
    gate = LaunchGate();
    channels = StreamController<StdioChannel>();
    done = [];
    stdoutData = [];
    stderrData = [];
    handshake = [];
    forwarded = Completer();
    stdioError = null;
    deadline = Completer();
  });
  PluginLaunchCore core({
    String? executable,
    List<String> args = const [],
    PluginProcessStarter? starter,
    Future<void> Function()? connected,
  }) {
    final cert = mintPluginIdentity();
    final core = PluginLaunchCore.forConformanceTesting(
      PluginHostConfig(
        executable: executable ?? fixture,
        arguments: args,
        identity: PluginClientIdentity(
          certificatePem: cert.certificatePem,
          privateKeyPem: cert.privateKeyPem,
        ),
        timeout: guard,
      ),
      PluginHostTestControls(
        processStarter: starter ?? gate.start,
        forceStop: gate.forceStop,
        startDeadline: deadline.future,
        beforeConnected: connected,
        outputObserver: (pipe, bytes) {
          if (bytes == null) {
            done.add(pipe);
            return;
          }
          switch (pipe) {
            case PluginPipe.handshake:
              handshake.addAll(bytes);
            case PluginPipe.stdout:
              stdoutData.addAll(bytes);
            case PluginPipe.stderr:
              stderrData.addAll(bytes);
          }
        },
        stdioObserver: (bytes, error) {
          if (bytes == null) {
            stdioError = error;
            forwarded.complete();
          } else {
            channels.add(decodeStdioData(bytes).channel);
          }
        },
      ),
    );
    return core;
  }

  test(
    'fixture leak-output-descendant holds both pipes through parent exit',
    () async {
      final marker = '${suite.scratchDirectory.path}/desc';
      final listener = await ServerSocket.bind(
        InternetAddress('$marker.sock', type: InternetAddressType.unix),
        0,
      );
      addTearDown(listener.close);
      final host = core(
        args: ['--mode', 'leak-output-descendant', '--marker', marker],
      );
      await host.start();
      final lease = await listener.first.timeout(guard);
      addTearDown(lease.destroy);
      await waitForMarker(File('$marker.entered'));
      await host.closeStdinForTest();
      expect(await host.exitCodeForTest, 0);
      expect(done, isEmpty);
      lease.destroy();
      await host.drainForTest(guard);
      await host.releaseWithoutShutdownForTest();
      expect(done, hasLength(2));
    },
  );

  for (final mode in [
    'controller-ignored',
    'controller-unimplemented',
    'ignore-cookie',
    'crash-on-eof',
    'extra-stdout',
    'plain-stderr',
    'plain-stderr-on-exit',
    'forwarded-stdout-live',
    'forwarded-stderr-live',
    'forwarded-both-live',
    'secret-in-log',
    'flood-stderr',
    'exit-after-health',
    'plain-stderr-on-deliver',
    'no-stdio',
    'stdio-failure',
  ]) {
    test('fixture $mode', () async {
      final marker = '${suite.scratchDirectory.path}/$mode';
      if (mode == 'exit-after-health') {
        expect((await Process.run('mkfifo', [marker])).exitCode, 0);
      }
      final host = core(
        args: ['--mode', mode, '--marker', marker],
        starter: (e, a, env) => gate.start(
          e,
          a,
          mode == 'ignore-cookie' ? {...env, 'CORRELIA_PLUGIN': 'wrong'} : env,
        ),
      );
      await host.start();
      try {
        final client = v1.PluginServiceClient(host.channel);
        if (mode.startsWith('controller-')) {
          final reply = host.requestControllerShutdownForTest(guard);
          if (mode == 'controller-ignored') {
            await reply;
          } else {
            await expectLater(
              reply,
              throwsA(
                isA<GrpcError>().having(
                  (e) => e.code,
                  'code',
                  StatusCode.unimplemented,
                ),
              ),
            );
          }
        }
        if (mode.startsWith('forwarded-')) {
          final seen = await channels.stream
              .take(mode == 'forwarded-both-live' ? 2 : 1)
              .toList()
              .timeout(guard);
          expect(
            seen,
            unorderedEquals([
              if (mode != 'forwarded-stderr-live') StdioChannel.stdout,
              if (mode != 'forwarded-stdout-live') StdioChannel.stderr,
            ]),
          );
        }
        if (mode == 'no-stdio' || mode == 'stdio-failure') {
          await forwarded.future.timeout(guard);
          expect(
            stdioError,
            isA<GrpcError>().having(
              (error) => error.code,
              'stdio response',
              mode == 'no-stdio'
                  ? StatusCode.unimplemented
                  : StatusCode.internal,
            ),
          );
        }
        if (mode == 'exit-after-health') {
          await client.checkHealth(v1.CheckHealthRequest());
          await File(marker).writeAsBytes([1]);
          expect(await host.exitCodeForTest, 0);
        }
        if ([
          'extra-stdout',
          'secret-in-log',
          'flood-stderr',
          'plain-stderr-on-deliver',
        ].contains(mode)) {
          final accepted = await client.configure(
            v1.ConfigureRequest(
              configJson: '{"subject":"alerts"}'.codeUnits,
              secrets: {'token': 'fixture-secret'.codeUnits}.entries,
            ),
          );
          expect(accepted.accepted, isTrue);
          if (mode == 'plain-stderr-on-deliver') {
            final request = v1.DeliverRequest.fromBuffer([8, 1]);
            await v1.OutputServiceClient(
              host.channel,
            ).deliver(Stream.value(request)).single;
          }
        }
      } finally {
        await host.closeStdinForTest();
        expect(await host.exitCodeForTest, mode == 'crash-on-eof' ? -9 : 0);
        await host.drainForTest(guard);
        await forwarded.future;
        await host.releaseWithoutShutdownForTest();
      }
      if (mode.startsWith('controller-')) {
        expect(File('$marker.count').readAsLinesSync(), ['shutdown']);
      }
      if (mode == 'extra-stdout') expect(stdoutData, isNotEmpty);
      if (mode.startsWith('plain-stderr')) {
        expect(String.fromCharCodes(stderrData), contains('plain'));
      }
      if (mode == 'secret-in-log') {
        expect(String.fromCharCodes(stderrData), contains('fixture-secret'));
      }
      if (mode == 'flood-stderr') {
        expect(stderrData.length, greaterThan(1024 * 1024));
      }
    });
  }
  for (final mode in [
    'partial-stdout-exit',
    'crash-on-cookie',
    'close-stdout-stay',
    'silent-stay',
    'partial-stdout-stay',
    'fake-handshake-violation',
    'secret-handshake',
  ]) {
    test('raw fixture $mode', () async {
      final marker = '${suite.scratchDirectory.path}/$mode';
      final stay = mode.endsWith('-stay');
      gate = LaunchGate(leasePath: stay ? '$marker.sock' : null);
      final child = await gate.start(fixture, [
        '--mode',
        mode,
        '--marker',
        marker,
        if (stay) ...['--lease', gate.leasePath!],
      ], {});
      final out = child.stdout.expand((bytes) => bytes).toList(),
          err = child.stderr.expand((bytes) => bytes).toList();
      if (stay) {
        await gate.accepted;
        await waitForMarker(File('$marker.entered'));
        gate.releaseLease();
      }
      await child.stdin.close();
      expect(
        await gate.reaped,
        stay
            ? 98
            : mode == 'crash-on-cookie'
            ? -9
            : mode == 'partial-stdout-exit'
            ? 1
            : 0,
      );
      final bytes = await out;
      final errors = await err;
      if (mode.startsWith('partial')) {
        expect(bytes, 'bad'.codeUnits);
      } else if (mode == 'fake-handshake-violation') {
        expect(errors, isNotEmpty);
        expect(bytes, isNotEmpty);
      } else if (mode == 'secret-handshake') {
        expect(String.fromCharCodes(bytes), contains('fixture-secret'));
      } else {
        expect(bytes, isEmpty);
      }
    });
  }

  test('only the cookie changes in a wrong-cookie launch', () async {
    final host = core();
    final launch = await host.prepareLaunchForTesting();
    try {
      expect(
        launch.environment.keys,
        unorderedEquals([
          'CORRELIA_PLUGIN',
          'PLUGIN_PROTOCOL_VERSIONS',
          'PLUGIN_UNIX_SOCKET_DIR',
          'PLUGIN_CLIENT_CERT',
        ]),
      );
      expect(launch.environment['CORRELIA_PLUGIN'], 'correlia.plugin.v1');
      expect(launch.environment['PLUGIN_PROTOCOL_VERSIONS'], '1');
      expect(launch.arguments.last, fixture);
      expect(launch.wrongCookie, {
        ...launch.environment,
        'CORRELIA_PLUGIN': 'wrong-cookie',
      });
    } finally {
      await host.releaseWithoutShutdownForTest();
    }
    expect(
      Directory(launch.environment['PLUGIN_UNIX_SOCKET_DIR']!).existsSync(),
      isFalse,
    );
  });
  test('failed handshake keeps both pipes through stdin-only shutdown', () async {
    final host = core(
      executable: '/bin/sh',
      args: [
        '-c',
        r'''printf 'early' >&2; printf 'invalid\nextra'; cat >/dev/null; printf 'late' >&2''',
      ],
    );
    await expectLater(host.start(), throwsA(isA<PluginStartupException>()));
    await host.closeStdinForTest();
    expect(await host.exitCodeForTest, 0);
    await host.drainForTest(guard);
    await host.releaseWithoutShutdownForTest();
    expect(done, unorderedEquals([PluginPipe.stdout, PluginPipe.stderr]));
    expect(String.fromCharCodes(stderrData), 'earlylate');
    expect(String.fromCharCodes(handshake), 'invalid\n');
    expect(String.fromCharCodes(stdoutData), 'extra');
    expect(gate.signalled, isFalse);
  });
  test(
    'controller dispatch is one-shot and release sends no second request',
    () async {
      final host = core();
      await host.start();
      try {
        await host.requestControllerShutdownForTest(guard);
      } on GrpcError catch (e) {
        expect(controllerAnswerLost(e), isTrue, reason: '$e');
      }
      await expectLater(
        host.requestControllerShutdownForTest(guard),
        throwsStateError,
      );
      expect(await host.exitCodeForTest, 0);
      await host.closeStdinForTest();
      await forwarded.future;
      await host.drainForTest(guard);
      await host.releaseWithoutShutdownForTest();
      expect(await host.exitCodeForTest, 0);
      expect(gate.signalled, isFalse);
    },
  );
  test('forced reap uses only the pinned handle', () async {
    final host = core();
    await host.start();
    expect(await host.killAndReapForTest(), -9);
    await host.drainForTest(guard);
    await forwarded.future;
    await host.releaseWithoutShutdownForTest();
    expect(gate.signalled, isTrue);
    expect(await host.exitCodeForTest, -9);
  });
  for (final stage in ['process', 'connection']) {
    test('a late $stage is handed back before release', () async {
      final entered = Completer<void>(), release = Completer<void>();
      Future<void> block() {
        entered.complete();
        return release.future;
      }

      final host = core(
        starter: (e, a, env) async {
          if (stage == 'process') await block();
          return gate.start(e, a, env);
        },
        connected: stage == 'connection' ? block : null,
      );
      final failed = expectLater(
        host.start(),
        throwsA(isA<PluginStartupException>()),
      );
      await entered.future;
      deadline.complete();
      await failed;
      release.complete();
      if (stage == 'process') {
        await host.lateCleanupForTest;
        expect(await gate.reaped, -9);
      } else {
        expect(await host.lateConnectionForTest, isNotNull);
        await host.closeStdinForTest();
        expect(await host.exitCodeForTest, 0);
        await forwarded.future;
      }
      await host.drainForTest(guard);
      await host.releaseWithoutShutdownForTest();
      expect(done, unorderedEquals([PluginPipe.stderr, PluginPipe.stdout]));
    });
  }
  test('injected drain deadline cancels without inventing pipe ends', () async {
    final host = core();
    await host.start();
    await expectLater(
      host.drainForTest(guard, trigger: Future.value()),
      throwsA(isA<TimeoutException>()),
    );
    expect(done, isEmpty);
    await host.killAndReapForTest();
    await host.releaseWithoutShutdownForTest();
  });
}
