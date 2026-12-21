@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart'
    show QueueFailureFilter, QueueFailureKind;
import 'package:correlia_server/src/ingest/bootstrap.dart' show sha256Digest;
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/output/delivery_permit.dart';
import 'package:correlia_server/src/output/output_relay.dart';
import 'package:correlia_server/src/output/webhook_output.dart';
import 'package:correlia_server/src/plugin/output_plugin_connection.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../plugin/support/natsdev.dart';
import '../support/child_server.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/jetstream_inspector.dart';
import '../support/output_process.dart';
import '../support/private_flat_plugin.dart';
import '../support/queue_operator.dart';
import '../support/secret_fixture.dart';
import '../support/storage_budget.dart';
import '../unit/correlation/fixture.dart';

const _hang = Duration(minutes: 2);
void main() {
  withServerpod(
    'incident relay',
    (builder, _) {
      test('Mixed delivery and redelivery', () async {
        final p = IncidentPipeline(builder.build());
        await IncidentHarness.reset(p.session);
        await installStorageFixture(p.session, p.clock());
        final server = await NatsTestServer.start();
        addTearDown(server.close);
        final bin = '${Directory.current.parent.path}/build/plugins';
        final copy = await privateFlatPluginCopy();
        addTearDown(() => copy.directory.delete(recursive: true));
        final setup = await Process.run('$bin/natsdev', [
          'stream',
          '--url',
          server.url.toString(),
        ]);
        expect(setup.exitCode, 0, reason: '${setup.stderr}');
        final stream = await JetStreamInspector.connect(server.url);
        addTearDown(stream.close);
        final receiver = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => receiver.close(force: true));
        final received = <String, List<int>>{};
        receiver.listen((r) async {
          received[r.headers.value('idempotency-key')!] = await r.fold(
            <int>[],
            (b, c) => b..addAll(c),
          );
          r.response.statusCode = 204;
          await r.response.close();
        });
        final config = {
          'server': server.url.toString(),
          'stream': 'CORRELIA_EVENTS',
        };
        final pin = await p.publish(
          [incidentRule('by-group', count: 1)],
          routed: true,
          subscribers: [outputId, secondOutputId],
          outputs: [
            {
              'kind': 'plugin',
              'plugin': 'output-nats',
              'id': outputId,
              'sha256': copy.digest,
              'config': config,
              'secret_refs': <String, String>{},
            },
            {
              'kind': 'webhook',
              'id': secondOutputId,
              'url': 'http://127.0.0.1:${receiver.port}/incident',
              'signing_key_ref': 'key',
            },
          ],
        );
        await p.commit([problem('a', 0)]);
        await p.commit([problem('a', 1, clear: true)], at: 1);
        await p.commit([
          problem('b', 2, labels: {'grp': 'two'}),
        ], at: 2);
        await p.h.close((await p.h.incidentIds()).last);
        await p.commit([
          problem('b', 3, clear: true, labels: {'grp': 'two'}),
        ], at: 3);
        const entries = [
          'opened',
          'threshold_crossed',
          'resolved',
          'opened',
          'threshold_crossed',
          'closed',
          'member_left',
        ];
        await p.ledger(entries, copies: 12);
        final snapshot = await IngestConfigRepository(
          p.session,
          secretStore: testSecretStore,
        ).snapshot(pin);
        final definition = (snapshot['outputs'] as List<Object?>)
            .cast<Fields>()
            .singleWhere((d) => d['id'] == outputId);
        final plugin = await OutputPluginConnection.start(
          executable: copy.executable.path,
          configJson: utf8.encode(jsonEncode(definition['config'])),
          secrets: const {},
        );
        addTearDown(plugin.stop);
        final relay = OutputRelayRepository(
          p.session,
          testSecretResolver(p.session).resolve,
        );
        final hook = WebhookOutput(runMode: 'test');
        addTearDown(hook.close);
        for (var i = 0; i < 6; i++) {
          final claim = (await relay.claim(secondOutputId))!.claims.single;
          final result = await hook.send(claim.intent!, claim.key!);
          expect(result, isA<DeliveryAcknowledged>());
          expect(await relay.complete(claim, result), isTrue);
        }
        expect(received, hasLength(6));
        final digest = sha256Digest(definition);
        final permit = DeliveryPermitSource().acquire()!;
        addTearDown(permit.release);
        final batch = (await relay.claim(
          outputId,
          readyDigests: {digest},
          permit: permit,
          limit: 64,
        ))!;
        final payloads = [
          for (final c in batch.claims) OutputPluginEvent(c.eventId, c.payload),
        ];
        expect(payloads, hasLength(10));
        final results = await plugin.deliver(payloads);
        expect(
          results.map((r) => r.outcome),
          everyElement(OutputPluginOutcome.acknowledged),
        );
        final again = payloads.firstWhere((v) => received.containsKey(v.id));
        expect(
          (await plugin.deliver([again])).single.outcome,
          OutputPluginOutcome.acknowledged,
        );
        expect(
          await relay.completeBatch(batch, [
            for (final _ in results) const DeliveryAcknowledged(),
          ]),
          isTrue,
        );
        final stored = await stream.messages();
        expect(stored, hasLength(10));
        final statuses = <String>{};
        final unique = <String>{};
        for (final message in stored) {
          final body = jsonDecode(utf8.decode(message.body)) as Fields;
          final id = body['id'] as String;
          expect(unique.add(id), isTrue);
          expect(message.body, payloads.singleWhere((v) => v.id == id).payload);
          expect(message.headers['nats-msg-id'], id);
          expect(
            message.headers['content-type'],
            'application/cloudevents+json',
          );
          for (final key in [
            'specversion',
            'id',
            'type',
            'source',
            'subject',
            'time',
          ]) {
            expect(message.headers['ce-$key'], body[key]);
          }
          if (body['type'] == 'io.correlia.incident.v1') {
            expect(received[id], message.body);
            final status = (body['data'] as Fields)['status'] as String;
            statuses.add(status);
            expect(message.subject, 'correlia.v1.incident.default.$status');
          } else {
            expect(
              message.subject,
              'correlia.v1.ev.default.alert.alertmanager.warning',
            );
          }
        }
        expect(statuses, {'open', 'resolved', 'closed'});
        expect(
          await p.scalar(
            "SELECT count(*) FROM outbox WHERE status='delivered'",
          ),
          16,
        );
        await p.ledger(entries, copies: 12);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: true,
    testGroupTagsOverride: ['e2e'],
  );

  test('Signed webhook replay', () async {
    await withOutputProcess((db, env, receiver, children) async {
      final credentials = await operatorCredentials(
        '${env['TEST_GATE_PATH']}-operators',
      );
      final config = File(env['CORRELIA_INGEST_CONFIG']!);
      final key2 = base64Url
          .encode(List<int>.filled(32, 3))
          .replaceAll('=', '');
      Future<ChildServer> launch(int revision, String? pin) async {
        final first = revision == 1;
        await config.writeAsString(
          jsonEncode({
            'format_version': 2,
            'revision': revision,
            'expected_active_snapshot': pin,
            'sources': [
              {
                'id': outputSource,
                'kind': 'alertmanager',
                'enabled': true,
                'credentials': [
                  {'ref': 'token', 'type': 'bearer'},
                ],
                'output_ids': <String>[],
              },
            ],
            'outputs': [
              {
                'kind': 'webhook',
                'id': outputId,
                'url':
                    'http://127.0.0.1:${receiver.port}/${first ? 'old' : 'new'}',
                'signing_key_ref': first ? 'key' : 'replacement',
              },
            ],
            'incident_output_ids': [outputId],
            'correlation': correlationSection([incidentRule('r', count: 1)]),
          }),
        );
        if (!first) {
          await File(env['CORRELIA_INGEST_SECRETS']!).writeAsString(
            jsonEncode({
              'token': outputToken,
              'key': outputKey,
              'replacement': key2,
            }),
          );
        }
        final child = await ChildServer.startOnSharedCluster(
          serverDir: Directory.current,
          database: db,
          args: [
            '--mode',
            'test',
            '--apply-migrations',
            '--process-role',
            'all',
          ],
          environment: {
            ...env,
            'CORRELIA_DEAD_LETTER_CREDENTIALS_FILE': credentials.path,
          },
        );
        children.add(child);
        await child.waitForReadyEvent();
        return child;
      }

      Future<void> post(ChildServer child, String name) async {
        final client = HttpClient();
        try {
          final request = await client.postUrl(
            Uri.parse(
              'http://127.0.0.1:${child.webPort}/hooks/alertmanager/$outputSource',
            ),
          );
          request.headers.contentType = ContentType.json;
          request.headers.set('Authorization', 'Bearer $outputToken');
          request.write(
            jsonEncode({
              'version': '4',
              'status': 'firing',
              'alerts': [
                {
                  'status': 'firing',
                  'labels': {'alertname': name, 'grp': 'one'},
                  'annotations': <String, String>{},
                  'startsAt': DateTime.now().toUtc().toIso8601String(),
                },
              ],
            }),
          );
          final response = await request.close();
          await response.drain<void>();
          expect(response.statusCode, 202);
        } finally {
          client.close(force: true);
        }
      }

      final calls =
          <({String path, String? id, String? signature, List<int> bytes})>[];
      final requests = receiver.listen((r) async {
        final bytes = await r.fold(<int>[], (b, c) => b..addAll(c));
        final envelope = jsonDecode(utf8.decode(bytes)) as Fields;
        final opening = (envelope['data'] as Fields)['change_kind'] == 'opened';
        calls.add((
          path: r.uri.path,
          id: r.headers.value('idempotency-key'),
          signature: r.headers.value('x-correlia-signature'),
          bytes: bytes,
        ));
        r.response.statusCode =
            opening && calls.where((c) => c.id == envelope['id']).length == 1
            ? 400
            : 204;
        await r.response.close();
      });
      final first = await launch(1, null);
      var client = operatorClient(first);
      final pg = await outputConnection(db);
      final changes = StreamIterator(
        pg.channels.all.where((e) => e.channel == 'incident_delivery'),
      );
      try {
        await pg.execute(
          r'''CREATE FUNCTION test_incident_notify() RETURNS trigger LANGUAGE plpgsql AS $$
          BEGIN PERFORM pg_notify('incident_delivery',NEW.status||':'||NEW.delivery_id::text); RETURN NEW; END $$''',
        );
        await pg.execute(
          "CREATE TRIGGER test_incident_notify AFTER UPDATE OF status ON outbox FOR EACH ROW WHEN(NEW.status IN ('dead','delivered')) EXECUTE FUNCTION test_incident_notify()",
        );
        await pg.execute('LISTEN incident_delivery');
        Future<void> terminal() async {
          expect(await changes.moveNext().timeout(_hang), isTrue);
        }

        await post(first, 'a');
        await terminal();
        await terminal();
        final dead = (await client.deadLetter.list(
          QueueFailureFilter(kind: QueueFailureKind.delivery),
          limit: 10,
        )).failures.single;
        expect(dead.errorClass, 'http_permanent');
        final saved = (await pg.execute(
          "SELECT message_id::text,event_id::text,payload,config_snapshot_id FROM outbox WHERE status='dead'",
        )).single;
        expect(saved[0], isNot(saved[1]));
        final original = calls.singleWhere((c) => c.id == saved[0]);
        expect(original.bytes, saved[2]);
        expect(original.path, '/old');
        String signature(String key, List<int> body) =>
            'sha256=${Hmac(sha256, base64Url.decode(base64Url.normalize(key))).convert(body)}';
        expect(original.signature, signature(outputKey, original.bytes));
        // One process serves an installation's web port, so the revision 2
        // process replaces the first one and replays with the saved snapshot.
        client.close();
        await first.stop();
        final next = await launch(2, saved[3] as String);
        client = operatorClient(next);
        await post(next, 'b');
        await terminal();
        expect(calls.last.path, '/new');
        expect(calls.last.signature, signature(key2, calls.last.bytes));
        Future<List<Object?>> state() async => (await pg.execute(
          "SELECT version,active_members,(SELECT count(*) FROM activity WHERE entity_kind='incident'),(SELECT count(*) FROM incident_notification_intents) FROM incidents",
        )).single.toList();
        expect(await state(), [3, 2, 3, 1]);
        expect(
          (await client.deadLetter.replay(
            QueueFailureKind.delivery,
            dead.occurrence,
          )).queued,
          1,
        );
        await terminal();
        expect(changes.current.payload, 'delivered:${dead.workId}');
        expect(calls, hasLength(4));
        expect(calls.last.id, original.id);
        expect(calls.last.bytes, original.bytes);
        expect(calls.last.signature, original.signature);
        expect(calls.last.path, original.path);
        expect(await state(), [3, 2, 3, 1]);
      } finally {
        await changes.cancel();
        client.close();
        await pg.close();
        await requests.cancel();
      }
    });
  });
}
