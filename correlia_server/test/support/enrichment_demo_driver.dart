import 'dart:async';
import 'dart:io';

import '../../tool/demo/enrichment_demo.dart';
import '../../tool/demo/run_directory.dart';

Future<void> main(List<String> args) async {
  final scenario = args.single;
  final stopBrokerAtCompletion = scenario == 'before-stop';
  final stopServerAtCompletion = scenario == 'server-before-stop';
  final stopServerAtEnter = scenario == 'server-on-enter';
  final refuseSignIn = scenario == 'refused-sign-in';
  final check =
      stopBrokerAtCompletion || stopServerAtCompletion || refuseSignIn;
  final notification = Completer<void>();
  StreamSubscription<ProcessSignal>? signal;
  DemoChild? activeServer;
  DemoChild? delayedServer;

  Future<void> loseBroker(DemoChild broker) async {
    await broker.closeInput();
    final code = await broker.exited;
    if (code != 0) {
      throw StateError('Expected a clean, unrequested broker exit, got $code');
    }
    stdout.writeln('Fixture broker stopped on unrequested EOF.');
  }

  Future<void> loseServer(DemoChild child) async {
    delayedServer = child;
    await child.closeInput();
    final code = await child.exited;
    if (code != 0) {
      throw StateError(
        'Expected a clean, unrequested Serverpod exit, got $code',
      );
    }
    stdout.writeln('Fixture Serverpod stopped on unrequested EOF.');
  }

  try {
    if (stopServerAtEnter) {
      signal = ProcessSignal.sigusr1.watch().listen((_) {
        unawaited(activeServer!.closeInput());
      });
    }
    await runEnrichmentDemo(
      check ? ['--check'] : [],
      beforeBrokerStopForTest: stopBrokerAtCompletion ? loseBroker : null,
      beforeServerStopForTest: stopServerAtCompletion ? loseServer : null,
      typedCodeForTest: refuseSignIn ? _otherCode : null,
      limitForTest: switch (scenario) {
        // Five minutes less than the Real Chrome test's own guard.
        'viewer' => const Duration(minutes: 20),
        'viewer-expired' => Duration.zero,
        _ => null,
      },
      serverExitForTest: (child) async {
        activeServer = child;
        final code = await child.exited;
        if (identical(delayedServer, child)) await notification.future;
        return code;
      },
      brokerExitForTest: (broker) async {
        if (scenario == 'while-waiting') {
          signal = ProcessSignal.sigusr1.watch().listen((_) {
            unawaited(loseBroker(broker));
          });
        }
        final code = await broker.exited;
        if (stopBrokerAtCompletion) await notification.future;
        return code;
      },
    );
  } finally {
    notification.complete();
    await signal?.cancel();
  }
}

/// A code of the right shape that cannot be the mailed one.
String _otherCode(String code) =>
    '${(int.parse(code) + 1) % 1000000}'.padLeft(6, '0');
