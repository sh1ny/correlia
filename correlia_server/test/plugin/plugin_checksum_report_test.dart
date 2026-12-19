@Tags(['plugin'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/ingest/ingest_startup.dart';
import 'package:correlia_server/src/ingest/ingest_test_gates.dart';
import 'package:correlia_server/src/ingest/ingest_workers.dart';
import 'package:correlia_server/src/ingest/ingress.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:correlia_server/src/runtime/subsystem.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';
import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../support/storage_budget.dart';
import '../unit/plugin/install/fixture.dart';
import '../unit/plugin/install/install_fixture.dart';

final class _Routes implements RouteHost {
  _Routes(this.web);
  final WebServer web;
  @override
  void addRoute(Route route, String path) => web.addRoute(route, path);
}

const guard = Duration(minutes: 2),
    pluginId = '22222222-2222-4222-8222-222222222222',
    webhookId = '33333333-3333-4333-8333-333333333333',
    sourceId = '11111111-1111-4111-8111-111111111111';
String token(int i) =>
    base64Url.encode(List<int>.filled(32, i)).replaceAll('=', '');
void main() {
  withServerpod(
    'background checksums',
    (builder, _) {
      late Session s;
      late InstallFixture f;
      late HttpServer receiver;
      late Completer<void> received;
      late IngestStartup startup;
      final opened = <String>[], reads = <String>[], log = <String>[];
      var scheduled = 0;
      late Future<void> report;
      setUp(() async {
        s = builder.build();
        await initializeIngestSchema(s);
        for (final table in [
          'outbox',
          'raw_inbox',
          'plugin_definition_health',
          'plugin_instance_status',
          'ingest_active_config',
          'ingest_source',
          'ingest_config_snapshot',
          'ingest_secret_commitment',
          'secret_record',
          'ingest_source_credential',
        ]) {
          await s.db.deleteFixtureRows(table);
        }
        f = InstallFixture()..publish();
        opened.clear();
        reads.clear();
        log.clear();
        scheduled = 0;
        received = Completer<void>();
        receiver = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => receiver.close(force: true));
        receiver.listen((request) async {
          await request.drain<void>();
          request.response.statusCode = 204;
          await request.response.close();
          if (!received.isCompleted) received.complete();
        });
      });
      Future<void> configure({
        bool plugin = true,
        Completer<void>? release,
        Completer<void>? entered,
      }) async {
        final path = f.parent.path;
        final config = {
          'format_version': 3,
          'revision': plugin ? 1 : 2,
          'sources': [
            {
              'id': sourceId,
              'kind': 'alertmanager',
              'enabled': true,
              'credentials': [
                {'ref': 'source', 'type': 'bearer'},
              ],
              'output_ids': [webhookId],
            },
          ],
          'outputs': [
            {
              'kind': 'webhook',
              'id': webhookId,
              'url': 'http://127.0.0.1:${receiver.port}/events',
              'signing_key_ref': 'webhook',
            },
            if (plugin)
              {
                'kind': 'plugin',
                'id': pluginId,
                'plugin': 'output-nats',
                'version': '1.0.0',
                'config': <String, Object?>{},
                'secret_refs': <String, Object?>{},
              },
          ],
        };
        startup = IngestStartup(
          pod: s.serverpod,
          role: ProcessRole.worker,
          runMode: 'test',
          environment: {
            'CORRELIA_PLUGIN_DIR': f.path,
            'CORRELIA_INGEST_CONFIG': file(
              '$path/config',
              jsonEncode(config),
              0x180,
            ).path,
            'CORRELIA_INGEST_SECRETS': file(
              '$path/import',
              jsonEncode({'source': token(1), 'webhook': token(2)}),
              0x180,
            ).path,
            'CORRELIA_SECRET_KEY_FILE': file('$path/key', token(0), 0x180).path,
          },
          onLockfileAccessForTest: opened.add,
          onReportScheduledForTest: (task) {
            scheduled++;
            report = task;
          },
          onReportReadForTest: (name) async {
            reads.add(name);
            if (entered != null && !entered.isCompleted) entered.complete();
            if (release != null) await release.future;
          },
        );
        await startup.start();
        addTearDown(startup.stop);
        expect(startup.ready, isTrue);
      }

      Future<void> seed() async {
        final input = startup.bootstrap!;
        for (final output in input.outputs) {
          final hook = output is WebhookIngestOutput ? output : null;
          await s.db.seedStorageExecute(
            """INSERT INTO outbox (created_at,delivery_id,event_observed_at,event_id,event_disposition,output_id,config_snapshot_id,payload,output_kind,definition_digest,target_url,signing_key_ref,signing_key_commitment) VALUES(now(),gen_random_uuid(),now(),gen_random_uuid(),'ready',CAST(@id AS uuid),@snapshot,decode('7b7d','hex'),@kind,@digest,@url,@ref,@commitment)""",
            parameters: QueryParameters.named({
              'id': output.id,
              'snapshot': input.snapshotId,
              'kind': hook == null ? 'plugin' : 'webhook',
              'digest': output is PluginIngestOutput
                  ? output.definitionDigest
                  : null,
              'url': hook?.url.toString(),
              'ref': hook?.signingKeyRef,
              'commitment': hook?.signingKeyCommitment,
            }),
          );
        }
      }

      Future<IngestWorkers> start({
        Future<void> Function(String)? beforeStop,
      }) async {
        final workers = IngestWorkers(
          pod: s.serverpod,
          startup: startup,
          runMode: 'test',
          gates: IngestTestGates.fromEnvironment('test', {}),
          log: log.add,
          beforeComponentStop: beforeStop,
        );
        await workers.start();
        addTearDown(workers.stop);
        return workers;
      }

      Future<void> verifyDelivery() async {
        await received.future.timeout(guard);
        final watch = Stopwatch()..start();
        while (watch.elapsed < guard) {
          final rows = await s.db.unsafeQuery(
            """SELECT o.status,o.attempt_count,p."lastErrorClass" FROM outbox o LEFT JOIN plugin_instance_status p ON p."definitionDigest"=o.definition_digest ORDER BY o.output_kind""",
          );
          if (rows.first[2] == 'plugin_executable_rejected' &&
              rows.last[0] == 'delivered') {
            expect(rows.first.toList(), [
              'queued',
              0,
              'plugin_executable_rejected',
            ]);
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fail('delivery missing: $log');
      }

      test('tampered_plugin_at_startup', () async {
        f.exe(hostPlatform).writeAsStringSync('changed');
        await configure();
        await seed();
        final workers = await start();
        await verifyDelivery();
        await workers.stop();
        expect(scheduled, 1);
        expect(
          log,
          contains(
            allOf(
              contains('plugin lockfile entry rejected'),
              contains('output-nats'),
              contains('1.0.0'),
              contains(hostPlatform),
              contains('mismatch'),
            ),
          ),
        );
      });
      test('no_plugin_output_in_the_active_config', () async {
        await configure();
        await seed();
        await startup.stop();
        opened.clear();
        f.manifest.deleteSync();
        f.exe(hostPlatform).writeAsStringSync('changed');
        await configure(plugin: false);
        final workers = await start();
        await verifyDelivery();
        await workers.stop();
        expect(opened, isEmpty);
        expect(scheduled, 0);
        expect(reads, isEmpty);
        expect(log, contains(contains('checksum mismatch')));
      });
      test('shutdown_during_the_check', () async {
        f.install(name: 'second');
        final entered = Completer<void>(),
            release = Completer<void>(),
            relay = Completer<void>(),
            finish = Completer<void>();
        await configure(entered: entered, release: release);
        final workers = await start(
          beforeStop: (name) async {
            if (name == 'relay') {
              relay.complete();
              await finish.future;
            }
          },
        );
        try {
          expect(scheduled, 1);
          await entered.future.timeout(guard);
          final stop = workers.stop();
          await relay.future.timeout(guard);
          release.complete();
          await report.timeout(guard);
          finish.complete();
          await stop;
        } finally {
          if (!release.isCompleted) release.complete();
          if (!finish.isCompleted) finish.complete();
        }
        expect(reads, ['output-nats']);
      });
      test(
        'intake and delivery finish while the report waits inside a descriptor read',
        () async {
          final entered = Completer<void>(), release = Completer<void>();
          f.exe(hostPlatform).writeAsStringSync('changed');
          await configure(entered: entered, release: release);
          await seed();
          final workers = await start();
          try {
            expect(scheduled, 1);
            await entered.future.timeout(guard);
            final pod = s.serverpod;
            final ingress = IngressSubsystem(
              pod: pod,
              bootstrap: () => startup.bootstrap,
              ready: () => startup.ready,
              log: log.add,
            );
            ingress.mountRoutes(_Routes(pod.webServer));
            await ingress.start();
            addTearDown(ingress.stop);
            if (!pod.webServer.running) {
              expect(await pod.webServer.start(), isTrue);
              addTearDown(pod.webServer.stop);
            }
            final client = HttpClient();
            try {
              final request = await client.post(
                '127.0.0.1',
                pod.webServer.port!,
                '/hooks/alertmanager/$sourceId',
              );
              request.headers.contentType = ContentType.json;
              request.headers.set('authorization', 'Bearer ${token(1)}');
              request.write('{}');
              final response = await request.close();
              await response.drain<void>();
              expect(response.statusCode, 202);
            } finally {
              client.close(force: true);
            }
            await verifyDelivery();
            expect(
              log,
              isNot(contains(contains('plugin lockfile entry rejected'))),
            );
          } finally {
            release.complete();
          }
          await workers.stop();
          expect(log, contains(contains('plugin lockfile entry rejected')));
        },
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['plugin'],
  );
}
