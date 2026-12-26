@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart' show Connection;
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/denied_callers.dart';
import '../support/incident_operator_process.dart';
import '../support/output_process.dart';
import '../support/retired_operators.dart';
import '../support/smtp_receiver.dart';
import '../support/test_people.dart';

void main() {
  final timeout = Timeout(const Duration(minutes: 6));
  // Compare wire field paths, not values (e.g. age can change between calls).
  Iterable<String> fields(Object? value, [String prefix = '']) sync* {
    if (value is Map<String, Object?>) {
      for (final MapEntry(:key, value: child) in value.entries) {
        final path = '$prefix.$key';
        yield path;
        yield* fields(child, path);
      }
    } else if (value is List<Object?>) {
      for (final child in value) {
        yield* fields(child, '$prefix[]');
      }
    }
  }

  test('admin_success_redacts_and_attributes', () async {
    await withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      final first = await p.join(child, 'first', PersonRole.admin);
      final second = await p.join(child, 'second', PersonRole.admin);
      final client = p.client(child, first.token);
      Future<void> failRaw(int count) => pg.seedPayload('''
        WITH raw AS (
          INSERT INTO raw_inbox (observed_at,raw_id,source_id,body,body_sha256,content_type,status)
          SELECT now(),gen_random_uuid(),'$outputSource',convert_to('raw-canary','UTF8'),'digest','application/json','failed'
          FROM generate_series(1,$count) RETURNING observed_at,raw_id,source_id
        ) SELECT correlia_record_raw_failure(observed_at,raw_id,source_id,NULL,'invalid_json',NULL,now()) FROM raw
      ''');
      try {
        await failRaw(1);
        // What a machine replayed before people signed in.
        await pg.execute('''
          INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind,actor_ref)
          VALUES (now(),'pipeline_failure',4242,1,'dead_letter_replayed','machine','demo-runner')
        ''');
        await pg.seedPayload('''
          INSERT INTO outbox (created_at,delivery_id,event_observed_at,event_id,event_disposition,output_id,
            config_snapshot_id,target_url,signing_key_ref,signing_key_commitment,payload,status,dead_reason)
          VALUES (now(),gen_random_uuid(),now(),gen_random_uuid(),'accepted','$outputId',
            'old-snapshot','https://example.test/destination-canary','reference-canary','commitment-canary',
            convert_to('delivery-canary','UTF8'),'dead','network')
        ''');
        final replies = <String>[];
        Future<Map<String, Object?>> wire(
          String method, [
          Map<String, Object?> args = const {},
        ]) async {
          final (:status, :body) = await operatorRpc(
            child,
            method,
            {...args, 'actor': 'forged'},
            endpoint: 'deadLetter',
            token: first.token,
          );
          expect(status, 200, reason: body);
          replies.add(body);
          return jsonDecode(body) as Map<String, Object?>;
        }

        final raw = await client.deadLetter.list(
          QueueFailureFilter(kind: QueueFailureKind.raw),
          limit: 10,
        );
        final delivery = await client.deadLetter.list(
          QueueFailureFilter(kind: QueueFailureKind.delivery),
          limit: 10,
        );
        expect(raw.failures.single.errorClass, 'invalid_json');
        expect(delivery.failures.single.errorClass, 'network');
        for (final (kind, page) in [
          (QueueFailureKind.raw, raw),
          (QueueFailureKind.delivery, delivery),
        ]) {
          final response = await wire('list', {
            'filter': QueueFailureFilter(kind: kind).toJson(),
            'limit': 10,
          });
          expect(fields(response).toSet(), fields(page.toJson()).toSet());
          expect(
            (response['failures']! as List<Object?>).single,
            isA<Map<String, Object?>>().having(
              (row) => row['occurrence'],
              'occurrence',
              page.failures.single.occurrence,
            ),
          );
        }
        final before = await client.deadLetter.status();
        expect(
          fields(await wire('status')).toSet(),
          fields(before.toJson()).toSet(),
        );
        final replayedRaw = await wire('replay', {
          'kind': QueueFailureKind.raw.name,
          'occurrence': raw.failures.single.occurrence,
        });
        final result = QueueReplayResult.fromJson(replayedRaw);
        expect(result.queued, 1);
        expect(fields(replayedRaw).toSet(), fields(result.toJson()).toSet());
        final status = await client.deadLetter.status();
        expect(status.pendingRows, 1);
        final refused = await client.deadLetter.replay(
          QueueFailureKind.delivery,
          delivery.failures.single.occurrence,
        );
        final directReplay = await wire('replay', {
          'kind': QueueFailureKind.delivery.name,
          'occurrence': delivery.failures.single.occurrence,
        });
        expect(fields(directReplay).toSet(), fields(refused.toJson()).toSet());
        final filter = QueueFailureFilter(kind: QueueFailureKind.delivery);
        final refusedBatch = await client.deadLetter.replayBatch(
          filter,
          limit: 10,
        );
        expect(refusedBatch.items, hasLength(1));
        final directBatch = await wire('replayBatch', {
          'filter': filter.toJson(),
          'limit': 10,
        });
        expect(
          fields(directBatch).toSet(),
          fields(refusedBatch.toJson()).toSet(),
        );
        await failRaw(2);
        final batch = await p
            .client(child, second.token)
            .deadLetter
            .replayBatch(
              QueueFailureFilter(kind: QueueFailureKind.raw),
              limit: 10,
            );
        expect(batch.queued, 2);
        final audit = await pg.execute(
          'SELECT actor_kind,actor_ref,entity_id,entity_version FROM activity '
          "WHERE change_kind='dead_letter_replayed' ORDER BY id",
        );
        expect(audit.map((row) => row.toList()), [
          ['machine', 'demo-runner', 4242, 1],
          ['operator', first.actor, raw.failures.single.occurrence, 1],
          ['operator', second.actor, 0, 2],
        ]);
        final wireBodies = replies.join('\n');
        final logs = (await pg.execute('''
          SELECT row_to_json(s)::text FROM serverpod_session_log s
          UNION ALL SELECT row_to_json(l)::text FROM serverpod_log l
          UNION ALL SELECT row_to_json(q)::text FROM serverpod_query_log q
        ''')).map((row) => row.single).join('\n');
        for (final canary in [
          first.token,
          second.token,
          'raw-canary',
          'destination-canary',
          'reference-canary',
          'commitment-canary',
          'delivery-canary',
        ]) {
          expect(wireBodies, isNot(contains(canary)));
          expect(
            wireBodies,
            isNot(contains(base64.encode(utf8.encode(canary)))),
          );
          expect(child.output, isNot(contains(canary)));
          expect(logs, isNot(contains(canary)));
        }
      } on ServerpodClientException catch (error) {
        fail('Operator request failed ($error):\n${child.output}');
      }
    });
  }, timeout: timeout);

  test('malformed_replay_continuations_do_not_requeue_or_audit', () async {
    await withOperatorProcess((p) async {
      final api = await p.start();
      final pg = await p.connect();
      final client = p.client(
        api,
        (await p.join(api, 'admin-too', PersonRole.admin)).token,
      );
      await pg.seedPayload('''
          WITH raw AS (
            INSERT INTO raw_inbox(observed_at,raw_id,source_id,body,body_sha256,content_type,status)
            SELECT now(),gen_random_uuid(),'$outputSource',decode('ff','hex'),'digest','application/json','failed'
            FROM generate_series(1,3) RETURNING observed_at,raw_id,source_id
          ) SELECT correlia_record_raw_failure(observed_at,raw_id,source_id,NULL,'invalid_json',NULL,now())
          FROM raw
        ''');
      final filter = QueueFailureFilter(kind: QueueFailureKind.raw);
      final first = await client.deadLetter.replayBatch(filter, limit: 1);
      expect(first.queued, 1);
      final cursor = first.continuation!;
      final cursorBytes = base64Url.decode(base64Url.normalize(cursor));
      final parts = jsonDecode(utf8.decode(cursorBytes)) as List<Object?>;
      String encode(List<Object?> data) =>
          base64Url.encode(utf8.encode(jsonEncode(data))).replaceAll('=', '');
      final reversedTime = [...parts]..[1] = (parts[3]! as int) - 1;
      final reversedId = [...parts]..[2] = (parts[4]! as int) - 1;
      final firstByte = cursor.codeUnitAt(0).toRadixString(16);
      for (final malformed in [
        '%$firstByte${cursor.substring(1)}',
        encode(reversedTime),
        encode(reversedId),
        encode(parts.take(4).toList()),
      ]) {
        await expectLater(
          client.deadLetter.replayBatch(
            filter,
            limit: 1,
            continuation: malformed,
          ),
          throwsA(
            isA<QueueOperatorException>().having(
              (error) => error.code,
              'code',
              'invalid_continuation',
            ),
          ),
        );
      }
      final counts = (await pg.execute('''
          SELECT (SELECT count(*) FROM raw_inbox WHERE status='pending'),
            (SELECT count(*) FROM activity WHERE change_kind='dead_letter_replayed')
        ''')).single;
      expect(counts.toList(), [1, 1]);
      expect(
        (await client.deadLetter.replayBatch(
          filter,
          limit: 1,
          continuation: cursor,
        )).queued,
        1,
      );
    });
  }, timeout: timeout);

  test('fileless_api_replays_with_the_configured_encryption_key', () async {
    await withOutputProcess((db, env, _, children) async {
      final publisher = await ChildServer.startOnSharedCluster(
        serverDir: Directory.current,
        database: db,
        args: ['--mode', 'test', '--apply-migrations', '--process-role', 'api'],
        environment: env,
      );
      children.add(publisher);
      await publisher.waitForReadyEvent();
      final pg = await outputConnection(db);
      try {
        await pg.seedPayload('''
          INSERT INTO outbox (created_at,delivery_id,event_observed_at,event_id,event_disposition,output_id,
            config_snapshot_id,target_url,signing_key_ref,signing_key_commitment,payload,status,dead_reason)
          SELECT now(),gen_random_uuid(),now(),gen_random_uuid(),'ready','$outputId',
            a."snapshotId",o->>'url',o->>'signing_key_ref',o->>'signing_key_commitment',
            convert_to('{}','UTF8'),'dead','network'
          FROM ingest_active_config a JOIN ingest_config_snapshot s USING ("snapshotId")
          CROSS JOIN LATERAL jsonb_array_elements(s."publicJson"::jsonb->'outputs') o
        ''');
        final people = TestPeople(await SmtpReceiver.start());
        addTearDown(people.close);
        final child = await ChildServer.startOnSharedCluster(
          serverDir: Directory.current,
          database: db,
          args: [
            '--mode',
            'test',
            '--apply-migrations',
            '--process-role',
            'api',
          ],
          environment: {
            ...people.smtp,
            'CORRELIA_SECRET_KEY_FILE': db.secretKeyFile,
          },
        );
        children.add(child);
        await child.waitForReadyEvent();
        final client = people.client(
          child,
          (await people.join(child, 'admin-too', PersonRole.admin)).token,
        );
        final page = await client.deadLetter.list(
          QueueFailureFilter(kind: QueueFailureKind.delivery),
          limit: 10,
        );
        final result = await client.deadLetter.replay(
          QueueFailureKind.delivery,
          page.failures.single.occurrence,
        );
        expect(result.items.single.outcome, 'queued');
        expect(
          (await pg.execute('SELECT status FROM outbox')).single[0],
          'queued',
        );
      } finally {
        await pg.close();
      }
    });
  }, timeout: timeout);

  test('a_selection_grants_no_access', () async {
    await withOperatorProcess((p) async {
      final retired = await retiredOperatorFiles(
        '${p.environment['TEST_GATE_PATH']}-old',
      );
      final api = await p.start(overrides: retired);
      final pg = await p.connect();
      await _seedFailures(pg);
      final person = await p.join(api, 'selector', PersonRole.admin);
      final queue = p.client(api, person.token).deadLetter;
      final (:calls, :listed, :replayed) = await _select(queue);
      final before = await _work(pg);

      final admin = await p.admin(api);
      for (final role in <PersonRole>[.incidentOperator, .viewer]) {
        await admin.changeRole('selector@example.test', role);
        await _expectDenied(api, person.token, calls);
      }
      await forEachDeniedCaller(p, api, retired, (_, call) async {
        for (final (method, args) in calls) {
          _expectHidden(await call('deadLetter', method, args));
        }
      });
      expect(await _work(pg), before);

      // The selections were good all along. Only the role was missing.
      await admin.changeRole('selector@example.test', PersonRole.admin);
      final next = await queue.list(
        _raw,
        limit: 1,
        continuation: listed.continuation,
      );
      expect(
        next.failures.single.occurrence,
        isNot(listed.failures.single.occurrence),
      );
      final more = await queue.replayBatch(
        _delivery,
        limit: 1,
        continuation: replayed.continuation,
      );
      expect(
        more.items.single.occurrence,
        isNot(replayed.items.single.occurrence),
      );
    });
  }, timeout: timeout);

  test('operators_cannot_inspect_failures', () async {
    await withOperatorProcess((p) async {
      final api = await p.start();
      final pg = await p.connect();
      await _seedFailures(pg);
      final selector = await p.join(api, 'selector', PersonRole.admin);
      final (:calls, :listed, replayed: _) = await _select(
        p.client(api, selector.token).deadLetter,
      );
      final operator = await p.join(api, 'operator');
      final viewer = await p.join(api, 'viewer', PersonRole.viewer);
      final before = await _work(pg);
      expect(
        await _expectDenied(api, operator.token, calls),
        await _expectDenied(api, viewer.token, calls),
      );
      expect(await _work(pg), before);

      final admin = await p.admin(api);
      final queue = p.client(api, operator.token).deadLetter;
      await admin.changeRole('operator@example.test', PersonRole.admin);
      expect((await queue.status()).pendingRows, 0);
      expect((await queue.list(_raw, limit: 10)).failures, hasLength(3));
      final eligible = listed.failures.single.occurrence;
      expect((await queue.replay(QueueFailureKind.raw, eligible)).queued, 1);
      final after = await _work(pg);
      await admin.changeRole(
        'operator@example.test',
        PersonRole.incidentOperator,
      );
      await _expectDenied(api, operator.token, calls);
      expect(await _work(pg), after);
    });
  }, timeout: timeout);
}

