@Tags(['db'])
library;

import 'dart:convert';
import 'dart:io';
import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/ingest/ingest_startup.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_server/src/plugin/install/lockfile.dart';
import 'package:correlia_server/src/plugin/install/command.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';
import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../support/storage_budget.dart';
import '../unit/plugin/install/fixture.dart';
import '../unit/plugin/install/install_fixture.dart';

void main() {
  withServerpod(
    'lockfile at startup',
    (builder, _) {
      late Session session;
      late InstallFixture f;
      late IngestConfigRepository repo;
      setUp(() async {
        f = InstallFixture();
        session = builder.build();
        await initializeIngestSchema(session);
        for (final table in [
          'ingest_active_config',
          'ingest_config_snapshot',
        ]) {
          await session.db.deleteFixtureRows(table);
        }
        repo = IngestConfigRepository(session);
      });
      Future<IngestStartup> start({
        ProcessRole role = ProcessRole.worker,
        bool flat = false,
        bool directory = true,
        int revision = 1,
      }) async {
        final config = file(
          '${f.parent.path}/config',
          jsonEncode({
            'format_version': flat ? 2 : 3,
            'revision': revision,
            'sources': <Object?>[],
            'outputs': [
              {
                'id': '22222222-2222-4222-8222-222222222222',
                'kind': 'plugin',
                'plugin': 'output-nats',
                if (flat) 'sha256': 'a' * 64 else 'version': '1.0.0',
                'config': <String, Object?>{},
                'secret_refs': <String, Object?>{},
              },
            ],
          }),
          0x180,
        );
        final key = file('${f.parent.path}/key', 'A' * 43, 0x180);
        final startup = IngestStartup(
          pod: session.serverpod,
          role: role,
          runMode: 'test',
          environment: {
            'CORRELIA_INGEST_CONFIG': config.path,
            'CORRELIA_SECRET_KEY_FILE': key.path,
            if (directory) 'CORRELIA_PLUGIN_DIR': f.path,
          },
        );
        await startup.start();
        addTearDown(startup.stop);
        expect(startup.ready, isTrue);
        return startup;
      }

      Future<void> refuses(
        String name, {
        bool flat = false,
        bool apiWithoutDir = false,
      }) async {
        final before = await repo.activeSnapshot();
        await expectLater(
          start(
            flat: flat,
            role: apiWithoutDir ? ProcessRole.api : ProcessRole.worker,
            directory: !apiWithoutDir,
            revision: 2,
          ),
          throwsA(
            isA<BootstrapError>().having(
              (e) => e.toString(),
              'diagnostic',
              contains(name),
            ),
          ),
        );
        expect(await repo.activeSnapshot(), before);
      }

      Future<void> failedCommand(List<String> args, String name) async {
        final out = StringBuffer(), err = StringBuffer();
        expect(
          await runPluginCommand(
            args,
            {'CORRELIA_PLUGIN_DIR': f.path},
            out,
            err,
          ),
          1,
        );
        expect(err.toString(), contains(name));
      }

      test('valid_lockfile', () async {
        f.publish();
        final expected = {amd: hash(f.a), arm: hash(f.b)};
        final startup = await start();
        expect(startup.pluginLockfile!.entries.single.platforms, expected);
        PluginLockfile? read;
        expect(
          await runPluginCommand(
            ['verify', '--dir', f.path],
            {},
            StringBuffer(),
            StringBuffer(),
            onVerify: (v) => read = v,
          ),
          0,
        );
        expect(read!.entries.single.platforms, expected);
      });
      test('lockfile_written_under_a_permissive_creation_mask', () async {
        final result = f.child('0000');
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(mode(f.manifest), 0x180);
        final startup = await start(flat: true);
        expect(
          startup.pluginLockfile!.entries.single.platforms[amd],
          hash(f.a),
        );
      });
      test('missing_lockfile', () async {
        await start(flat: true);
        await refuses(lockfileName);
      });
      test('malformed_lockfile_with_only_format_2_outputs', () async {
        await start(flat: true);
        file(f.manifest.path, '{}', 0x180);
        await refuses(lockfileName, flat: true);
      });
      test('api_only_process_without_a_plugin_directory', () async {
        await start(flat: true, directory: false, role: ProcessRole.api);
        await refuses('CORRELIA_PLUGIN_DIR', apiWithoutDir: true);
      });
      test('api_only_process_with_only_the_lockfile', () async {
        f.publish();
        final worker = await start();
        Directory('${f.path}/_installed').deleteSync(recursive: true);
        f.lock.deleteSync();
        final api = await start(role: ProcessRole.api);
        expect(api.bootstrap!.snapshotId, worker.bootstrap!.snapshotId);
        expect(f.root.listSync().single.path, f.manifest.path);
      });
      test('hosts_with_different_lockfiles', () async {
        f.publish();
        final worker = await start();
        final entry = f.catalog.entries.single;
        f.manifest.writeAsBytesSync(
          PluginLockfile([
            PluginEntry(entry.name, entry.version, {
              ...entry.platforms,
              arm: 'f' * 64,
            }),
          ]).bytes(),
        );
        await expectLater(
          start(role: ProcessRole.api),
          throwsA(isA<SnapshotActivationError>()),
        );
        expect(
          await repo.activeSnapshot(),
          containsPair('snapshotId', worker.bootstrap!.snapshotId),
        );
      });
      test('hosts_differ_only_in_unreferenced_entries', () async {
        f.publish();
        final worker = await start();
        f.install(name: 'extra');
        expect(
          (await start(role: ProcessRole.api)).bootstrap!.snapshotId,
          worker.bootstrap!.snapshotId,
        );
      });
      test('linked_lockfile', () async {
        f.publish();
        final target = f.manifest.renameSync('${f.parent.path}/moved');
        Link(f.manifest.path).createSync(target.path);
        await refuses(lockfileName);
        await failedCommand(['verify'], lockfileName);
      });
      test('plugin_directory_under_a_directory_others_can_write', () async {
        f.publish();
        final old = f.manifest.readAsBytesSync();
        chmod(f.parent, 0x3ff);
        try {
          await refuses(f.parent.path);
          await failedCommand(['verify'], f.parent.path);
          await failedCommand(f.options(name: 'new'), f.parent.path);
          expect(f.manifest.readAsBytesSync(), old);
          expect(f.stages, isEmpty);
          expect(Directory('${f.path}/_installed/new').existsSync(), isFalse);
        } finally {
          chmod(f.parent, 0x1c0);
        }
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
