import 'dart:async';
import 'dart:io';

import '../../tool/demo/enrichment_demo.dart';
import '../../tool/demo/run_directory.dart';

Future<void> main(List<String> args) async {
  final check = args.single == 'before-stop';
  final notification = Completer<void>();
  StreamSubscription<ProcessSignal>? signal;

  Future<void> loseBroker(DemoChild broker) async {
    await broker.closeInput();
    final code = await broker.exited;
    if (code != 0) {
      throw StateError('Expected a clean, unrequested broker exit, got $code');
    }
    stdout.writeln('Fixture broker stopped on unrequested EOF.');
  }

  try {
    await runEnrichmentDemo(
      check ? ['--check'] : [],
      beforeBrokerStopForTest: check ? loseBroker : null,
      brokerExitForTest: (broker) async {
        if (!check) {
          signal = ProcessSignal.sigusr1.watch().listen((_) {
            unawaited(loseBroker(broker));
          });
        }
        final code = await broker.exited;
        if (check) await notification.future;
        return code;
      },
    );
  } finally {
    notification.complete();
    await signal?.cancel();
  }
}