final _raw = QueueFailureFilter(kind: QueueFailureKind.raw);
final _delivery = QueueFailureFilter(kind: QueueFailureKind.delivery);

/// Queue methods with their arguments.
typedef _Calls = List<(String method, Map<String, Object?> args)>;

/// Adds three failures of each kind.
///
/// No output matches the deliveries, so a replay page refuses them and leaves
/// its continuation without giving a worker anything to do.
Future<void> _seedFailures(Connection pg) async {
  await pg.seedPayload('''
    WITH raw AS (
      INSERT INTO raw_inbox(observed_at,raw_id,source_id,body,body_sha256,content_type,status)
      SELECT now(),gen_random_uuid(),'$outputSource',decode('ff','hex'),'digest','application/json','failed'
      FROM generate_series(1,3) RETURNING observed_at,raw_id,source_id
    ) SELECT correlia_record_raw_failure(observed_at,raw_id,source_id,NULL,'invalid_json',NULL,now()) FROM raw
  ''');
  await pg.seedPayload('''
    INSERT INTO outbox (created_at,delivery_id,event_observed_at,event_id,event_disposition,output_id,
      config_snapshot_id,target_url,signing_key_ref,signing_key_commitment,payload,status,dead_reason)
    SELECT now(),gen_random_uuid(),now(),gen_random_uuid(),'accepted','$outputId',
      'old-snapshot','https://example.test/','key','commitment',convert_to('{}','UTF8'),'dead','network'
    FROM generate_series(1,3)
  ''');
}

