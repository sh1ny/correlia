@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_server/src/generated/protocol.dart'
    show QueueFailureFilter, QueueFailureKind;
import 'package:correlia_server/src/incident/incident_writer.dart'
    show IncidentOperatorPhase;
import 'package:correlia_server/src/ingest/bootstrap.dart' show sha256Digest;
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/output/delivery_permit.dart';
import 'package:correlia_server/src/output/output_relay.dart';
import 'package:correlia_server/src/output/webhook_output.dart';
import 'package:correlia_server/src/people/team_access.dart';
import 'package:correlia_server/src/pipeline/queue_operations.dart';
import 'package:correlia_server/src/plugin/output_plugin_connection.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import '../plugin/support/natsdev.dart';
import '../support/incident_fixture.dart';
import '../support/incident_operator_pipeline.dart';
import '../support/incident_pipeline.dart';
import '../support/jetstream_inspector.dart';
import '../support/output_process.dart' show outputId, secondOutputId;
import '../support/postgres_lock_witness.dart' show ContentionGate;
import '../support/private_flat_plugin.dart';
import '../support/secret_fixture.dart';
import '../support/storage_budget.dart';
import '../support/team_fixture.dart';

Fields _web(String id) => {
  'id': id,
  'kind': 'webhook',
  'url': 'http://127.0.0.1:9099/$id',
  'signing_key_ref': 'key',
};
Fields _firing(String name, int t, {String group = 'private-group'}) =>
    problem(name, t, labels: {'grp': group, 'private': 'sender-secret'});

Future<OperatorPipeline> _fixture({
  int copies = 2,
  int threshold = 10,
  bool split = false,
  List<Fields>? outputs,
}) async {
  final f = await OperatorPipeline.open();
  await f.p.publish(
    [incidentRule('r', count: threshold)],
    subscribers: [if (copies > 0) outputId, if (copies > 1) secondOutputId],
    outputs:
        outputs ??
        [if (copies > 0) _web(outputId), if (copies > 1) _web(secondOutputId)],
  );
  await f.commit([
    _firing('a', 1),
    _firing('b', 1, group: split ? 'private-group' : 'second'),
  ], 1);
  return f;
}

Future<Map<String, Object?>> _merge(OperatorPipeline f, int key) async {
  final [source, target] = await f.ids();
  return {
    ...await f.request(source, key),
    'targetIncidentId': '$target',
    'targetExpectedVersion': '${await f.version(target)}',
  };
}

Future<Map<String, Object?>> _split(OperatorPipeline f, int key) async {
  final source = (await f.ids()).first;
  final alert = await f.p.scalar(
    'SELECT alert_id FROM incident_alerts WHERE incident_id=$source AND active ORDER BY alert_id LIMIT 1',
  );
  return {...await f.request(source, key), 'alertId': '$alert'};
}

Future<List<Fields>> _copies(OperatorPipeline f) => f.p.rows('''
  SELECT o.output_id::text,o.message_id::text,o.payload,o.event_id::text,
    o.event_observed_at,o.event_disposition,o.status,o.config_snapshot_id,
    a.id,a.entity_id,a.entity_version,a.change_kind,a.related_incident_id
  FROM outbox o JOIN activity a ON a.id=o.operator_activity_id
  ORDER BY a.id,o.output_id
''');

Fields _data(Fields row) =>
    (jsonDecode(utf8.decode(row['payload'] as Uint8List)) as Fields)['data']
        as Fields;

Future<List<Fields>> _assertCopies(
  OperatorPipeline f,
  List<(String, String)> effects, {
  int n = 2,
  String? pin,
}) async {
  final rows = await _copies(f);
  expect(rows, hasLength(n * effects.length));
  final seen = <String>{};
  for (final (index, (kind, status)) in effects.indexed) {
    final first = rows[index * n];
    final id = first['message_id'] as String;
    expect(
      id,
      matches(
        r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
      ),
    );
    expect(seen.add(id), isTrue);
    for (final row in rows.skip(index * n).take(n)) {
      final body = utf8.decode(row['payload'] as Uint8List);
      final envelope = jsonDecode(body) as Fields;
      expect(
        body,
        isNot(
          anyOf(
            contains('sender-secret'),
            contains('private-group'),
            contains('note-secret'),
            contains('person:'),
            contains('${f.person.id}'),
            contains('alpha@'),
            contains('df96d72d'),
          ),
        ),
      );
      expect(
        (row['event_id'], row['event_observed_at'], row['event_disposition']),
        (null, null, null),
      );
      expect(
        (
          envelope['id'],
          envelope['type'],
          envelope['subject'],
          envelope['time'],
        ),
        (
          id,
          'io.correlia.incident.v1',
          '${row['entity_id']}',
          f.p.now.toIso8601String(),
        ),
      );
      final data = _data(row);
      expect(
        (
          data['change_kind'],
          data['status'],
          data['version'],
          data['cause_event_id'],
        ),
        (kind, status, '${row['entity_version']}', null),
      );
      expect(data.containsKey('cause_event_id'), isTrue);
      if (row['related_incident_id'] case final int related) {
        expect(data['related_incident_id'], '$related');
      } else {
        expect(data, isNot(contains('related_incident_id')));
      }
      for (final key in [
        'actor',
        'note',
        'request_id',
        'members',
        'group_parts',
        'labels',
      ]) {
        expect(data, isNot(contains(key)));
      }
      expect(row['payload'], first['payload']);
      expect(row['config_snapshot_id'], pin ?? f.p.pin);
    }
  }
  await reconcileStorage(f.session);
  return rows;
}

