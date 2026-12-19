@Tags(['plugin'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/ingest/ingest_startup.dart';
import 'package:correlia_server/src/ingest/ingest_test_gates.dart';
import 'package:correlia_server/src/ingest/ingest_workers.dart';
import 'package:correlia_server/src/output/delivery_permit.dart';
import 'package:correlia_server/src/output/output_relay.dart';
import 'package:correlia_server/src/output/plugin_output_router.dart';
import 'package:correlia_server/src/plugin/output_plugin_connection.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_server/src/plugin/install/lockfile.dart';
import 'package:correlia_server/src/plugin/plugin_supervisor.dart';
import 'package:correlia_server/src/plugin/slot_scheduler.dart';
import 'package:correlia_server/src/plugin/supervision_policy.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../support/private_flat_plugin.dart';
import '../support/secret_fixture.dart';
import 'support/plugin_fixture_support.dart';
import 'support/launch_scenario.dart';
import '../unit/plugin/install/fixture.dart' as disk;
import 'package:correlia_server/src/plugin/install/command.dart';
import 'package:correlia_server/src/plugin/plugin_executable.dart';
import '../support/storage_budget.dart';

const output = '22222222-2222-4222-8222-222222222222';

void main() {
  withServerpod(
    'plugin supervision through worker lifecycle',
    (builder, _) {
      late PluginFixtureSuite suite;
      late PluginFixtureBuild build;
      late Directory testDirectory;
      late File executable;
      late IngestBootstrap bootstrap;
      late Session session;
      IngestWorkers? workers;
      final supervisorLog = <String>[];
      final statusHistory = <String>[];

      setUpAll(() async {
        suite = PluginFixtureSuite.create();
        build = await suite.build();
      });
      tearDownAll(() => suite.dispose());
      setUp(() async {
        supervisorLog.clear();
        statusHistory.clear();
        testDirectory = createPrivateTree();
        executable = await build.binaries[PluginFixtureBinary.outputProduction]!
            .copy('${testDirectory.path}/fixture');
        await Process.run('chmod', ['700', executable.path]);
        final digest = sha256
            .convert(await executable.readAsBytes())
            .toString();
        bootstrap = IngestBootstrap.parse(
          {
            'format_version': 1,
            'revision': 1,
            'sources': <Object>[],
            'outputs': [
              {
                'id': output,
                'kind': 'plugin',
                'plugin': 'fixture',
                'sha256': digest,
                'config': {'subject': 'alerts'},
                'secret_refs': {'token': 'token'},
              },
            ],
          },
          {
            'token': {
              'bytes': base64Url
                  .encode(utf8.encode('fixture-secret'))
                  .replaceAll('=', ''),
            },
          },
          runMode: 'test',
          pluginCommitment: testSecretStore.commitments.plugin,
        );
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
          'ingest_source_credential',
        ]) {
          await session.db.deleteFixtureRows(table);
        }
        await IngestConfigRepository(
          session,
          secretStore: testSecretStore,
        ).publish(bootstrap);
        final definition = bootstrap.outputs.single as PluginIngestOutput;
        await session.db.seedStorageExecute(
          '''INSERT INTO outbox
        (created_at,delivery_id,event_observed_at,event_id,event_disposition,output_id,
         config_snapshot_id,payload,output_kind,definition_digest)
        VALUES (now(),gen_random_uuid(),now(),gen_random_uuid(),'ready',CAST(@output AS uuid),
         @snapshot,decode('7b7d','hex'),'plugin',@digest)''',
          parameters: QueryParameters.named({
            'output': output,
            'snapshot': bootstrap.snapshotId,
            'digest': definition.definitionDigest,
          }),
        );
      });
      tearDown(() async {
        await workers?.stop();
        await testDirectory.delete(recursive: true);
        workers = null;
      });

      Future<void> startWorker({
        bool releaseRelay = false,
        String? pluginDirectory,
      }) async {
        final gate = '${testDirectory.path}/relay-gate';
        if (releaseRelay) await File(gate).writeAsString('open');
        final startup =
            IngestStartup(
                pod: session.serverpod,
                role: ProcessRole.worker,
                runMode: 'test',
                environment: {
                  'CORRELIA_PLUGIN_DIR': pluginDirectory ?? testDirectory.path,
                },
              )
              ..bootstrap = bootstrap
              ..resolver = testSecretResolver(session)
              ..ready = true;
        workers = IngestWorkers(
          pod: session.serverpod,
          startup: startup,
          runMode: 'test',
          gates: IngestTestGates.fromEnvironment('test', {
            'CORRELIA_TEST_RELAY_ACQUIRE_GATE': gate,
          }),
          log: supervisorLog.add,
        );
        await workers!.start();
      }

      Future<List<Object?>> waitForStatus(
        bool Function(List<Object?>) accept,
      ) async {
        final watch = Stopwatch()..start();
        while (watch.elapsed < const Duration(minutes: 2)) {
          final rows = await session.db.unsafeQuery(
            '''SELECT state,"pluginName","pluginVersion",pid,"heartbeatAt","lastErrorClass",version
          FROM plugin_instance_status WHERE "outputId"=@output ORDER BY id DESC LIMIT 1''',
            parameters: QueryParameters.named({'output': output}),
          );
          if (rows.isNotEmpty) {
            final row = rows.single.toList();
            final observation =
                'state=${row[0]} pid=${row[3]} lastErrorClass=${row[5]} version=${row[6]}';
            if (!statusHistory.contains(observation)) {
              statusHistory.add(observation);
            }
            if (accept(row)) return row;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fail(
          'Worker did not publish the expected plugin status before the hang '
          'guard: status=$statusHistory log=$supervisorLog',
        );
      }

      Future<void> waitForFile(File file) async {
        final found = Completer<void>();
        final subscription = file.parent.watch().listen((_) {
          if (file.existsSync() && !found.isCompleted) found.complete();
        });
        try {
          if (!await file.exists()) {
            await found.future.timeout(const Duration(minutes: 2));
          }
        } finally {
          await subscription.cancel();
        }
      }

      Future<void> waitForDelivery(String digest) async {
        final watch = Stopwatch()..start();
        while (watch.elapsed < const Duration(seconds: 45)) {
          final rows = await session.db.unsafeQuery(
            "SELECT status FROM outbox WHERE definition_digest=@digest",
            parameters: QueryParameters.named({'digest': digest}),
          );
          if (rows.isNotEmpty && rows.every((row) => row[0] == 'delivered')) {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final outbox = await session.db.unsafeQuery(
          '''SELECT status,delivery_id::text,claim_id::text,
        attempt_count,next_attempt_at,lease_until FROM outbox WHERE definition_digest=@digest''',
          parameters: QueryParameters.named({'digest': digest}),
        );
        final attempts = await session.db.unsafeQuery(
          '''SELECT "deliveryId"::text,"attemptNumber",
        outcome,"errorClass","startedAt","finishedAt" FROM delivery_attempts ORDER BY id''',
        );
        final statuses = await session.db.unsafeQuery(
          '''SELECT "hostInstanceId",state,pid,
        "restartCount","crashesInWindow","lastErrorClass","heartbeatAt"
        FROM plugin_instance_status WHERE "definitionDigest"=@digest''',
          parameters: QueryParameters.named({'digest': digest}),
        );
        final health = await session.db.unsafeQuery(
          '''SELECT "hostInstanceId","backoffStep",
        "nextStartAt",circuit,"nextProbeAt","lastErrorClass" FROM plugin_definition_health
        WHERE "definitionDigest"=@digest''',
          parameters: QueryParameters.named({'digest': digest}),
        );
        fail(
          'Plugin intent was not delivered before the deadline; '
          'outbox=${outbox.map((row) => row.toColumnMap()).toList()}; '
          'attempts=${attempts.map((row) => row.toColumnMap()).toList()}; '
          'status=${statuses.map((row) => row.toColumnMap()).toList()}; '
          'health=${health.map((row) => row.toColumnMap()).toList()}',
        );
      }

      Future<IngestStartup> realStartup({
        String plugin = 'fixture',
        String? pluginDirectory,
        void Function(String)? onRead,
      }) async {
        final key = File('${testDirectory.path}/key')
          ..writeAsStringSync('A' * 43);
        expect((await Process.run('chmod', ['600', key.path])).exitCode, 0);
        final config = File('${testDirectory.path}/config')
          ..writeAsStringSync(
            jsonEncode({
              'format_version': 2,
              'revision': 2,
              'sources': <Object>[],
              'outputs': [
                {
                  'id': output,
                  'kind': 'plugin',
                  'plugin': plugin,
                  'sha256': sha256
                      .convert(executable.readAsBytesSync())
                      .toString(),
                  'config': {'subject': 'alerts'},
                  'secret_refs': {'token': 'token'},
                },
              ],
            }),
          );
        final startup = IngestStartup(
          pod: session.serverpod,
          role: ProcessRole.worker,
          runMode: 'test',
          environment: {
            'CORRELIA_PLUGIN_DIR': pluginDirectory ?? testDirectory.path,
            'CORRELIA_INGEST_CONFIG': config.path,
            'CORRELIA_SECRET_KEY_FILE': key.path,
          },
          onLockfileAccessForTest: onRead,
        );
        await startup.start();
        addTearDown(startup.stop);
        return startup;
      }

      Future<void> launchPublished(IngestStartup startup) async {
        final input = startup.bootstrap!;
        final definition = input.outputs.single as PluginIngestOutput;
        await session.db.seedStorageExecute(
          'UPDATE outbox SET config_snapshot_id=@snapshot, definition_digest=@digest',
          parameters: QueryParameters.named({
            'snapshot': input.snapshotId,
            'digest': definition.definitionDigest,
          }),
        );
        workers = IngestWorkers(
          pod: session.serverpod,
          startup: startup,
          runMode: 'test',
          gates: IngestTestGates.fromEnvironment('test', {
            'CORRELIA_TEST_RELAY_ACQUIRE_GATE':
                '${testDirectory.path}/relay-gate',
          }),
          log: supervisorLog.add,
        );
        await workers!.start();
        final row = await waitForStatus(
          (row) => row[0] == 'ready' || row[5] != null,
        );
        expect(row[0], 'ready', reason: '$row');
        expect(row[3], isA<int>());
      }

      group('flat_root_with_parent_component', () {
        late Directory child;
        setUp(() {
          child = disk.directory('${testDirectory.path}/child');
        });

        Future<List<Object?>> launch(String path) async {
          await startWorker(pluginDirectory: path);
          return waitForStatus((row) => row[0] == 'ready' || row[5] != null);
        }

        test('format 1 launches the pinned executable', () async {
          final row = await launch('${child.path}/..');
          expect(row.first, 'ready', reason: '$row $supervisorLog');
          expect(Link('/proc/${row[3]}/exe').targetSync(), executable.path);
        });

        test('format 2 launches after startup validation', () async {
          final startup = await realStartup(
            pluginDirectory: '${child.path}/..',
          );
          await launchPublished(startup);
        });

        test('a link into a sibling with the same prefix is refused', () async {
          final root = disk.directory('${testDirectory.path}/plugins');
          final sibling = disk.directory('${testDirectory.path}/plugins-other');
          await executable.rename('${sibling.path}/fixture');
          Link('${root.path}/fixture').createSync('../plugins-other/fixture');
          final row = await launch('${child.path}/../plugins');
          expect(row[5], 'plugin_executable_rejected');
          expect(row[3], isNull);
          expect(supervisorLog, contains(contains('outside plugin directory')));
        });

        test('a writable component before .. is still checked', () async {
          disk.chmod(child, 0x1f8);
          final row = await launch('${child.path}/..');
          expect(row[5], 'plugin_executable_rejected');
          expect(row[3], isNull);
          expect(supervisorLog, contains(contains(child.path)));
        });
      });

      test('format_2_output_without_a_lockfile', () async {
        final startup = await realStartup();
        expect(startup.ready, isTrue);
        await launchPublished(startup);
      });
      test('format_2_file_named_like_the_old_lockfile_name', () async {
        const name = 'correlia-plugins.lock.json';
        executable = await executable.rename('${testDirectory.path}/$name');
        final manifest = File('${testDirectory.path}/$lockfileName')
          ..writeAsBytesSync(
            PluginLockfile([
              PluginEntry('output-nats', '1.0.0', {hostPlatform: 'a' * 64}),
            ]).bytes(),
          );
        expect(
          (await Process.run('chmod', ['600', manifest.path])).exitCode,
          0,
        );
        final opened = <String>[];
        final startup = await realStartup(plugin: name, onRead: opened.add);
        expect(opened, [manifest.path]);
        await launchPublished(startup);
        await workers!.stop();
        workers = null;
        manifest.writeAsStringSync('{}');
        await expectLater(
          realStartup(plugin: name, onRead: opened.add),
          throwsA(
            isA<BootstrapError>().having(
              (e) => e.toString(),
              'lockfile',
              contains(lockfileName),
            ),
          ),
        );
        expect(opened, [manifest.path, manifest.path]);
      });
      group('layout launch', () {
        late LaunchScenario f;
        const v = '1.0.0', next = '1.1.0';
        late File installed;
        setUp(() {
          f = LaunchScenario(session, executable, supervisorLog);
          installed = f.version(v);
        });
        Future<String> pin() async {
          f.install(v);
          return f.queue(v);
        }

        test('reported_version_differs_from_the_pin', () async {
          final digest = await pin();
          disk.chmod(installed, 0x1f8);
          await f.start(clock: () => DateTime.utc(2090));
          expect((await f.rejected(digest, 'writ')).sublist(1, 3), [
            'output-nats',
            v,
          ]);
          installed.deleteSync();
          f.install(v);
          await f.start(args: ['--report-version=1.0.1'], host: 'replacement');
          expect((await f.status(digest, host: 'replacement')).take(3), [
            'ready',
            'fixture',
            '1.0.1',
          ]);
        });
        test('versioned_executable_launches_from_the_layout', () async {
          final digest = await pin();
          await f.start();
          await f.ready(digest, installed);
        });
        test('historical_launch_with_no_lockfile', () async {
          final digest = await pin();
          f.manifest.deleteSync();
          await f.start();
          await f.ready(digest, installed);
        });
        void repinOther(File other) {
          f.manifest.writeAsBytesSync(
            PluginLockfile([
              PluginEntry('output-nats', v, {
                hostPlatform: sha256
                    .convert(other.readAsBytesSync())
                    .toString(),
              }),
            ]).bytes(),
          );
        }

        test('lockfile_and_binary_both_replaced', () async {
          final digest = await pin();
          installed.writeAsStringSync('changed');
          repinOther(installed);
          await f.start();
          await f.rejected(digest, 'checksum mismatch');
        });
        test('plugin_directory_parent_made_writable_after_startup', () async {
          final digest = await pin();
          final entered = Completer<void>(), release = Completer<void>();
          await f.start(
            beforeLaunch: (stop) {
              if (!entered.isCompleted) entered.complete();
              return Future.any([release.future, stop]);
            },
          );
          await entered.future.timeout(launchGuard);
          disk.chmod(f.parent, 0x1f8);
          release.complete();
          await f.rejected(digest, 'writ', component: f.parent.path);
        });
        for (final (testName, sub, rule) in [
          (
            'flat_link_into_a_leftover_staging_directory',
            '${stagingPrefix}abcdefghijklmnop',
            'staging',
          ),
          ('flat_link_into_a_writable_subdirectory', 'subdir', 'writ'),
        ]) {
          test(testName, () async {
            final dir = disk.directory('${f.path}/$sub');
            final target = executable.copySync('${dir.path}/output-nats');
            disk.chmod(target, 0x1c0);
            Link(f.flat.path).createSync('$sub/output-nats');
            final digest = await f.queue(null);
            if (sub == 'subdir') disk.chmod(dir, 0x1f8);
            await f.start();
            await f.rejected(digest, rule, component: dir.path, version: null);
          });
        }
        for (final (name, target) in [
          ('flat_link_to_an_executable_mode_lockfile', lockfileName),
          (
            'flat_link_to_an_executable_mode_install_lock_file',
            '.correlia-plugins.lock',
          ),
        ]) {
          test(name, () async {
            f.install(v);
            disk.chmod(File('${f.path}/$target'), 0x1c0);
            Link(f.flat.path).createSync(target);
            final digest = await f.queue(null);
            await f.start();
            await f.rejected(digest, 'lock', component: target, version: null);
          });
        }
        test('symbolic_link_inside_the_layout', () async {
          final digest = await pin();
          final dir = installed.parent.parent;
          final saved = dir.renameSync('${f.parent.path}/saved');
          Link(dir.path).createSync(saved.path);
          await f.start();
          await f.rejected(digest, 'directory', component: dir.path);
        });
        test('no_checksum_for_this_platform', () async {
          final digest = await pin();
          final other = pluginPlatforms.singleWhere((p) => p != hostPlatform);
          await expectLater(
            verifyPluginExecutable(f.path, 'output-nats', null, version: v),
            throwsA(
              isA<PluginExecutableRejected>().having(
                (e) => e.reason,
                'reason',
                contains('checksum'),
              ),
            ),
          );
          final snap = await IngestConfigRepository(session).activeSnapshot();
          final doc =
              jsonDecode(snap!['publicJson'] as String) as Map<String, Object?>;
          final definition =
              (doc['outputs'] as List<Object?>).single! as Map<String, Object?>;
          definition['checksums'] = {other: 'a' * 64};
          final changed = sha256Digest(definition);
          expect(changed, isNot(digest));
          await session.db.unsafeExecute(
            'UPDATE ingest_config_snapshot SET "publicJson"=@doc WHERE "snapshotId"=@id',
            parameters: QueryParameters.named({
              'doc': jsonEncode(doc),
              'id': snap['snapshotId'],
            }),
          );
          await session.db.unsafeExecute(
            'UPDATE outbox SET definition_digest=@digest',
            parameters: QueryParameters.named({'digest': changed}),
          );
          await f.start();
          await f.rejected(changed, 'checksum');
        });
        for (final problem in ['directory', 'mode', 'size']) {
          test('unsafe_directory_or_file_in_the_layout $problem', () async {
            final digest = await pin();
            switch (problem) {
              case 'directory':
                disk.chmod(installed.parent, 0x1f8);
              case 'mode':
                disk.chmod(installed, 0x180);
              case 'size':
                installed.openSync(mode: FileMode.append)
                  ..truncateSync(maxPluginBytes + 1)
                  ..closeSync();
            }
            final out = StringBuffer();
            expect(
              await runPluginCommand(
                ['verify', '--dir', f.path],
                {},
                out,
                StringBuffer(),
              ),
              1,
            );
            expect(out.toString(), contains('unsafe'));
            await f.start();
            await f.rejected(
              digest,
              problem == 'directory' ? 'writ' : 'executable',
            );
          });
        }
        for (final conflict in [true, false]) {
          test(
            conflict
                ? 'repair_with_a_conflicting_entry_between_check_and_start'
                : 'install_between_check_and_start',
            () async {
              final digest = await pin();
              final other = disk.file('${f.parent.path}/other', 'other');
              if (conflict) {
                repinOther(other);
              } else {
                f.manifest.deleteSync();
              }
              final entered = Completer<void>(), release = Completer<void>();
              await f.start(
                afterVerify: () {
                  entered.complete();
                  return release.future;
                },
              );
              try {
                await entered.future.timeout(launchGuard);
                final err = StringBuffer();
                expect(
                  await runPluginCommand(
                    [
                      'install',
                      '--dir',
                      f.path,
                      '--name',
                      'output-nats',
                      '--version',
                      v,
                      '--platform',
                      '$hostPlatform=${other.path}',
                    ],
                    {},
                    StringBuffer(),
                    err,
                  ),
                  1,
                );
                expect(err.toString(), contains(installed.path));
              } finally {
                release.complete();
              }
              await f.ready(digest, installed);
            },
          );
        }
        for (final flat in [false, true]) {
          test(
            flat
                ? 'format_2_and_format_3_work_for_one_plugin_drain_together'
                : 'old_version_drains_beside_the_new_one',
            () async {
              if (flat) {
                disk.chmod(executable.copySync(f.flat.path), 0x1c0);
              } else {
                f.install(v);
              }
              final old = await f.queue(flat ? null : v);
              final current = flat ? v : next;
              f.install(current);
              final fresh = await f.queue(current, append: true);
              final supervisor = await f.start();
              final p = await f.ready(old, flat ? f.flat : installed);
              expect(await f.ready(fresh, f.version(current)), isNot(p));
              await f.deliver(supervisor);
              await waitForDelivery(old);
              await waitForDelivery(fresh);
            },
          );
        }
        Future<List<Object?>> historical() async {
          final old = await pin();
          f.install(next);
          final fresh = await f.queue(next, append: true);
          final entered = Completer<void>(), release = Completer<void>();
          final supervisor = await f.start(
            beforeLaunch: (stop) {
              if (!entered.isCompleted) entered.complete();
              return Future.any([release.future, stop]);
            },
          );
          await entered.future.timeout(launchGuard);
          installed.writeAsStringSync('replacement');
          release.complete();
          final row = await f.rejected(old, 'checksum mismatch');
          await f.ready(fresh, f.version(next));
          await f.deliver(supervisor);
          await waitForDelivery(fresh);
          return row;
        }

        test(
          'historical refusal logs the rule and leaves current work deliverable',
          historical,
        );
        test('historical_version_rejected_at_its_next_launch', () async {
          final row = await historical();
          expect(row.sublist(1, 3), ['output-nats', v]);
        });
      }, timeout: const Timeout(Duration(minutes: 5)));
      test('pinned_executable_launches', () async {
        await startWorker();
        final row = await waitForStatus((row) => row[0] == 'ready');
        expect(row[0], 'ready');
        expect(row[3], isA<int>());
      });

      test('replaced_or_unsafe_executable', () async {
        await executable.writeAsString('replacement');
        await startWorker();
        final row = await waitForStatus(
          (row) => row[5] == 'plugin_executable_rejected',
        );
        expect(row[3], isNull);
        expect(row[0], 'backoff');
        expect(
          (await session.db.unsafeQuery(
            'SELECT attempt_count FROM outbox',
          )).single[0],
          0,
        );
      });

      test('group_writable_executable_is_rejected', () async {
        await Process.run('chmod', ['720', executable.path]);
        await startWorker();
        final row = await waitForStatus(
          (row) => row[5] == 'plugin_executable_rejected',
        );
        expect(row[3], isNull);
        expect(row[0], 'backoff');
        expect(
          (await session.db.unsafeQuery(
            'SELECT attempt_count FROM outbox',
          )).single[0],
          0,
        );
      });

      test('missing_executable_is_rejected', () async {
        await executable.delete();
        await startWorker();
        final row = await waitForStatus(
          (row) => row[5] == 'plugin_executable_rejected',
        );
        expect(row[3], isNull);
        expect(row[0], 'backoff');
      });

      test('executable_symlink_outside_plugin_directory_is_rejected', () async {
        final outside = await executable.copy(
          '${suite.scratchDirectory.path}-outside',
        );
        addTearDown(() => outside.delete());
        await executable.delete();
        await Link(executable.path).create(outside.path);
        await startWorker();
        final row = await waitForStatus(
          (row) => row[5] == 'plugin_executable_rejected',
        );
        expect(row[3], isNull);
        expect(row[0], 'backoff');
      });

      test('status_of_a_ready_plugin', () async {
        final started = DateTime.now().toUtc();
        await startWorker();
        final row = await waitForStatus((row) => row[0] == 'ready');
        expect(row[1], 'fixture');
        expect(row[2], '1.0');
        expect(row[3], isA<int>());
        expect((row[4] as DateTime).isBefore(started), isFalse);
      });

      test(
        'ready status records the version reported by the launched plugin',
        () async {
          const guard = Duration(minutes: 2);
          final supervisor = PluginSupervisor(
            runMode: 'test',
            connectionDeadlinesForTest: (start: guard, health: guard),
            launchArguments: const ['--report-version=1.0.1'],
            openSession: () =>
                session.serverpod.createSession(enableLogging: false),
            resolveSecret: testSecretResolver(session).resolve,
            pluginDirectory: testDirectory.path,
            hostInstanceId: 'version',
            log: supervisorLog.add,
          );
          try {
            await supervisor.start();
            final row = await waitForStatus(
              (row) => row[0] == 'ready' || row[0] == 'backoff',
            );
            expect(row[0], 'ready', reason: '$row $supervisorLog');
            expect(row[2], '1.0.1');
          } finally {
            await supervisor.stop();
          }
        },
        timeout: const Timeout(Duration(minutes: 5)),
      );

      test('a rebuild cannot replace the checked private copy', () async {
        const guard = Duration(minutes: 2);
        final copy = await privateFlatPluginCopy(
          source: testDirectory,
          name: 'fixture',
        );
        addTearDown(() => copy.directory.delete(recursive: true));
        expect(
          copy.digest,
          (await sha256.bind(executable.openRead()).first).toString(),
        );
        final entered = Completer<void>();
        final release = Completer<void>();
        final supervisor = PluginSupervisor(
          runMode: 'test',
          connectionDeadlinesForTest: (start: guard, health: guard),
          afterVerify: () async {
            if (!entered.isCompleted) entered.complete();
            await release.future;
          },
          openSession: () =>
              session.serverpod.createSession(enableLogging: false),
          resolveSecret: testSecretResolver(session).resolve,
          pluginDirectory: copy.directory.path,
          hostInstanceId: 'private-copy',
          log: supervisorLog.add,
        );
        try {
          await supervisor.start();
          await entered.future.timeout(guard);
          final next = await File(
            '${testDirectory.path}/new',
          ).writeAsString('not an executable');
          await next.rename(executable.path);
          release.complete();
          final row = await waitForStatus(
            (row) => row[0] == 'ready' || row[0] == 'backoff',
          );
          expect(row.take(3), [
            'ready',
            'fixture',
            '1.0',
          ], reason: '$row $supervisorLog');
        } finally {
          if (!release.isCompleted) release.complete();
          await supervisor.stop();
        }
      }, timeout: const Timeout(Duration(minutes: 5)));

      test('plugin_ignores_shutdown', () async {
        await startWorker();
        final ready = await waitForStatus((row) => row[0] == 'ready');
        String diagnostics() =>
            'log:\n${supervisorLog.join('\n')}\nstatus:\n${statusHistory.join('\n')}';
        expect(ready[5], isNull, reason: diagnostics());
        final pid = ready[3] as int;
        expect(
          Process.killPid(pid, ProcessSignal.sigstop),
          isTrue,
          reason: diagnostics(),
        );
        await waitForStoppedThreads(pid);
        await workers!.stop();
        final stopped = await waitForStatus((row) => row[0] == 'stopped');
        expect(stopped[5], isNotNull, reason: diagnostics());
        expect(
          supervisorLog.where(
            (line) =>
                line.startsWith('plugin-reaped ') &&
                line.contains(' pid=$pid ') &&
                line.contains(' forced=true '),
          ),
          hasLength(1),
          reason: diagnostics(),
        );
        expect(
          Process.killPid(pid, ProcessSignal.sigcont),
          isFalse,
          reason: diagnostics(),
        );
        workers = null;
      });

      for (final mode in [
        'removal',
        'launch',
        'cleanup',
        'recovery',
        'startup-cleanup',
        'handshake-cleanup',
        'startup-status',
      ]) {
        final name = switch (mode) {
          'removal' => 'removal_in_flight_at_shutdown_keeps_forced_reason',
          'launch' => 'launch_overlapping_shutdown_records_forced_reap',
          'recovery' => 'cleanup_failure_before_shutdown_releases_slot',
          'startup-cleanup' =>
            'startup_cleanup_failure_is_reported_without_replacing_startup_error',
          'handshake-cleanup' =>
            'handshake_cleanup_failure_survives_outer_timeout',
          'startup-status' =>
            'startup_failure_before_shutdown_preserves_status_class',
          _ => 'cleanup_error_after_forced_stop_keeps_reason',
        };
        final launching =
            mode == 'launch' ||
            mode.endsWith('-cleanup') ||
            mode == 'startup-status';
        final failsCleanup =
            mode == 'cleanup' ||
            mode == 'recovery' ||
            mode.endsWith('-cleanup');
        test(name, () async {
          final marker = File('${testDirectory.path}/configure-marker');
          if (launching) {
            bootstrap = IngestBootstrap.parse(
              {
                'format_version': 1,
                'revision': 2,
                'sources': <Object>[],
                'outputs': [
                  {
                    'id': output,
                    'kind': 'plugin',
                    'plugin': 'fixture',
                    'sha256': sha256
                        .convert(await executable.readAsBytes())
                        .toString(),
                    'config': {'stall_configure_marker': marker.path},
                    'secret_refs': {'token': 'token'},
                  },
                ],
              },
              {
                'token': {
                  'bytes': base64Url
                      .encode(utf8.encode('fixture-secret'))
                      .replaceAll('=', ''),
                },
              },
              runMode: 'test',
              pluginCommitment: testSecretStore.commitments.plugin,
            );
            await IngestConfigRepository(
              session,
              secretStore: testSecretStore,
            ).publish(bootstrap);
            await session.db.unsafeExecute(
              'UPDATE outbox SET config_snapshot_id=@snapshot,definition_digest=@digest',
              parameters: QueryParameters.named({
                'snapshot': bootstrap.snapshotId,
                'digest': (bootstrap.outputs.single as PluginIngestOutput)
                    .definitionDigest,
              }),
            );
          }
          final entered = Completer<void>();
          final release = Completer<void>();
          final writes = <PluginKey?>[];
          final cleanupError = StateError('injected cleanup failure');
          var erased = false;
          var injected = false;
          const guard = Duration(minutes: 2);
          final trigger = launching ? PluginStartTrigger() : null;
          final supervisor = PluginSupervisor(
            runMode: 'test',
            startupTriggerForTest: trigger,
            connectionDeadlinesForTest: launching
                ? (start: guard, health: guard)
                : null,
            openSession: () =>
                session.serverpod.createSession(enableLogging: false),
            resolveSecret: testSecretResolver(session).resolve,
            pluginDirectory: testDirectory.path,
            hostInstanceId: 'forced-$mode',
            log: supervisorLog.add,
            durations: SupervisionDurations(
              startTimeout: guard,
              shutdownGrace: const Duration(milliseconds: 50),
              healthInterval: const Duration(milliseconds: 20),
              // A stopped process cannot answer; a live process must be
              // allowed to finish its readiness probe on a busy runner.
              healthDeadline: const Duration(seconds: 2),
            ),
            pollInterval: const Duration(milliseconds: 10),
            launchArguments:
                mode == 'handshake-cleanup' || mode == 'startup-status'
                ? ['--stall-handshake-marker', marker.path]
                : const [],
            beforeStartupCleanup: launching && mode != 'startup-status'
                ? (stopping) async {
                    if (!entered.isCompleted) entered.complete();
                    await stopping;
                  }
                : null,
            beforeRemove: (_) async {
              if (!launching && !entered.isCompleted) {
                entered.complete();
                await release.future;
              }
            },
            afterForcedStop: failsCleanup
                ? () async {
                    if (!injected) {
                      injected = true;
                      throw cleanupError;
                    }
                  }
                : null,
            onStatusWrite: (key) async {
              writes.add(key);
              if (mode == 'removal' && key != null && !erased) {
                final count = await session.db.unsafeExecute(
                  '''UPDATE plugin_instance_status SET "lastErrorClass"=NULL
                  WHERE "hostInstanceId"=@host AND "lastErrorClass"='plugin_forced_stop' ''',
                  parameters: QueryParameters.named({'host': 'forced-$mode'}),
                );
                erased = count > 0;
              }
            },
          );
          Future<void>? stopping;
          try {
            await supervisor.start();
            final int pid;
            if (launching) {
              await waitForFile(marker);
              pid = int.parse(await marker.readAsString());
              await waitForStoppedThreads(pid);
              trigger!.fire();
              final stage =
                  mode == 'startup-status' || mode == 'handshake-cleanup'
                  ? StartupStage.handshake
                  : StartupStage.configure;
              expect(await trigger.observed.timeout(guard), stage);
            } else {
              final ready = await waitForStatus((row) => row[0] == 'ready');
              pid = ready[3] as int;
              expect(Process.killPid(pid, ProcessSignal.sigstop), isTrue);
              await waitForStoppedThreads(pid);
            }
            if (mode == 'startup-status') {
              await waitForStatus((row) => row[0] == 'backoff');
              final causes = (await session.db.unsafeQuery(
                '''SELECT s."lastErrorClass",h."lastErrorClass"
                FROM plugin_instance_status s JOIN plugin_definition_health h
                USING ("hostInstanceId","outputId","definitionDigest")
                WHERE s."hostInstanceId"=@host''',
                parameters: QueryParameters.named({'host': 'forced-$mode'}),
              )).single;
              final reason = 'log=$supervisorLog status=$statusHistory';
              expect(
                causes[1],
                'plugin_start_timeout',
                reason: reason,
              );
              expect(causes[0], causes[1], reason: reason);
              stopping = supervisor.stop();
              await stopping;
              return;
            }
            await entered.future.timeout(guard);
            if (mode == 'recovery') {
              release.complete();
              final ready = await waitForStatus(
                (row) => row[0] == 'ready' && row[3] != pid,
              );
              expect(injected, isTrue);
              expect(ready[5], isNot('plugin_forced_stop'));
              expect(Process.killPid(pid, ProcessSignal.sigcont), isFalse);
              expect(
                supervisorLog.where(
                  (line) =>
                      line.startsWith('plugin-reaped ') &&
                      line.contains(' pid=$pid ') &&
                      line.contains(' forced=true shutdown=false'),
                ),
                hasLength(1),
              );
              stopping = supervisor.stop();
              await stopping;
              final stopped = await waitForStatus((row) => row[0] == 'stopped');
              final replacementReap = supervisorLog.singleWhere(
                (line) =>
                    line.startsWith('plugin-reaped ') &&
                    line.contains(' pid=${ready[3]} '),
              );
              // Only a forced stop of the replacement can set this reason.
              expect(
                stopped[5],
                replacementReap.contains(' forced=true ')
                    ? 'plugin_forced_stop'
                    : ready[5],
              );
              expect(writes.last, isNull);
              return;
            }
            stopping = supervisor.stop();
            if (!release.isCompleted) release.complete();
            if (failsCleanup) {
              await expectLater(stopping, throwsA(same(cleanupError)));
            } else {
              await stopping;
            }
            final row = (await session.db.unsafeQuery(
              '''SELECT state,"lastErrorClass" FROM plugin_instance_status
              WHERE "hostInstanceId"=@host''',
              parameters: QueryParameters.named({'host': 'forced-$mode'}),
            )).single;
            final reason =
                'log=$supervisorLog status=$statusHistory writes=$writes';
            expect(row.toList(), [
              'stopped',
              'plugin_forced_stop',
            ], reason: reason);
            if (launching && failsCleanup) {
              final health = (await session.db.unsafeQuery(
                '''SELECT "lastErrorClass" FROM plugin_definition_health
                WHERE "hostInstanceId"=@host''',
                parameters: QueryParameters.named({'host': 'forced-$mode'}),
              )).single;
              expect(health[0], 'plugin_start_timeout');
            }
            expect(
              supervisorLog.where(
                (line) =>
                    line.startsWith('plugin-reaped ') &&
                    line.contains(' pid=$pid ') &&
                    line.contains(' forced=true shutdown=true'),
              ),
              hasLength(1),
              reason: reason,
            );
            expect(writes.last, isNull, reason: reason);
            expect(
              writes.where((key) => key == null),
              hasLength(1),
              reason: reason,
            );
            if (mode == 'removal') expect(erased, isTrue);
            expect(Process.killPid(pid, ProcessSignal.sigcont), isFalse);
          } finally {
            if (!release.isCompleted) release.complete();
            if (stopping == null) await supervisor.stop();
          }
        }, timeout: const Timeout(Duration(minutes: 5)));
      }

      test('pinned_definition_cannot_run', () async {
        final oldDigest =
            (bootstrap.outputs.single as PluginIngestOutput).definitionDigest;
        await executable.writeAsBytes([0], mode: FileMode.append);
        final newSha = sha256
            .convert(await executable.readAsBytes())
            .toString();
        bootstrap = IngestBootstrap.parse(
          {
            'format_version': 1,
            'revision': 2,
            'sources': <Object>[],
            'outputs': [
              {
                'id': output,
                'kind': 'plugin',
                'plugin': 'fixture',
                'sha256': newSha,
                'config': {'subject': 'alerts'},
                'secret_refs': {'token': 'token'},
              },
            ],
          },
          {
            'token': {
              'bytes': base64Url
                  .encode(utf8.encode('fixture-secret'))
                  .replaceAll('=', ''),
            },
          },
          runMode: 'test',
          pluginCommitment: testSecretStore.commitments.plugin,
        );
        await IngestConfigRepository(
          session,
          secretStore: testSecretStore,
        ).publish(bootstrap);
        final newDigest =
            (bootstrap.outputs.single as PluginIngestOutput).definitionDigest;
        await session.db.seedStorageExecute(
          '''INSERT INTO outbox
        (created_at,delivery_id,event_observed_at,event_id,event_disposition,output_id,
         config_snapshot_id,payload,output_kind,definition_digest)
        SELECT now(),gen_random_uuid(),now(),id,'ready',CAST(@output AS uuid),@snapshot,
          convert_to('bytes-' || id::text,'UTF8'),'plugin',@digest FROM (SELECT gen_random_uuid() id) event''',
          parameters: QueryParameters.named({
            'output': output,
            'snapshot': bootstrap.snapshotId,
            'digest': newDigest,
          }),
        );
        await startWorker(releaseRelay: true);
        await waitForDelivery(newDigest);
        final old = (await session.db.unsafeQuery(
          'SELECT status,attempt_count FROM outbox WHERE definition_digest=@digest',
          parameters: QueryParameters.named({'digest': oldDigest}),
        )).single;
        expect(old[0], 'queued');
        expect(old[1], 0);
      }, timeout: const Timeout(Duration(seconds: 90)));

      test('plugin_dies_with_batch_unanswered', () async {
        final fixture = build.binaries[PluginFixtureBinary.supervisionFixture]!;
        await fixture.copy(executable.path);
        await Process.run('chmod', ['700', executable.path]);
        final marker = File('${suite.scratchDirectory.path}/delivery.json');
        final digest = sha256
            .convert(await executable.readAsBytes())
            .toString();
        bootstrap = IngestBootstrap.parse(
          {
            'format_version': 1,
            'revision': 2,
            'sources': <Object>[],
            'outputs': [
              {
                'id': output,
                'kind': 'plugin',
                'plugin': 'fixture',
                'sha256': digest,
                'config': {'marker': marker.path},
                'secret_refs': <String, String>{},
              },
            ],
          },
          <String, Object?>{},
          runMode: 'test',
          pluginCommitment: testSecretStore.commitments.plugin,
        );
        await IngestConfigRepository(
          session,
          secretStore: testSecretStore,
        ).publish(bootstrap);
        final definition = bootstrap.outputs.single as PluginIngestOutput;
        await session.db.unsafeExecute(
          '''UPDATE outbox SET config_snapshot_id=@snapshot,
        definition_digest=@digest WHERE output_id=CAST(@output AS uuid)''',
          parameters: QueryParameters.named({
            'snapshot': bootstrap.snapshotId,
            'digest': definition.definitionDigest,
            'output': output,
          }),
        );
        await session.db.seedStorageExecute(
          '''INSERT INTO outbox
        (created_at,delivery_id,event_observed_at,event_id,event_disposition,output_id,
         config_snapshot_id,payload,output_kind,definition_digest)
        VALUES (now(),gen_random_uuid(),now(),gen_random_uuid(),'ready',CAST(@output AS uuid),
          @snapshot,decode('7b227365636f6e64223a747275657d','hex'),'plugin',@digest)''',
          parameters: QueryParameters.named({
            'output': output,
            'snapshot': bootstrap.snapshotId,
            'digest': definition.definitionDigest,
          }),
        );
        final original = await session.db.unsafeQuery(
          "SELECT event_id::text,encode(payload,'base64') FROM outbox ORDER BY event_id",
        );
        expect(original, hasLength(2));
        await startWorker(releaseRelay: true);
        final ready = await waitForStatus((row) => row[0] == 'ready');
        await waitForFile(marker);
        final observed = await marker.readAsString();
        for (final row in original) {
          expect(observed, contains(row[0] as String));
          expect(observed, contains(row[1] as String));
        }
        expect(Process.killPid(ready[3] as int, ProcessSignal.sigkill), isTrue);
        await waitForDelivery(definition.definitionDigest);
        final retry = File('${marker.path}.retry');
        await waitForFile(retry);
        expect(await retry.readAsString(), observed);
        final after = await session.db.unsafeQuery(
          "SELECT event_id::text,encode(payload,'base64'),attempt_count FROM outbox ORDER BY event_id",
        );
        expect(after, hasLength(2));
        for (var i = 0; i < 2; i++) {
          expect(after[i][0], original[i][0]);
          expect(after[i][1], original[i][1]);
          expect(after[i][2] as int, greaterThanOrEqualTo(2));
        }
        final failed = await session.db.unsafeQuery(
          "SELECT count(*) FROM delivery_attempts WHERE \"errorClass\"='plugin_connection_lost' AND \"finishedAt\" IS NOT NULL",
        );
        expect(failed.single[0], 2);
      }, timeout: const Timeout(Duration(seconds: 90)));

      for (final stopMode in ['idle', 'shutdown', 'failure']) {
        test('held_permit_survives_voluntary_$stopMode', () async {
          var now = DateTime.now().toUtc();
          final definition = bootstrap.outputs.single as PluginIngestOutput;
          final supervisor = PluginSupervisor(
            openSession: () =>
                session.serverpod.createSession(enableLogging: false),
            resolveSecret: testSecretResolver(session).resolve,
            pluginDirectory: testDirectory.path,
            hostInstanceId: 'drain-$stopMode',
            clock: () => now,
            log: (_) {},
          );
          DeliveryPermit? held;
          Future<void>? stopping;
          try {
            await session.db.seedStorageSimpleExecute(
              "UPDATE outbox SET payload=convert_to('bytes-' || event_id::text,'UTF8')",
            );
            await supervisor.start();
            await Stream<void>.periodic(const Duration(milliseconds: 1))
                .firstWhere(
                  (_) =>
                      supervisor.readyDefinitions[output]?.contains(
                        definition.definitionDigest,
                      ) ??
                      false,
                )
                .timeout(const Duration(seconds: 15));
            held = supervisor.tryAcquire(output, definition.definitionDigest)!;
            final repo = OutputRelayRepository(
              session,
              noSigningKey,
            );
            final batch = (await repo.claim(
              output,
              limit: 1,
              readyDigests: {definition.definitionDigest},
              permit: held,
            ))!;
            if (stopMode == 'shutdown') {
              stopping = supervisor.stop();
              final extra = supervisor.tryAcquire(
                output,
                definition.definitionDigest,
              );
              extra?.release();
              expect(extra, isNull);
            } else {
              now = now.add(const Duration(seconds: 61));
            }
            await Stream<void>.periodic(const Duration(milliseconds: 1))
                .firstWhere(
                  (_) =>
                      !(supervisor.readyDefinitions[output]?.contains(
                            definition.definitionDigest,
                          ) ??
                          false),
                )
                .timeout(const Duration(seconds: 15));
            expect(
              supervisor.tryAcquire(output, definition.definitionDigest),
              isNull,
            );
            expect(held.isValid, isTrue);
            if (stopMode == 'failure') {
              final row = (await session.db.unsafeQuery(
                'SELECT pid FROM plugin_instance_status WHERE "hostInstanceId"=@host',
                parameters: QueryParameters.named({'host': 'drain-$stopMode'}),
              )).single;
              final identity = PluginProcessIdentity.read(row[0] as int)!;
              expect(identity.signalIfExact(ProcessSignal.sigkill), isTrue);
              await Stream<void>.periodic(const Duration(milliseconds: 1))
                  .firstWhere((_) => !held!.isValid)
                  .timeout(const Duration(seconds: 15));
            }
            final outcomes = await deliverPluginBatch(supervisor, held, batch);
            expect(
              outcomes.single,
              stopMode == 'failure'
                  ? isA<DeliveryRetryable>()
                  : isA<DeliveryAcknowledged>(),
            );
            expect(await repo.completeBatch(batch, outcomes), isTrue);
            stopping ??= supervisor.stop();
            held.release();
            held = null;
            await stopping;
            final row = (await session.db.unsafeQuery(
              'SELECT status,attempt_count FROM outbox',
            )).single;
            expect(row[0], stopMode == 'failure' ? 'queued' : 'delivered');
            expect(row[1], 1);
            final attempts = await session.db.unsafeQuery(
              '''SELECT a.outcome FROM delivery_attempts a JOIN outbox o
                ON a."deliveryId"=o.delivery_id AND a."outboxCreatedAt"=o.created_at''',
            );
            expect(attempts.map((row) => row[0]), [
              stopMode == 'failure' ? 'retryable' : 'acknowledged',
            ]);
          } finally {
            held?.release();
            await (stopping ?? supervisor.stop());
          }
        });
      }
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['plugin'],
  );
}

Future<void> waitForStoppedThreads(int pid) async {
  final watch = Stopwatch()..start();
  while (watch.elapsed < const Duration(minutes: 2)) {
    final tasks = await Directory('/proc/$pid/task').list().toList();
    var stopped = tasks.isNotEmpty;
    for (final task in tasks) {
      final stat = await File('${task.path}/stat').readAsString();
      final state = stat.substring(stat.lastIndexOf(')') + 2).split(' ').first;
      stopped = stopped && state == 'T';
    }
    if (stopped) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Plugin $pid did not finish its group stop before shutdown');
}
