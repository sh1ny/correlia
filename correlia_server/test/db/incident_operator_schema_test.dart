import 'package:correlia_server/src/output/output_relay.dart';
import 'package:correlia_server/src/schema/schema_steps.dart';
import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/secret_fixture.dart';
import '../support/storage_budget.dart';
import 'output_relay_test.dart' as relay_fixture;

final _now = DateTime.utc(2026, 11, 10, 12);
const _request = '3ea06e31-130c-46c0-ae48-3c45d05886c9';
const _event = "'21979ae9-5000-4444-9226-8812f5dfd692'";
const _activity = 1000;
const _output = '52a53ac1-b084-4fc6-9aff-e8146759f694';
const _seedIncidents = '''
INSERT INTO incidents(id,tenant,rule_id,group_digest,lock_key,display_parts,status,
  admission_open,admission_end,opened_seconds,opened_nanos,snapshot_id,
  threshold_unit,threshold_count,reopen_seconds,version,created_at,updated_at)
SELECT id,'default','r',id::text,id,'[]','open',true,NULL,0,0,'snapshot',
  'observations',1,0,1,correlia_now(),correlia_now() FROM generate_series(1,2) id
''';

Matcher _sqlState(String state) => throwsA(
  isA<DatabaseQueryException>().having((e) => e.code, 'SQLSTATE', state),
);

Future<void> _copy(
  Session session, {
  required int id,
  required String status,
  bool canonical = false,
  bool message = true,
  String origin = '$_activity',
  bool legacy = false,
}) => session.db.seedStorageSimpleExecute('''
INSERT INTO outbox (created_at,delivery_id,event_observed_at,event_id,
  event_disposition,output_id,config_snapshot_id,target_url,signing_key_ref,
  signing_key_commitment,payload,status,dead_reason,message_id
  ${legacy ? '' : ', operator_activity_id'})
VALUES (correlia_now(),'1413b3af-f5bf-40cc-b308-${id.toString().padLeft(12, '0')}',
  ${canonical ? "correlia_now(),$_event,'ready'" : 'NULL,NULL,NULL'},
  '$_output','snapshot','https://invalid.example/',
  'key','${sha256.convert(relay_fixture.key)}',convert_to('snapshot','UTF8'),'$status',
  ${status == 'dead' ? "'network'" : 'NULL'},${message ? 'gen_random_uuid()' : 'NULL'}
  ${legacy ? '' : ', $origin'})
''');