Future<void> _room(
  OperatorPipeline f,
  int slack, {
  String policy = 'discard_new',
  String lane = outputId,
}) async {
  await f.session.db.unsafeExecute(
    "UPDATE pipeline_output_capacity SET overflow_policy='$policy',max_rows=greatest(1,used_rows+$slack) WHERE output_id='$lane'",
  );
}

Future<void> _unchanged(OperatorPipeline f, List<Fields> before) async {
  expect(await f.p.incidents(), before);
  expect(await f.ledger(), isEmpty);
  expect(await _copies(f), isEmpty);
  expect(
    await f.p.scalar('SELECT count(*) FROM incident_operator_requests'),
    0,
  );
  expect(await f.p.scalar('SELECT count(*) FROM pipeline_overflow_notice'), 0);
  await reconcileStorage(f.session);
}

const _storageLimit = 1048576;

Future<void> _setStorageSample(
  OperatorPipeline f,
  int instant, {
  int bytes = _storageLimit,
}) async {
  await f.session.db.unsafeSimpleExecute('''
    UPDATE pipeline_queue_policy
      SET disk_budget_bytes=$_storageLimit,disk_watermark_percent=100;
    UPDATE storage_fixture SET bytes=$bytes;
  ''');
  await f.instant(instant);
}

void main() {
  test('Shared storage refusal does not inspect incidents', () async {
    final f = await _fixture(copies: 0, split: true);
    f.runtime.incidentElapsedForTest = () => Duration.zero;
    await f.commit([_firing('c', 2, group: 'second')], 2);
    final [source, target] = await f.ids();
    final before = await f.p.incidents();
    const membership = '''
      SELECT incident_id,alert_id,active FROM incident_alerts
      ORDER BY incident_id,alert_id
    ''';
    final members = await f.p.rows(membership);
    final ack = await f.request(source, 1);
    final stale = await f.request(source, 8, seen: await f.version(source) + 1);
    await _setStorageSample(f, 4);

    for (final (name, args) in [
      ('acknowledge', ack),
      ('unacknowledge', await f.request(source, 2)),
      ('addNote', {...await f.request(source, 3), 'body': 'private note'}),
      (
        'link',
        {
          ...await f.request(source, 4),
          'relatedIncidentId': '$target',
          'relatedExpectedVersion': '${await f.version(target)}',
        },
      ),
      ('close', await f.request(source, 5)),
      ('merge', await _merge(f, 6)),
      ('split', await _split(f, 7)),
      ('acknowledge', stale),
    ]) {
      await expectLater(
        f.action(name, args),
        operatorRefuses('storage_capacity'),
      );
    }
    final missing = {...ack, 'incidentId': '99999'};
    await expectLater(
      f.action('acknowledge', missing),
      operatorRefuses('not_found'),
    );
    await _unchanged(f, before);
    expect(await f.p.rows(membership), members);
    for (final table in [
      'incident_notes',
      'incident_links',
      'incident_notification_intents',
      'outbox',
    ]) {
      expect(await f.p.scalar('SELECT count(*) FROM $table'), 0);
    }
    expect(
      await f.p.scalar('SELECT database_bytes FROM pipeline_disk_sample'),
      _storageLimit,
    );

    // Removing the budget permits writes even though the same sample is full.
    await f.session.db.unsafeExecute(
      'UPDATE pipeline_queue_policy SET disk_budget_bytes=NULL',
    );
    await expectLater(
      f.action('acknowledge', stale),
      operatorRefuses('stale_version'),
    );
    await f.action('acknowledge', ack);
    await expectLater(
      f.action('acknowledge', missing),
      operatorRefuses('not_found'),
    );
    expect((await f.ledger()).single['change_kind'], 'acknowledged');
    expect(
      await f.p.scalar('SELECT count(*) FROM incident_operator_requests'),
      1,
    );
  });

  test('I7 A full store cannot reveal a hidden incident', () async {
    final f = await _fixture(copies: 0);
    f.runtime.incidentElapsedForTest = () => Duration.zero;
    final [hidden, viewed] = await f.ids();
    await f.commit([_firing('c', 2, group: 'third')], 2);
    final owned = (await f.ids()).last;
    for (final sql in [
      teamIncident(hidden, 'red'),
      teamIncident(viewed, 'green'),
      teamIncident(owned, 'blue'),
      teamGrant(f.person.id, 'green', 'viewer'),
      teamGrant(f.person.id, 'blue', 'operator'),
      "UPDATE person SET role='viewer'",
    ]) {
      await f.session.db.unsafeExecute(sql);
    }
    final before = await f.p.incidents();
    Future<void> answers(int serial, List<String> codes) async {
      for (final (index, (id, seen)) in [
        (hidden, 1),
        (99999, 1),
        (viewed, 1),
        (owned, 99),
      ].indexed) {
        await expectLater(
          f.action('acknowledge', await f.request(id, serial++, seen: seen)),
          operatorRefuses(codes[index]),
          reason: '$id',
        );
      }
      await _unchanged(f, before);
    }

    const hiddenFirst = ['not_found', 'not_found', 'operator_access_denied'];
    final denied = List.filled(4, 'operator_access_denied');
    await _setStorageSample(f, 4);
    await answers(1, [...hiddenFirst, 'storage_capacity']);
    await f.session.db.unsafeExecute(teamGrant(f.person.id, 'blue', 'viewer'));
    await answers(5, denied);
    await _setStorageSample(f, 6, bytes: 4096);
    await answers(9, denied);
    await f.session.db.unsafeExecute(
      teamGrant(f.person.id, 'blue', 'operator'),
    );
    await answers(13, [...hiddenFirst, 'stale_version']);
  });

  test('TA3 No caller bypass', () async {
    final f = await _fixture(split: true);
    await f.commit([_firing('c', 2, group: 'second')], 2);
    final [source, target] = await f.ids();
    await f.session.db.unsafeExecute("UPDATE person SET role='admin'");
    final note = {...await f.request(source, 1), 'body': 'note-secret'};
    final saved = await f.action('addNote', note);
    final calls = [
      ('addNote', note),
      ('addNote', {...await f.request(source, 2), 'body': 'another'}),
      ('acknowledge', await f.request(source, 3)),
      ('unacknowledge', await f.request(source, 4)),
      ('close', await f.request(source, 5)),
      ('merge', await _merge(f, 6)),
      ('split', await _split(f, 7)),
      (
        'link',
        {
          ...await f.request(source, 8),
          'relatedIncidentId': '$target',
          'relatedExpectedVersion': '${await f.version(target)}',
        },
      ),
    ];
    Future<List<Object?>> state() async => [
      for (final table in [
        'incidents',
        'incident_alerts',
        'incident_notes',
        'incident_links',
        'incident_operator_requests',
        'activity',
        'outbox',
      ])
        await f.p.rows('SELECT t::text FROM $table t ORDER BY 1'),
    ];
    final before = await state();

    f.runtime.teamAccessForTest = const _NoAccess();
    for (final (name, args) in calls) {
      await expectLater(
        f.action(name, args),
        operatorRefuses('not_found'),
        reason: name,
      );
    }
    await expectLater(
      f.client.incidentOperator.listNotes(incidentId: '$source'),
      operatorRefuses('not_found'),
    );
    expect(await state(), before);

    f.runtime.teamAccessForTest = null;
    expect((await f.action('addNote', note)).toJson(), saved.toJson());
  });

  test('Receipts and private note reads work at the storage limit', () async {
    final f = await _fixture(copies: 0);
    f.runtime.incidentElapsedForTest = () => Duration.zero;
    final source = (await f.ids()).first;
    final args = {...await f.request(source, 1), 'body': 'kept private'};
    final stored = await f.action('addNote', args);
    final ledger = await f.ledger();
    await _setStorageSample(f, 3);
    await expectLater(
      f.action('acknowledge', await f.request(source, 2)),
      operatorRefuses('storage_capacity'),
    );

    expect((await f.action('addNote', args)).toJson(), stored.toJson());
    await expectLater(
      f.action('addNote', {...args, 'body': 'different'}),
      operatorRefuses('idempotency_conflict'),
    );
    final page = await f.client.incidentOperator.listNotes(
      incidentId: '$source',
    );
    expect(page.notes.single.body, 'kept private');
    expect(page.notes.single.version, stored.noteId);
    expect(await f.ledger(), ledger);
    expect(
      await f.p.scalar('SELECT count(*) FROM incident_operator_requests'),
      1,
    );
  });

  test('A duplicate replays a receipt committed during sampling', () async {
    final f = await _fixture(copies: 0);
    f.runtime.incidentElapsedForTest = () => Duration.zero;
    final source = (await f.ids()).first;
    final args = {...await f.request(source, 1), 'body': 'one note'};
    const hang = Duration(minutes: 2);
    final writeGate = ContentionGate();
    final reserved = Completer<void>();
    f.runtime.incidentPhaseForTest = (phase, _) async {
      if (phase != IncidentOperatorPhase.discovered) return;
      reserved.complete();
      await writeGate.future;
    };
    final original = writeGate.run(() => f.action('addNote', args));
    await reserved.future.timeout(hang);
    await _setStorageSample(f, 3);

    final sampleGate = ContentionGate();
    final locked = Completer<int>();
    final sampleLock = sampleGate.run(
      () => f.session.db.transaction((tx) async {
        final rows = await f.session.db.unsafeQuery('''
        SELECT pg_backend_pid() FROM pipeline_disk_sample
        WHERE singleton=1 FOR UPDATE
      ''', transaction: tx);
        locked.complete(rows.single[0] as int);
        await sampleGate.future;
      }),
    );
    final holder = await locked.future.timeout(hang);
    final duplicate = sampleGate.run(() => f.action('addNote', args));
    try {
      await f
          .waitForLock(
            holder: holder,
            statement: 'correlia_disk_pressure()',
            operation: duplicate,
          )
          .timeout(hang);
      await writeGate.join();
      final committed = await original;
      await sampleGate.join();
      await sampleLock;
      expect((await duplicate).toJson(), committed.toJson());
    } finally {
      await writeGate.join();
      await sampleGate.join();
    }
    expect(await f.p.scalar('SELECT count(*) FROM incident_notes'), 1);
    expect(
      await f.p.scalar('SELECT count(*) FROM incident_operator_requests'),
      1,
    );
    expect((await f.ledger()).single['change_kind'], 'note_added');
  });

  test('A message-only consumer sees a merged incident close', () async {
    final f = await _fixture();
    final [source, target] = await f.ids();
    await f.instant(2);
    await f.action('merge', await _merge(f, 1));
    final rows = await _assertCopies(f, [
      ('merged_out', 'closed'),
      ('merged_in', 'open'),
    ]);
    expect(
      (rows[0]['entity_id'], rows[0]['related_incident_id']),
      (source, target),
    );
    expect(
      (rows[2]['entity_id'], rows[2]['related_incident_id']),
      (target, source),
    );
    expect(
      (_data(rows[0])['active_members'], _data(rows[2])['active_members']),
      (0, 2),
    );
  });

  test('A message-only consumer sees the split child', () async {
    final f = await _fixture(split: true);
    await f.instant(2);
    final result = await f.action('split', await _split(f, 1));
    final rows = await _assertCopies(f, [
      ('split_out', 'open'),
      ('split_opened', 'open'),
    ]);
    expect('${rows[2]['entity_id']}', result.relatedIncidentId);
    expect(_data(rows[2]), containsPair('admission_open', false));
    expect(_data(rows[2]), containsPair('observation_count', '0'));
    expect(rows[2]['entity_version'], 1);
  });

  test('A manual move causes the first crossing', () async {
    final f = await _fixture(threshold: 2);
    await f.instant(2);
    final args = await _merge(f, 1);
    final before = await f.p.incidents();
    await _room(f, 2);
    await expectLater(
      f.action('merge', args),
      operatorRefuses('output_capacity'),
    );
    await _unchanged(f, before);
    expect(
      await f.p.scalar('SELECT count(*) FROM incident_notification_intents'),
      0,
    );

    await _room(f, 3);
    final committed = await f.action('merge', args);
    expect((await f.action('merge', args)).toJson(), committed.toJson());
    final rows = await _assertCopies(f, [
      ('merged_out', 'closed'),
      ('merged_in', 'open'),
      ('threshold_crossed', 'open'),
    ]);
    expect(_data(rows[2])['crossed'], isFalse);
    expect(_data(rows[4])['crossed'], isTrue);
    final work = (await f.p.rows(
      'SELECT cause_event_id,operator_activity_id,version,created_at FROM incident_notification_intents',
    )).single;
    expect(
      (
        work['cause_event_id'],
        work['operator_activity_id'],
        work['version'],
        work['created_at'],
      ),
      (null, rows[4]['id'], rows[4]['entity_version'], f.p.now),
    );
    final target = int.parse(committed.relatedIncidentId!);
    await f.commit([
      problem(
        'a',
        3,
        clear: true,
        labels: {'grp': 'private-group', 'private': 'sender-secret'},
      ),
      problem(
        'b',
        3,
        clear: true,
        labels: {'grp': 'second', 'private': 'sender-secret'},
      ),
    ], 3);
    expect(
      await f.p.scalar('SELECT status FROM incidents WHERE id=$target'),
      'resolved',
    );
    await f.commit([
      _firing('b', 4, group: 'second'),
      _firing('c', 4, group: 'second'),
    ], 4);
    expect(
      await f.p.scalar('SELECT status FROM incidents WHERE id=$target'),
      'open',
    );
    expect(
      (await f.p.rows(
        'SELECT active_members,crossed_version FROM incidents WHERE id=$target',
      )).single,
      {'active_members': 2, 'crossed_version': work['version']},
    );
    expect(
      await f.p.rows(
        'SELECT cause_event_id,operator_activity_id,version,created_at FROM incident_notification_intents',
      ),
      [work],
    );
  });

  test('Internal data and other operator actions do not publish', () async {
    final f = await _fixture();
    final [source, target] = await f.ids();
    await f.action('acknowledge', await f.request(source, 1));
    await f.action('unacknowledge', await f.request(source, 2));
    await f.action('addNote', {
      ...await f.request(source, 3),
      'body': 'note-secret',
    });
    await f.action('link', {
      ...await f.request(source, 4),
      'relatedIncidentId': '$target',
      'relatedExpectedVersion': '${await f.version(target)}',
    });
    expect((await f.ledger()).map((r) => r['change_kind']), [
      'acknowledged',
      'unacknowledged',
      'note_added',
      'linked',
      'linked',
    ]);
    expect(await _copies(f), isEmpty);
    await f.action('merge', await _merge(f, 5));
    expect(await f.p.scalar('SELECT reason FROM incident_links'), 'manual');
    await _assertCopies(f, [('merged_out', 'closed'), ('merged_in', 'open')]);
  });

  test('Unsubscribed operations do not queue messages', () async {
    final f = await _fixture(copies: 0, threshold: 2);
    final [source, target] = await f.ids();
    await f.action('merge', await _merge(f, 1));
    await f.action('close', await f.request(target, 2));
    expect(await f.p.scalar('SELECT count(*) FROM outbox'), 0);
    expect(
      await f.p.scalar('SELECT count(*) FROM incident_notification_intents'),
      1,
    );
    expect((await f.ledger()).map((r) => r['change_kind']), [
      'merged_out',
      'merged_in',
      'threshold_crossed',
      'closed',
    ]);
    expect(
      (await f.p.rows(
        'SELECT merged_into_id FROM incidents WHERE id=$source',
      )).single['merged_into_id'],
      target,
    );
  });

  test('A message-only consumer sees a manual close', () async {
    final nats = await NatsTestServer.start();
    addTearDown(nats.close);
    final bin = '${Directory.current.parent.path}/build/plugins';
    final copy = await privateFlatPluginCopy();
    addTearDown(() => copy.directory.delete(recursive: true));
    final configured = await Process.run('$bin/natsdev', [
      'stream',
      '--url',
      nats.url.toString(),
    ]);
    expect(configured.exitCode, 0, reason: '${configured.stderr}');
    final stream = await JetStreamInspector.connect(nats.url);
    addTearDown(stream.close);
    final receiver = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => receiver.close(force: true));
    final received = <String, (List<int>, String?)>{};
    receiver.listen((r) async {
      final body = await r.fold(<int>[], (bytes, part) => bytes..addAll(part));
      received[r.headers.value('idempotency-key')!] = (
        body,
        r.headers.value('x-correlia-signature'),
      );
      r.response.statusCode = 204;
      await r.response.close();
    });
    for (final resolved in [false, true]) {
      final f = await _fixture(
        outputs: [
          {
            'id': outputId,
            'kind': 'plugin',
            'plugin': 'output-nats',
            'sha256': copy.digest,
            'config': {
              'server': nats.url.toString(),
              'stream': 'CORRELIA_EVENTS',
            },
            'secret_refs': <String, String>{},
          },
          {
            ..._web(secondOutputId),
            'url': 'http://127.0.0.1:${receiver.port}/incident',
          },
        ],
      );
      final source = (await f.ids()).first;
      if (resolved) {
        await f.commit([
          problem(
            'a',
            2,
            clear: true,
            labels: {'grp': 'private-group', 'private': 'sender-secret'},
          ),
        ], 2);
      }
      await f.instant(3);
      await f.action('close', await f.request(source, 1));
      final rows = await _assertCopies(f, [('closed', 'closed')]);
      expect(_data(rows.first)['active_members'], resolved ? 0 : 1);
      expect(
        await f.p.scalar(
          'SELECT count(*) FROM incident_alerts WHERE incident_id=$source AND active',
        ),
        resolved ? 0 : 1,
      );
      expect((await f.ledger()).single['related_incident_id'], isNull);
      // Only dispatch the operator copy here; pipeline transport has its own witnesses.
      await f.session.db.unsafeExecute(
        "UPDATE outbox SET status='delivered' WHERE event_id IS NOT NULL",
      );
      final snapshot = await IngestConfigRepository(
        f.session,
        secretStore: testSecretStore,
      ).snapshot(f.p.pin!);
      final definition = (snapshot['outputs'] as List<Object?>)
          .cast<Fields>()
          .singleWhere((o) => o['id'] == outputId);
      final plugin = await OutputPluginConnection.start(
        executable: copy.executable.path,
        configJson: utf8.encode(jsonEncode(definition['config'])),
        secrets: const {},
      );
      try {
        final relay = OutputRelayRepository(
          f.session,
          testSecretResolver(f.session).resolve,
        );
        final hook = WebhookOutput(runMode: 'test');
        addTearDown(hook.close);
        final web = (await relay.claim(secondOutputId))!.claims.single;
        final sent = await hook.send(web.intent!, web.key!);
        expect(sent, isA<DeliveryAcknowledged>());
        expect(await relay.complete(web, sent), isTrue);
        final signer = Hmac(sha256, web.key!).convert(web.payload);
        expect(received[web.eventId]?.$1, web.payload);
        expect(received[web.eventId]?.$2, 'sha256=$signer');
        final permit = DeliveryPermitSource().acquire()!;
        addTearDown(permit.release);
        final batch = (await relay.claim(
          outputId,
          readyDigests: {sha256Digest(definition)},
          permit: permit,
        ))!;
        final published = batch.claims.single;
        expect(
          (await plugin.deliver([
            OutputPluginEvent(published.eventId, published.payload),
          ])).single.outcome,
          OutputPluginOutcome.acknowledged,
        );
        expect(
          await relay.completeBatch(batch, [const DeliveryAcknowledged()]),
          isTrue,
        );
        final message = (await stream.messages()).singleWhere(
          (m) => m.headers['nats-msg-id'] == web.eventId,
        );
        expect(message.subject, 'correlia.v1.incident.default.closed');
        expect(message.body, web.payload);
      } finally {
        await plugin.stop();
      }
    }
  });

  test('COR-7 a manual close keeps firing members attached until they clear', () async {
    final f = await _fixture(copies: 1);
    final a = await f.alertId('a');
    final source =
        await f.p.scalar(
              'SELECT incident_id FROM incident_alerts WHERE alert_id=$a AND active',
            )
            as int;
    await f.action('close', await f.request(source, 1));
    final savedClose = (await _assertCopies(f, [
      ('closed', 'closed'),
    ], n: 1)).single;
    await f.p.publish(
      [incidentRule('r')],
      subscribers: [outputId],
      outputs: [_web(outputId)],
      matcher: {
        'language': 'matcher',
        'version': 1,
        'rules': [
          {
            'id': 'severity',
            'when': {'field': 'summary', 'op': 'exists'},
            'actions': [
              {
                'type': 'map_severity',
                'values': {'warning': 'critical'},
              },
            ],
          },
        ],
      },
    );
    await f.commit([_firing('a', 2)], 2);
    final closed = (await f.p.incidents()).singleWhere(
      (i) => i['id'] == source,
    );
    expect(
      (closed['status'], closed['current_severity'], closed['active_members']),
      ('closed', 'critical', 1),
    );
    expect(
      await f.p.scalar(
        'SELECT incident_id FROM incident_alerts WHERE alert_id=$a AND active',
      ),
      source,
    );
    await f.commit([
      problem(
        'a',
        3,
        clear: true,
        labels: {'grp': 'private-group', 'private': 'sender-secret'},
      ),
    ], 3);
    expect(
      await f.p.scalar(
        'SELECT left_after_close FROM incident_alerts WHERE incident_id=$source AND alert_id=$a',
      ),
      isTrue,
    );
    await f.commit([_firing('a', 4)], 4);
    final next =
        await f.p.scalar(
              'SELECT incident_id FROM incident_alerts WHERE alert_id=$a AND active',
            )
            as int;
    expect(next, isNot(source));
    expect(
      await f.p.scalar(
        'SELECT reason FROM incident_links WHERE predecessor_id=$source AND successor_id=$next',
      ),
      'closed',
    );
    expect(
      (await f.p.rows('''
      SELECT convert_from(o.payload,'UTF8')::json->'data'->>'change_kind' AS kind
      FROM outbox o WHERE event_id IS NOT NULL AND convert_from(o.payload,'UTF8')::json->>'subject'='$source'
      ORDER BY (convert_from(o.payload,'UTF8')::json->'data'->>'version')::bigint
    ''')).map((row) => row['kind']),
      ['opened', 'severity_changed', 'member_left'],
    );
    expect((await _copies(f)).single, savedClose);
    expect((await f.ledger()).single['change_kind'], 'closed');
    await reconcileStorage(f.session);
  });

  test('A repeat close sends no new snapshot', () async {
    final f = await _fixture();
    final source = (await f.ids()).first;
    final args = await f.request(source, 1);
    await f.action('close', args);
    final before = await _copies(f);
    await expectLater(
      f.action('close', {
        ...args,
        ...await f.request(
          source,
          2,
          seen: int.parse(args['expectedVersion'] as String),
        ),
      }),
      operatorRefuses('already_closed'),
    );
    expect(await _copies(f), before);
    expect(await f.ledger(), hasLength(1));
    expect(
      await f.p.scalar('SELECT count(*) FROM incident_operator_requests'),
      1,
    );
  });

  test('A full queue or storage refuses a manual close', () async {
    for (final reason in ['discard_new', 'block_ingest', 'storage_capacity']) {
      final f = await _fixture();
      final source = (await f.ids()).first;
      final args = await f.request(source, 1);
      final before = await f.p.incidents();
      final storage = reason == 'storage_capacity';
      if (storage) {
        // Admission fits, but even one required copy exceeds the free byte.
        await _setStorageSample(f, 3, bytes: _storageLimit - 1);
      } else {
        await _room(f, 0, policy: reason);
      }
      await expectLater(
        f.action('close', args),
        operatorRefuses(storage ? reason : 'output_capacity'),
      );
      await _unchanged(f, before);
      await f.session.db.unsafeExecute(
        'UPDATE pipeline_queue_policy SET disk_budget_bytes=NULL',
      );
      await _room(f, 10);
      await f.action('close', args);
      await _assertCopies(f, [('closed', 'closed')]);
    }
  });

  test('One output is full and the rest fit', () async {
    final f = await _fixture();
    final args = await _merge(f, 1);
    final before = await f.p.incidents();
    await _room(f, 1);
    await expectLater(
      f.action('merge', args),
      operatorRefuses('output_capacity'),
    );
    await _unchanged(f, before);

    // Keep a finite budget. Only the RPC may refresh the cached physical sample.
    await _room(f, 2);
    const nearLimit = _storageLimit - 1;
    const reclaimedSize = 4096;
    await _setStorageSample(f, 3, bytes: nearLimit);
    await expectLater(
      f.action('merge', args),
      operatorRefuses('storage_capacity'),
    );
    await _unchanged(f, before);
    expect(
      await f.p.scalar('SELECT database_bytes FROM pipeline_disk_sample'),
      nearLimit,
    );

    await f.session.db.unsafeExecute(
      'UPDATE storage_fixture SET bytes=$reclaimedSize',
    );
    await f.instant(5);
    expect(
      await f.p.scalar('SELECT database_bytes FROM pipeline_disk_sample'),
      nearLimit,
    );
    final committed = await f.action('merge', args);
    expect(
      await f.p.scalar('SELECT database_bytes FROM pipeline_disk_sample'),
      reclaimedSize,
    );
    expect(
      await f.p.scalar('SELECT disk_budget_bytes FROM pipeline_queue_policy'),
      _storageLimit,
    );
    expect((await f.action('merge', args)).toJson(), committed.toJson());
    await _assertCopies(f, [('merged_out', 'closed'), ('merged_in', 'open')]);
    expect(
      await f.p.scalar('SELECT count(*) FROM incident_operator_requests'),
      1,
    );
    expect((await f.ledger()).map((r) => r['change_kind']), [
      'merged_out',
      'merged_in',
    ]);
  });

  test('A full output leaves no split child', () async {
    final f = await _fixture(split: true);
    final [source] = await f.ids();
    await f.session.db.unsafeExecute(teamIncident(source, 'red'));
    await f.session.db.unsafeExecute(teamGrant(f.person.id, 'red', 'operator'));
    final args = await _split(f, 1);
    Future<List<Fields>> placements() => f.p.rows(
      'SELECT * FROM incident_alerts ORDER BY incident_id,alert_id',
    );
    final (incidents, placed) = (await f.p.incidents(), await placements());
    await _room(f, 1);
    await expectLater(
      f.action('split', args),
      operatorRefuses('output_capacity'),
    );
    await _unchanged(f, incidents);
    expect(await placements(), placed);
    await _room(f, 10);
    await f.action('split', args);
    expect(await f.ids(), hasLength(2));
  });

  test('Exact fit with concurrent publication', () async {
    final f = await _fixture();
    final captured = f.p.pin!;
    await _room(f, 2);
    await _room(f, 2, lane: secondOutputId);
    final held = Completer<int>();
    final gate = ContentionGate();
    f.runtime.incidentPhaseForTest = (phase, tx) async {
      if (phase != IncidentOperatorPhase.outputLocked) return;
      await f.session.db.unsafeSimpleExecute(
        'SET LOCAL idle_in_transaction_session_timeout=0',
        transaction: tx,
      );
      held.complete(
        (await f.session.db.unsafeQuery(
              'SELECT pg_backend_pid()',
              transaction: tx,
            )).single[0]
            as int,
      );
      await gate.future;
    };
    final args = await _merge(f, 1);
    final move = gate.run(() => f.action('merge', args));
    final holder = await held.future.timeout(const Duration(minutes: 2));
    final publication = gate.run(
      () => f.p.publish(
        [incidentRule('r')],
        subscribers: [secondOutputId],
        outputs: [_web(outputId), _web(secondOutputId)],
        publicationHangGuard: const Duration(minutes: 2),
      ),
    );
    try {
      await f
          .waitForLock(
            holder: holder,
            statement: 'FOR UPDATE OF a',
            operation: publication,
          )
          .timeout(const Duration(minutes: 2));
    } finally {
      await gate.join();
    }
    await move;
    expect(await publication, isNot(captured));
    await _assertCopies(f, [
      ('merged_out', 'closed'),
      ('merged_in', 'open'),
    ], pin: captured);
    expect(
      (await f.p.rows(
        'SELECT reason FROM pipeline_overflow_notice',
      )).map((r) => r['reason']),
      ['saturated', 'saturated'],
    );
    expect(
      await f.p.scalar(
        'SELECT sum(discarded_count)::bigint FROM pipeline_output_capacity',
      ),
      0,
    );
  });

  test('Publication wins before the operator reads its snapshot', () async {
    final f = await _fixture();
    final priorPin = f.p.pin;
    final args = await _merge(f, 1);
    final used =
        await f.p.scalar(
              "SELECT used_rows FROM pipeline_output_capacity WHERE output_id='$secondOutputId'",
            )
            as int;
    await f.instant(2);
    final gate = ContentionGate();
    final published = Completer<int>();
    final publication = gate.run(
      () => f.p.publish(
        [incidentRule('r')],
        subscribers: [secondOutputId],
        outputs: [_web(outputId), _web(secondOutputId)],
        operations: {
          'output_budgets': {
            secondOutputId: {'max_rows': used + 2},
          },
        },
        publicationHangGuard: const Duration(minutes: 2),
        beforeInventoryForTest: (tx) async {
          final rows = await f.session.db.unsafeQuery(
            'SELECT pg_backend_pid()',
            transaction: tx,
          );
          published.complete(rows.single[0] as int);
          await gate.future;
        },
      ),
    );
    final publisher = await published.future.timeout(
      const Duration(minutes: 2),
    );
    final move = gate.run(() => f.action('merge', args));
    try {
      await f
          .waitForLock(
            holder: publisher,
            statement: 'WHERE singleton=1 FOR SHARE',
            operation: move,
          )
          .timeout(const Duration(minutes: 2));
    } finally {
      await gate.join();
    }
    final pin = await publication;
    expect(pin, isNot(priorPin));
    await move;
    final rows = await _assertCopies(
      f,
      [('merged_out', 'closed'), ('merged_in', 'open')],
      n: 1,
      pin: pin,
    );
    expect(rows.map((r) => r['output_id']), [secondOutputId, secondOutputId]);
    expect(
      await f.p.scalar('SELECT reason FROM pipeline_overflow_notice'),
      'saturated',
    );
    expect(
      await f.p.scalar(
        'SELECT sum(discarded_count)::bigint FROM pipeline_output_capacity',
      ),
      0,
    );
  });

  test('A refused action does not reserve the key', () async {
    final f = await _fixture();
    final args = await _merge(f, 1);
    await _room(f, 1, policy: 'block_ingest');
    final before = await f.p.incidents();
    await expectLater(
      f.action('merge', args),
      operatorRefuses('output_capacity'),
    );
    await _unchanged(f, before);
    await _room(f, 5);
    final committed = await f.action('merge', args);
    expect((await f.action('merge', args)).toJson(), committed.toJson());
    await _assertCopies(f, [('merged_out', 'closed'), ('merged_in', 'open')]);
    expect(
      await f.p.scalar('SELECT count(*) FROM incident_operator_requests'),
      1,
    );
  });

  test('Lost replies do not repeat actions', () async {
    for (final kind in ['close', 'merge', 'split', 'addNote']) {
      final f = await _fixture(split: kind == 'split');
      final source = (await f.ids()).first;
      final args = switch (kind) {
        'merge' => await _merge(f, 1),
        'split' => await _split(f, 1),
        'addNote' => {...await f.request(source, 1), 'body': 'note-secret'},
        _ => await f.request(source, 1),
      };
      final original = await f.action(kind, args);
      await f.action('addNote', {
        ...await f.request(source, 2),
        'body': 'later change',
      });
      final ledger = await f.ledger(),
          outbox = await _copies(f),
          incidents = await f.p.incidents();
      expect((await f.action(kind, args)).toJson(), original.toJson());
      await expectLater(
        f.action(kind, {...args, 'expectedVersion': '999'}),
        operatorRefuses('idempotency_conflict'),
      );
      expect(await f.ledger(), ledger);
      expect(await _copies(f), outbox);
      expect(await f.p.incidents(), incidents);
      expect(
        await f.p.scalar('SELECT count(*) FROM incident_notes'),
        kind == 'addNote' ? 2 : 1,
      );
      expect(
        await f.p.scalar('SELECT count(*) FROM incident_operator_requests'),
        2,
      );
    }
  });

  test('Operator delivery is replayed without an event cause', () async {
    final f = await _fixture(copies: 1);
    final source = (await f.ids()).first;
    await f.action('close', await f.request(source, 1));
    final before = (await _copies(f)).single;
    await f.session.db.unsafeExecute(
      "UPDATE outbox SET status='delivered' WHERE event_id IS NOT NULL",
    );
    final relay = OutputRelayRepository(
      f.session,
      testSecretResolver(f.session).resolve,
    );
    final claim = (await relay.claim(outputId))!.claims.single;
    expect(claim.eventId, before['message_id']);
    expect(
      await relay.complete(claim, const DeliveryPermanent('http_permanent')),
      isTrue,
    );
    final rotatedKey = base64Url
        .encode(List<int>.filled(32, 3))
        .replaceAll('=', '');
    final original = claim.intent!;
    final oldKey = claim.key!;
    expect(original.targetUrl, _web(outputId)['url']);
    expect(base64Url.encode(oldKey).replaceAll('=', ''), isNot(rotatedKey));
    await f.p.publish(
      [incidentRule('r')],
      subscribers: [outputId],
      outputs: [
        _web(outputId)
          ..['url'] = 'http://127.0.0.1:9099/rotated'
          ..['signing_key_ref'] = 'rotated',
      ],
      additionalSecrets: {'rotated': rotatedKey},
    );
    expect(f.p.pin, isNot(before['config_snapshot_id']));
    final ops = QueueOperations(f.session, secretStore: testSecretStore);
    final dead = (await ops.list(
      QueueFailureFilter(kind: QueueFailureKind.delivery),
    )).failures.single;
    final unchangedAtReplay = await f.p.incidents();
    expect(
      (await ops.replayOne(
        QueueFailureKind.delivery,
        dead.occurrence,
        'person:test',
      )).queued,
      1,
    );
    final repeated = (await relay.claim(outputId))!.claims.single;
    expect(
      (repeated.eventId, repeated.deliveryId),
      (claim.eventId, claim.deliveryId),
    );
    expect(repeated.payload, claim.payload);
    expect(repeated.intent!.targetUrl, original.targetUrl);
    expect(repeated.key, oldKey);
    expect(
      await relay.complete(repeated, const DeliveryAcknowledged()),
      isTrue,
    );
    expect(await f.p.incidents(), unchangedAtReplay);
    expect((await _copies(f)).single['id'], before['id']);
    expect(await f.ledger(), hasLength(1));

    final next = (await f.ids()).last;
    await f.action('close', await f.request(next, 2));
    final toExpire = (await relay.claim(outputId))!.claims.single;
    expect(toExpire.intent!.targetUrl, 'http://127.0.0.1:9099/rotated');
    expect(base64Url.encode(toExpire.key!).replaceAll('=', ''), rotatedKey);
    expect(
      await relay.complete(toExpire, const DeliveryPermanent('http_permanent')),
      isTrue,
    );
    final incidents = await f.p.incidents();
    final ledger = await f.ledger();
    expect(ledger, hasLength(2));
    expect(
      await f.p.scalar(
        "SELECT used_bytes FROM pipeline_output_capacity WHERE output_id='$outputId'",
      ),
      toExpire.payload.length,
    );
    final charged = await reconcileStorage(f.session);
    const retentionInterval = Duration(days: 400);
    await f.instant(retentionInterval.inSeconds);
    expect(
      await f.p.scalar("SELECT correlia_maintain('expiry',correlia_now(),10)"),
      1,
    );
    expect(
      await f.p.scalar(
        "SELECT used_bytes FROM pipeline_output_capacity WHERE output_id='$outputId'",
      ),
      0,
    );
    expect(await reconcileStorage(f.session), charged);
    final outboxBytes =
        await f.p.scalar(
              'SELECT sum(octet_length(payload))::bigint FROM outbox',
            )
            as int;
    await f.instant(2 * retentionInterval.inSeconds);
    await f.p.scalar("SELECT correlia_maintain('outbox',correlia_now(),10)");
    expect(await f.p.scalar('SELECT count(*) FROM outbox'), 0);
    expect(
      (await reconcileStorage(f.session)).retained,
      charged.retained - outboxBytes,
    );
    expect(await f.p.incidents(), incidents);
    expect(await f.ledger(), ledger);
    expect(
      await f.p.scalar('SELECT count(*) FROM incident_notification_intents'),
      0,
    );
    expect(
      await f.p.scalar('SELECT count(*) FROM pipeline_event_reference'),
      0,
    );
  });
}

/// Refuses every incident to everyone.
final class _NoAccess extends TeamAccess {
  const _NoAccess();

  @override
  String allows(
    TeamRight right, {
    required String person,
    required String incident,
  }) => 'false';
}
