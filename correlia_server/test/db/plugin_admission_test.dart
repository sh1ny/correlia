import '../support/secret_fixture.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:correlia_server/src/plugin/plugin_admission_repository.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_server/src/plugin/install/lockfile.dart';
import 'package:correlia_server/src/plugin/plugin_supervisor.dart';
import 'package:correlia_server/src/plugin/slot_scheduler.dart';
import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;
import '../support/storage_budget.dart';

String id(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

IngestBootstrap snapshot(int revision) => IngestBootstrap.parse(
  {
    'format_version': 1,
    'revision': revision,
    'sources': [
      for (var i = 0; i < 8; i++)
        {
          'id': id(1000 + i),
          'enabled': true,
          'token_ref': 'token',
          'output_ids': [for (var j = 0; j < 8; j++) id(i * 8 + j)],
        },
    ],
    'outputs': [
      for (var i = 0; i < 64; i++)
        {
          'id': id(i),
          'kind': 'plugin',
          'plugin': 'output-nats',
          'sha256': 'a' * 64,
          'config': {'revision': revision},
          'secret_refs': <String, String>{},
        },
    ],
  },
  {'token': base64Url.encode(List<int>.filled(32, 1)).replaceAll('=', '')},
  runMode: 'test',
);

Future<void> seed(Session session, int source, int generation) async {
  final body = Uint8List.fromList(
    utf8.encode(
      jsonEncode(
        payload.groupOf([
          payload.alert(
            startsAt: '2026-11-10T12:00:00Z',
            labels: {'alertname': 'alert-$source-$generation'},
          ),
        ]),
      ),
    ),
  );
  await session.db.seedStorageExecute(
    '''INSERT INTO raw_inbox
    (observed_at,raw_id,source_id,body,body_sha256,content_type)
    VALUES (@time,CAST(@id AS uuid),CAST(@source AS uuid),@body,@digest,'application/json')''',
    parameters: QueryParameters.named({
      'time': DateTime.utc(2026, 11, 10, 12),
      'id': const Uuid().v4(),
      'source': id(1000 + source),
      'body': body,
      'digest': sha256.convert(body).toString(),
    }),
  );
}

void main() {
  withServerpod(
    'plugin admission',
    (builder, _) {
      Future<Session> admissionRows(int count) async {
        final session = builder.build();
        await initializeIngestSchema(session);
        final repo = IngestConfigRepository(
          session,
          secretStore: testSecretStore,
        );
        addTearDown(() async {
          for (final table in [
            'outbox',
            'plugin_instance_status',
            'plugin_definition_health',
            'ingest_active_config',
            'ingest_config_snapshot',
          ]) {
            await session.db.deleteFixtureRows(table);
          }
        });
        final input = await repo.publishConfig(
          {
            'format_version': 3,
            'revision': 1,
            'sources': <Object?>[],
            'outputs': [
              for (var i = 0; i < count; i++)
                {
                  'id': id(i),
                  'kind': 'plugin',
                  'plugin': 'plugin-$i',
                  'version': '1.0.$i',
                  'config': {
                    if (i == 0) ...{'nul': '\u0000', 'literal': r'\u0000'},
                  },
                  'secret_refs': <String, Object?>{},
                },
            ],
          },
          <String, Object?>{},
          runMode: 'test',
          lockfile: PluginLockfile([
            for (var i = 0; i < count; i++)
              PluginEntry('plugin-$i', '1.0.$i', {hostPlatform: 'a' * 64}),
          ]),
        );
        for (final definition in input.outputs.cast<PluginIngestOutput>()) {
          await session.db.seedStorageExecute(
            """INSERT INTO outbox (created_at,delivery_id,event_observed_at,event_id,event_disposition,output_id,config_snapshot_id,payload,output_kind,definition_digest)
          VALUES(now(),gen_random_uuid(),now(),gen_random_uuid(),'ready',CAST(@output AS uuid),@snapshot,decode('7b7d','hex'),'plugin',@digest)""",
            parameters: QueryParameters.named({
              'output': definition.id,
              'snapshot': input.snapshotId,
              'digest': definition.definitionDigest,
            }),
          );
        }
        return session;
      }

      test(
        'admission preserves pinned identities beside real and escaped NUL',
        () async {
          final session = await admissionRows(2);
          final query = PluginAdmissionRepository(session, 'admission');
          final first = (await query.next(cursor: null, running: []))!;
          expect(first.name, 'plugin-0');
          expect(first.version, '1.0.0');
          final second = (await query.next(
            cursor: first.key,
            running: [first.key],
          ))!;
          expect(second.name, 'plugin-1');
          expect(second.version, '1.0.1');
        },
      );
      test('last queued intent delivered between admission and lookup', () async {
        final session = await admissionRows(1);
        final gate = Completer<void>(),
            done = Completer<void>(),
            stopped = Completer<void>();
        var started = false;
        final supervisor = PluginSupervisor(
          runMode: 'test',
          openSession: () =>
              session.serverpod.createSession(enableLogging: false),
          resolveSecret: noSigningKey,
          pluginDirectory: '',
          hostInstanceId: 'admission',
          log: (_) {},
          afterVerify: () async {
            started = true;
          },
          beforeLaunch: (stop) {
            gate.complete();
            return Future.any([done.future, stop]);
          },
          onStatusWrite: (key) async {
            if (key != null && done.isCompleted && !stopped.isCompleted) {
              stopped.complete();
            }
          },
        );
        await supervisor.start();
        try {
          await gate.future.timeout(const Duration(minutes: 2));
          final other = builder.build();
          await other.db.processFixtureRow(
            "UPDATE outbox SET status='delivered' WHERE status='queued'",
          );
          done.complete();
          await stopped.future.timeout(const Duration(minutes: 2));
          final row = (await session.db.unsafeQuery(
            'SELECT state,"pluginName","pluginVersion",pid FROM plugin_instance_status WHERE "hostInstanceId"=\'admission\'',
          )).single;
          expect(row.toList(), ['stopped', 'plugin-0', '1.0.0', null]);
          expect(started, isFalse);
        } finally {
          await supervisor.stop();
        }
      });
      test('pinned_generations_beyond_one_page', () async {
        final session = builder.build();
        await initializeIngestSchema(session);
        final config = IngestConfigRepository(
          session,
          secretStore: testSecretStore,
        );
        final first = snapshot(1);
        final second = snapshot(2);
        await config.publish(first);
        final pipeline = PipelineRepository(
          session,
          clock: () => DateTime.utc(2026, 11, 10, 12),
        );
        for (var i = 0; i < 7; i++) {
          await seed(session, i, 1);
          await pipeline.pinOne();
        }
        await seed(session, 7, 1);
        final entered = Completer<void>();
        final resume = Completer<void>();
        final pinnedPipeline = PipelineRepository(
          session,
          clock: () => DateTime.utc(2026, 11, 10, 12),
          afterPin: () {
            entered.complete();
            return resume.future;
          },
        );
        final pin = pinnedPipeline.pinOne();
        await entered.future;
        try {
          await config.publish(second);
        } finally {
          resume.complete();
          await pin;
        }
        for (var i = 0; i < 8; i++) {
          await pipeline.processOne();
        }
        for (var i = 0; i < 8; i++) {
          await seed(session, i, 2);
          await pipeline.pinOne();
          await pipeline.processOne();
        }
        final repo = PluginAdmissionRepository(session, 'test-host');
        PluginKey? cursor;
        final found = <PluginKey>{};
        for (var i = 0; i < 128; i++) {
          final key = (await repo.next(cursor: cursor, running: const []))?.key;
          expect(key, isNotNull);
          expect(found.add(key!), isTrue);
          cursor = key;
        }
        expect(found, hasLength(128));
        final sameOutput = found.where((key) => key.outputId == id(0)).toList()
          ..sort();
        expect(sameOutput, hasLength(2));
        final waiting = await repo.next(
          cursor: null,
          running: [sameOutput.first],
          respectOutputLimit: false,
          outputLimit: 1,
        );
        final admissible = await repo.next(
          cursor: null,
          running: [sameOutput.first],
          outputLimit: 1,
        );
        expect(waiting?.key, sameOutput.last);
        expect(admissible?.key.outputId, isNot(id(0)));
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
