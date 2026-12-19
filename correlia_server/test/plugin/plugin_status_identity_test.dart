@Tags(['plugin'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:io';

import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';
import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../support/storage_budget.dart';
import 'support/plugin_fixture_suite.dart';
import 'support/launch_scenario.dart';
import 'plugin_supervision_test.dart' show waitForStoppedThreads;

void main() {
  withServerpod(
    'pinned status',
    (builder, _) {
      late PluginFixtureSuite suite;
      late File source;
      late LaunchScenario f;
      late Session session;
      const v = '1.0.0', reported = ['--report-version=1.0.1'];
      setUpAll(() async {
        suite = PluginFixtureSuite.create();
        source = (await suite.build())
            .binaries[PluginFixtureBinary.outputProduction]!;
      });
      tearDownAll(() => suite.dispose());
      setUp(() async {
        session = builder.build();
        await initializeIngestSchema(session);
        for (final table in [
          'outbox',
          'plugin_definition_health',
          'plugin_instance_status',
          'ingest_active_config',
          'ingest_config_snapshot',
          'ingest_secret_commitment',
          'secret_record',
        ]) {
          await session.db.deleteFixtureRows(table);
        }
        f = LaunchScenario(session, source, [])..install(v);
      });
      Future<void> released(String digest) async {
        final watch = Stopwatch()..start();
        while (watch.elapsed < launchGuard) {
          final row = (await session.db.unsafeQuery(
            'SELECT status FROM outbox WHERE definition_digest=@digest',
            parameters: QueryParameters.named({'digest': digest}),
          )).single;
          if (row.first == 'delivered') return;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fail('not delivered: ${f.log}');
      }

      test('status_identity_through_an_instance_s_life', () async {
        final digest = await f.queue(v);
        final starts = <List<Object?>>[];
        final supervisor = await f.start(
          args: reported,
          clock: () => DateTime.utc(2090),
          autoStop: false,
          beforeLaunch: (_) async {
            starts.add(await f.status(digest, states: {'starting'}));
          },
        );
        try {
          final first = await f.status(digest);
          expect(first.take(3), ['ready', 'fixture', '1.0.1']);
          expect(starts.single.take(4), ['starting', 'output-nats', v, null]);
          expect(
            Process.killPid(first[3] as int, ProcessSignal.sigkill),
            isTrue,
          );
          expect((await f.status(digest, states: {'backoff'})).take(4), [
            'backoff',
            'output-nats',
            v,
            null,
          ]);
          await session.db.unsafeSimpleExecute(
            'UPDATE plugin_definition_health SET "nextStartAt"=NULL',
          );
          expect((await f.status(digest, states: {'ready'})).take(3), [
            'ready',
            'fixture',
            '1.0.1',
          ]);
          expect(starts.last.take(4), ['starting', 'output-nats', v, null]);
        } finally {
          await supervisor.stop();
        }
        expect((await f.status(digest, states: {'stopped'})).take(4), [
          'stopped',
          'output-nats',
          v,
          null,
        ]);
      });
      test('stopped_after_a_failed_removal', () async {
        final digest = await f.queue(v);
        final entered = Completer<void>(), trigger = Completer<void>();
        var failed = false;
        final supervisor = await f.start(
          args: reported,
          autoStop: false,
          grace: () {
            entered.complete();
            return trigger.future;
          },
          beforeRemovalWrite: () {
            failed = true;
            throw StateError('injected removal write failure');
          },
        );
        Future<void>? stopping;
        try {
          final row = await f.status(digest);
          expect(row.take(3), ['ready', 'fixture', '1.0.1']);
          final pid = row[3] as int;
          expect(Process.killPid(pid, ProcessSignal.sigstop), isTrue);
          await waitForStoppedThreads(pid);
          stopping = supervisor.stop();
          await entered.future.timeout(launchGuard);
          trigger.complete();
          await expectLater(stopping, throwsStateError);
          expect(failed, isTrue);
          expect(
            f.log,
            contains(allOf(contains('pid=$pid '), contains('forced=true'))),
          );
          expect(Directory('/proc/$pid').existsSync(), isFalse);
          expect(await f.status(digest, states: {'stopped'}), [
            'stopped',
            'output-nats',
            v,
            null,
            'plugin_forced_stop',
          ]);
        } finally {
          if (!trigger.isCompleted) trigger.complete();
          if (stopping == null) await supervisor.stop();
        }
      });
      test('queued_work_finished_right_after_admission', () async {
        final digest = await f.queue(v);
        final entered = Completer<void>(), release = Completer<void>();
        var passed = false;
        await f.start(
          beforeLaunch: (stop) {
            entered.complete();
            return Future.any([release.future, stop]);
          },
          afterVerify: () async {
            passed = true;
          },
        );
        await entered.future.timeout(launchGuard);
        final other = await f.start(host: 'other');
        await f.deliver(other);
        await released(digest);
        release.complete();
        expect((await f.status(digest, states: {'stopped'})).take(4), [
          'stopped',
          'output-nats',
          v,
          null,
        ]);
        expect(passed, isFalse);
      });
      test('nul_in_opaque_plugin_config', () async {
        final first = await f.queue(v, opaque: '\u0000');
        final healthy = await f.queue(v, append: true);
        await f.start();
        await f.ready(first, f.version(v));
        await f.ready(healthy, f.version(v));
      });
      test('waiting_row_keeps_the_pinned_identity', () async {
        final pins = <String, String>{};
        for (var i = 0; i < 5; i++) {
          final name = '1.0.$i';
          if (i != 0) f.install(name);
          pins[await f.queue(name, append: i > 0)] = name;
        }
        final never = Completer<void>();
        await f.start(beforeLaunch: (stop) => Future.any([never.future, stop]));
        final last = (pins.keys.toList()..sort()).last;
        expect((await f.status(last, states: {'waiting'})).take(4), [
          'waiting',
          'output-nats',
          pins[last],
          null,
        ]);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['plugin'],
  );
}