/// Everything a queue call could change.
Future<List<String>> _work(Connection pg) async => [
  for (final from in [
    'raw_inbox t',
    'pipeline_dead_letter t',
    'pipeline_pending t',
    'pipeline_output_capacity t',
    'outbox t',
    'delivery_attempts t',
    "activity t WHERE change_kind='dead_letter_replayed'",
  ])
    '${await pg.execute('SELECT t::text FROM $from ORDER BY 1')}',
];

/// Takes a page of each kind as an admin and returns every queue call with
/// that selection, and with input the server would refuse.
Future<({_Calls calls, QueueFailurePage listed, QueueReplayResult replayed})>
_select(EndpointDeadLetter queue) async {
  final listed = await queue.list(_raw, limit: 1);
  final replayed = await queue.replayBatch(_delivery, limit: 1);
  expect(replayed.queued, 0);
  final raw = {'filter': _raw.toJson(), 'limit': 1};
  final delivery = {'filter': _delivery.toJson(), 'limit': 1};
  return (
    calls: [
      ('status', <String, Object?>{}),
      for (final (method, continued) in [
        ('list', {...raw, 'continuation': listed.continuation}),
        ('replayBatch', {...delivery, 'continuation': replayed.continuation}),
      ]) ...[
        (method, raw),
        (method, delivery),
        (method, continued),
        (method, {...raw, 'continuation': 'malformed'}),
        (method, {...raw, 'limit': -1}),
      ],
      for (final (kind, occurrence) in [
        (QueueFailureKind.raw, listed.failures.single.occurrence),
        (QueueFailureKind.delivery, replayed.items.single.occurrence),
        (QueueFailureKind.raw, 999999),
      ])
        ('replay', {'kind': kind.name, 'occurrence': occurrence}),
    ],
    listed: listed,
    replayed: replayed,
  );
}

/// Checks that [calls] get the role refusal and nothing else, and returns the
/// replies.
Future<List<OperatorWireReply>> _expectDenied(
  ChildServer api,
  String token,
  _Calls calls,
) async {
  final replies = <OperatorWireReply>[];
  for (final (method, args) in calls) {
    final reply = await operatorRpc(
      api,
      method,
      args,
      endpoint: 'deadLetter',
      token: token,
    );
    expect(reply.status, HttpStatus.badRequest, reason: method);
    expect(operatorError(reply), 'operator_access_denied', reason: method);
    _expectHidden(reply);
    replies.add(reply);
  }
  return replies;
}

/// Checks that a refusal tells nothing about failures, pressure or the input.
void _expectHidden(OperatorWireReply reply) {
  for (final detail in [
    'invalid_',
    'network',
    outputSource,
    outputId,
    'occurrence',
    'pendingRows',
  ]) {
    expect(reply.body, isNot(contains(detail)));
  }
}