void main() {
  withServerpod(
    'incident console cutover',
    (builder, _) {
      test(
        'old operator commits are refused without rewriting old receipts',
        () async {
          final session = builder.build();
          addTearDown(session.close);
          await applySchemaSteps(session, [
            for (final step in schemaSteps)
              if (step.version < 26) step,
          ]);
          await installStorageFixture(session, _now);
          await session.db.unsafeSimpleExecute(_seedIncidents);
          String receipt(String actor) =>
              '''
          INSERT INTO incident_operator_requests(actor_ref,request_id,request_hash,created_at,deadline,result)
          VALUES ('$actor','$_request',decode(repeat('00',32),'hex'),correlia_now(),'infinity','{"id":"2"}')
        ''';
          await session.db.unsafeExecute(receipt('legacy'));
          await applySchemaSteps(session, schemaSteps);
          await expectLater(
            session.db.transaction((tx) async {
              await session.db.unsafeExecute(
                receipt('outdated'),
                transaction: tx,
              );
              await session.db.unsafeExecute(
                'UPDATE incidents SET version=2 WHERE id=2',
                transaction: tx,
              );
            }),
            _sqlState('55000'),
          );
          expect(
            (await session.db.unsafeQuery(
              "SELECT actor_ref,result->>'id' FROM incident_operator_requests",
            )).single.toList(),
            ['legacy', '2'],
          );
          expect(
            (await session.db.unsafeQuery(
              'SELECT version FROM incidents WHERE id=2',
            )).single[0],
            1,
          );
        },
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
  withServerpod(
    'incident operator schema',
    (builder, _) {
      test(
        'fresh install protects provenance, a pair, private notes and receipts',
        () async {
          final session = builder.build();
          addTearDown(session.close);
          await applySchemaSteps(session, schemaSteps);
          await installStorageFixture(session, _now);
          await session.db.unsafeSimpleExecute(_seedIncidents);
          await session.db.unsafeExecute('''
          UPDATE incidents SET admission_open=false,admission_end='split',
            split_from_id=1,group_digest='1' WHERE id=2
        ''');
          expect(
            (await session.db.unsafeQuery('''
            SELECT id FROM incidents WHERE tenant='default' AND rule_id='r'
              AND group_digest='1' AND split_from_id IS NULL ORDER BY id DESC LIMIT 1
          ''')).single[0],
            1,
          );
          await session.db.unsafeSimpleExecute('''
          INSERT INTO incident_links VALUES (1,2,'split',correlia_now());
          INSERT INTO incident_links VALUES (2,1,'manual',correlia_now())
            ON CONFLICT DO NOTHING;
          INSERT INTO incident_notes(incident_id,note_version,actor_ref,created_at,body)
            VALUES (2,1,'alpha',correlia_now(),'maintenance window');
        ''');
          expect(
            (await session.db.unsafeQuery(
              'SELECT reason FROM incident_links',
            )).single[0],
            'split',
          );
          await expectLater(
            session.db.unsafeExecute('''
          INSERT INTO incident_notes(incident_id,note_version,actor_ref,created_at,body)
            VALUES (2,1,'bravo',correlia_now(),'accidental duplicate')
        '''),
            _sqlState('23505'),
          );
          await expectLater(
            session.db.unsafeExecute('''
          INSERT INTO incident_notes(incident_id,note_version,actor_ref,created_at,body)
            VALUES (2,2,'alpha',correlia_now(),repeat('ø',2049))
        '''),
            _sqlState('23514'),
          );

          String receipt(
            String actor,
            String deadline, {
            String result = "'{\"id\":\"2\"}'",
          }) =>
              '''
          INSERT INTO incident_operator_requests(actor_ref,request_id,request_hash,created_at,deadline,result,writer_version)
            VALUES ('$actor','$_request',decode(repeat('00',32),'hex'),correlia_now(),$deadline,$result,1)
        ''';
          await session.db.unsafeSimpleExecute('''
          ${receipt('alpha', "'infinity'")}; ${receipt('bravo', "'infinity'")};
        ''');
          await expectLater(
            session.db.unsafeExecute(receipt('alpha', "'infinity'")),
            _sqlState('23505'),
          );
          await expectLater(
            session.db.transaction((tx) async {
              await session.db.unsafeExecute(
                receipt('charlie', "'-infinity'"),
                transaction: tx,
              );
              await session.db.unsafeExecute(
                'UPDATE incidents SET version=2 WHERE id=2',
                transaction: tx,
              );
            }),
            _sqlState('57014'),
          );
          await expectLater(
            session.db.transaction((tx) async {
              await session.db.unsafeExecute(
                receipt('charlie', "'infinity'", result: 'NULL'),
                transaction: tx,
              );
            }),
            _sqlState('23514'),
          );
          expect(
            (await session.db.unsafeQuery(
              'SELECT version FROM incidents WHERE id=2',
            )).single[0],
            1,
          );
          expect(
            (await session.db.unsafeQuery(
              'SELECT actor_ref FROM incident_operator_requests ORDER BY actor_ref',
            )).map((row) => row[0]),
            ['alpha', 'bravo'],
          );
        },
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
  withServerpod(
    'populated incident operator upgrade',
    (builder, _) {
      test(
        'canonical copies survive upgrade and cause-less copies settle and expire',
        () async {
          final session = builder.build();
          addTearDown(session.close);
          await applySchemaSteps(session, [
            for (final step in schemaSteps)
              if (step.version < 25) step,
          ]);
          await installStorageFixture(session, _now);
          await session.db.unsafeSimpleExecute(_seedIncidents);
          var id = 0;
          for (final status in ['queued', 'delivered', 'dead']) {
            await _copy(
              session,
              id: ++id,
              status: status,
              canonical: true,
              message: false,
              legacy: true,
            );
          }
          await expectLater(
            _copy(session, id: 4, status: 'queued', legacy: true),
            _sqlState('23502'),
          );
          await expectLater(
            session.db.unsafeExecute('''
          INSERT INTO incident_notification_intents(incident_id,kind,version,created_at)
          VALUES (1,'threshold_crossed',1,correlia_now())
        '''),
            _sqlState('23502'),
          );
          await session.db.unsafeSimpleExecute('''
          INSERT INTO activity(id,occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
          VALUES ($_activity,correlia_now(),'incident',2,1,'threshold_crossed','operator');
          INSERT INTO incident_notification_intents(incident_id,kind,version,cause_event_id,created_at)
          VALUES (1,'threshold_crossed',1,$_event,correlia_now());
        ''');
          Future<List<List<Object?>>> canonicalCopies() async =>
              (await session.db.unsafeQuery('''
              SELECT delivery_id::text,event_id::text,status,payload FROM outbox
              WHERE event_id IS NOT NULL ORDER BY delivery_id
            ''')).map((row) => row.toList()).toList();
          final before = await canonicalCopies();
          final storageBefore = await reconcileStorage(session);
          await session.db.unsafeSimpleExecute('''
            INSERT INTO incident_links VALUES
              (1,2,'cap',correlia_now()), (2,1,'resolved',correlia_now());
          ''');
          await expectLater(
            applySchemaSteps(session, schemaSteps),
            throwsA(
              isA<SchemaStepException>().having(
                (e) => e.version,
                'version',
                25,
              ),
            ),
          );
          expect(
            (await session.db.unsafeQuery(
              'SELECT reason FROM incident_links ORDER BY predecessor_id',
            )).map((row) => row[0]),
            ['cap', 'resolved'],
          );
          await session.db.unsafeExecute(
            'DELETE FROM incident_links WHERE predecessor_id=2',
          );
          await applySchemaSteps(session, schemaSteps);
          await applySchemaSteps(session, schemaSteps);
          expect(await canonicalCopies(), before);
          expect(await reconcileStorage(session), storageBefore);
          for (final shape in [
            (true, true, '$_activity'),
            (false, true, 'NULL'),
            (false, false, '$_activity'),
          ]) {
            await expectLater(
              _copy(
                session,
                id: 4,
                status: 'queued',
                canonical: shape.$1,
                message: shape.$2,
                origin: shape.$3,
              ),
              _sqlState('23514'),
            );
          }
          await _copy(session, id: 4, status: 'queued');
          await session.db.unsafeExecute('''
          INSERT INTO incident_notification_intents(incident_id,kind,version,operator_activity_id,created_at)
          VALUES (2,'threshold_crossed',1,$_activity,correlia_now())
        ''');
          expect(
            (await session.db.unsafeQuery('''
            SELECT cause_event_id::text,operator_activity_id FROM incident_notification_intents ORDER BY incident_id
          ''')).map((row) => row.toList()),
            [
              [_event.replaceAll("'", ''), null],
              [null, _activity],
            ],
          );
          expect(
            (await session.db.unsafeQuery(
              'SELECT protected_count FROM pipeline_event_reference',
            )).single[0],
            2,
          );
          final measured = await reconcileStorage(session);
          expect(measured.retained - storageBefore.retained, 8);
          await seedSigningSecret(session, 'key', relay_fixture.key);
          final relay = OutputRelayRepository(
            session,
            testSecretResolver(session).resolve,
          );
          final canonical = (await relay.claim(_output))!.claims.single;
          expect(canonical.eventId, _event.replaceAll("'", ''));
          expect(
            await relay.complete(canonical, const DeliveryRetryable('network')),
            isTrue,
          );
          final operatorCopy = (await relay.claim(_output))!.claims.single;
          expect(
            operatorCopy.eventId,
            (await session.db.unsafeQuery(
              'SELECT message_id::text FROM outbox WHERE operator_activity_id=$_activity',
            )).single[0],
          );
          expect(
            await relay.complete(
              operatorCopy,
              const DeliveryPermanent('http_permanent'),
            ),
            isTrue,
          );
          expect(
            (await session.db.unsafeQuery('''
            SELECT correlia_expire_dead_letters(correlia_now(),correlia_now(),10)
          ''')).single[0],
            2,
          );
          expect(
            (await session.db.unsafeQuery(
              'SELECT status FROM outbox WHERE operator_activity_id=$_activity',
            )).single[0],
            'discarded',
          );
          expect(
            (await session.db.unsafeQuery(
              'SELECT protected_count FROM pipeline_event_reference',
            )).single[0],
            1,
          );
          expect(
            (await session.db.unsafeQuery(
              'SELECT used_rows,live_rows FROM pipeline_output_capacity',
            )).single.toList(),
            [1, 1],
          );
          expect(await reconcileStorage(session), measured);
        },
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
