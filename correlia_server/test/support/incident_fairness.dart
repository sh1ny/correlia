import 'dart:convert';

import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';

import '../db/ingest_config_test.dart' show outputId, sourceId, token;
import '../unit/correlation/fixture.dart';
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;
import 'incident_fixture.dart';
import 'secret_fixture.dart';
import 'storage_budget.dart';

const smallSource = '66666666-6666-4666-8666-666666666666';

const _otherWide = '77777777-7777-4777-8777-777777777777';

/// Installs independent sources whose firings all match every rule.
Future<void> publishFairness(
  Session session,
  DateTime Function() clock, {
  int rules = 32,
  bool competing = false,
  bool subscribe = false,
  bool block = false,
}) async {
  await IncidentHarness.reset(session);
  await IngestConfigRepository(
    session,
    secretStore: testSecretStore,
  ).publishConfig(
    {
      'format_version': 2,
      'revision': 1,
      'expected_active_snapshot': null,
      'sources': [
        for (final source in [sourceId, smallSource, if (competing) _otherWide])
          {
            'id': source,
            'kind': 'alertmanager',
            'enabled': true,
            'credentials': [
              {
                'ref': switch (source) {
                  sourceId => 'large',
                  smallSource => 'small',
                  _ => 'other',
                },
                'type': 'bearer',
              },
            ],
            'output_ids': <String>[if (block && source == sourceId) outputId],
          },
      ],
      'outputs': <Object?>[
        if (subscribe || block)
          {
            'id': outputId,
            'kind': 'webhook',
            'url': 'http://127.0.0.1:9099/events',
            'signing_key_ref': 'key',
          },
      ],
      if (subscribe) 'incident_output_ids': [outputId],
      if (block)
        'pipeline_operations': {
          'output_budgets': {
            outputId: {'max_rows': 16384, 'overflow_policy': 'block_ingest'},
          },
        },
      'correlation': correlationSection([
        for (var i = 0; i < rules; i++)
          incidentRule('rule-$i', keys: ['host'], count: 1),
      ]),
    },
    {
      'large': token(3),
      'small': token(4),
      if (competing) 'other': token(5),
      if (subscribe || block) 'key': token(2),
    },
    runMode: 'test',
    clock: clock,
  );
  if (block) {
    await session.db.seedStorageExecute(
      '''INSERT INTO outbox(created_at,delivery_id,event_observed_at,event_id,event_disposition,
       output_id,config_snapshot_id,target_url,signing_key_ref,signing_key_commitment,payload)
       SELECT correlia_now(),gen_random_uuid(),correlia_now(),gen_random_uuid(),'ready','$outputId',"snapshotId",
       'http://127.0.0.1:9099/events','key','old',convert_to('x','UTF8')
       FROM ingest_active_config CROSS JOIN generate_series(1,16383)''',
    );
  }
}

/// Stores an unpinned Alertmanager receipt. Each tag selects disjoint hosts.
Future<void> storeFairness(
  Session session,
  DateTime now,
  String id,
  String tag, {
  required bool wide,
  bool second = false,
  bool grouped = false,
}) async {
  final start = now.toIso8601String();
  final body = utf8.encode(
    jsonEncode(
      payload.groupOf([
        for (var i = 0; i < (wide ? 1000 : 1); i++)
          payload.alert(
            startsAt: start,
            labels: {
              'alertname': 'Contention',
              'host': '$tag-${grouped ? i % 13 : i}',
              if (grouped) 'service': 'check-$i',
              'severity': 'warning',
            },
          ),
      ]),
    ),
  );
  await session.db.seedStorageExecute(
    '''INSERT INTO raw_inbox
(observed_at,raw_id,source_id,body,body_sha256,content_type)
VALUES (@at,@id::uuid,@source::uuid,@body,@digest,'application/json')''',
    parameters: QueryParameters.named({
      'at': now,
      'id': id,
      'source': !wide
          ? smallSource
          : second
          ? _otherWide
          : sourceId,
      'body': body,
      'digest': sha256.convert(body).toString(),
    }),
  );
}
