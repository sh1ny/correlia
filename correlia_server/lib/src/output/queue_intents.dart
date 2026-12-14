import 'dart:convert';
import 'dart:typed_data';

import 'package:serverpod/serverpod.dart';

import '../ingest/bootstrap.dart' show sha256Digest;

/// The immutable destination and signing definition used at insertion.
final class QueueDestination {
  QueueDestination.fromSnapshot(Map<String, Object?> output)
    : id = output['id']! as String,
      kind = output['kind']! as String,
      definitionDigest = output['kind'] == 'plugin'
          ? sha256Digest(output)
          : null,
      url = output['url'] as String?,
      reference = output['signing_key_ref'] as String?,
      commitment = output['signing_key_commitment'] as String?;

  final String id;
  final String kind;
  final String? definitionDigest;
  final String? url;
  final String? reference;
  final String? commitment;
}

/// A durable queue origin, either a sender observation or an operator effect.
sealed class IntentOrigin {
  const IntentOrigin();
}

final class CanonicalIntentOrigin extends IntentOrigin {
  const CanonicalIntentOrigin(this.observed, this.event, this.disposition);

  final DateTime observed;
  final String event;
  final String disposition;
}

final class OperatorIntentOrigin extends IntentOrigin {
  const OperatorIntentOrigin(this.activityId);

  final int activityId;
}

/// One staged intent. Its immutable payload can be shared across destinations.
typedef QueueIntent = ({
  IntentOrigin origin,
  String? messageId,
  QueueDestination destination,
  Uint8List payload,
});

/// A capacity row read under its output-ID lock. The caller consumes slots in
/// semantic intent order while keeping that lock through the database write.
final class OutputCapacity {
  OutputCapacity._(this.rows, this.bytes, this.blocking);

  int rows;
  int bytes;
  final bool blocking;

  bool fits(int neededRows, int neededBytes) =>
      rows >= neededRows && bytes >= neededBytes;

  bool take(int size) {
    if (!fits(1, size)) return false;
    rows--;
    bytes -= size;
    return true;
  }
}

/// Locks output budgets in the same order as config publication and replay.
///
/// Only one-shot overflow notices skip locked capacity rows.
Future<Map<String, OutputCapacity>> lockOutputCapacity(
  Session session,
  Transaction tx,
  Iterable<String> outputs, {
  bool skipLocked = false,
  bool nowait = false,
}) async => {
  for (final row in await session.db.unsafeQuery(
    '''SELECT output_id::text,max_rows-used_rows,max_payload_bytes-used_bytes,
       overflow_policy='block_ingest'
       FROM pipeline_output_capacity WHERE output_id IN (
         SELECT value::uuid FROM jsonb_array_elements_text(@outputs::jsonb))
       ORDER BY output_id FOR UPDATE ${skipLocked
        ? 'SKIP LOCKED'
        : nowait
        ? 'NOWAIT'
        : ''}''',
    parameters: QueryParameters.named({
      'outputs': jsonEncode(outputs.toList()),
    }),
    transaction: tx,
    timeoutInSeconds: 5,
  ))
    row[0]! as String: OutputCapacity._(
      row[1]! as int,
      row[2]! as int,
      row[3]! as bool,
    ),
};

/// Locks the distinct historical tuples a set of output definitions can use.
Future<void> lockOutputCommitments(
  Session session,
  Transaction tx,
  String pin,
  Iterable<String> outputs, {
  bool nowait = false,
}) async {
  await session.db.unsafeQuery(
    '''SELECT c.reference FROM pipeline_output_commitment c WHERE EXISTS (
      SELECT 1 FROM jsonb_array_elements_text(@outputs::jsonb) ids(id)
      CROSS JOIN LATERAL correlia_snapshot_output_commitments(@pin,ids.id::uuid) r
      WHERE (r.reference,r.commitment,r.kind)=(c.reference,c.commitment,c.kind))
      ORDER BY c.reference,c.commitment,c.kind FOR UPDATE${nowait ? ' NOWAIT' : ''}''',
    parameters: QueryParameters.named({
      'pin': pin,
      'outputs': jsonEncode(outputs.toList()),
    }),
    transaction: tx,
    timeoutInSeconds: 5,
  );
}

/// Inserts the accepted batch in order. Parent triggers account actual copies.
Future<void> insertQueueIntents(
  Session session,
  Transaction tx,
  String pin,
  DateTime created,
  List<QueueIntent> intents,
) async {
  final destinations = {for (final intent in intents) intent.destination};
  await session.db.unsafeExecute(
    '''INSERT INTO outbox
    (created_at,delivery_id,event_observed_at,event_id,event_disposition,message_id,output_id,
     config_snapshot_id,output_kind,definition_digest,target_url,signing_key_ref,signing_key_commitment,payload,
     operator_activity_id)
    SELECT @created,gen_random_uuid(),i.observed,i.event,i.disposition,i.message,i.destination,
           @pin,d.kind,d.digest,d.url,d.ref,d.commitment,i.payload,i.activity
    FROM unnest(@observed:_timestamptz,@events:_uuid,@dispositions:_text,@messages:_uuid,
                @outputs:_uuid,@payloads:_bytea,@activities:_int8) WITH ORDINALITY
      AS i(observed,event,disposition,message,destination,payload,activity,position)
    JOIN json_to_recordset(@definitions::json)
      AS d(id uuid,kind text,digest text,url text,ref text,commitment text)
      ON i.destination=d.id ORDER BY i.position''',
    parameters: QueryParameters.named({
      'created': created,
      'pin': pin,
      'observed': [
        for (final i in intents)
          switch (i.origin) {
            CanonicalIntentOrigin(:final observed) => observed,
            OperatorIntentOrigin() => null,
          },
      ],
      'events': [
        for (final i in intents)
          switch (i.origin) {
            CanonicalIntentOrigin(:final event) => event,
            OperatorIntentOrigin() => null,
          },
      ],
      'dispositions': [
        for (final i in intents)
          switch (i.origin) {
            CanonicalIntentOrigin(:final disposition) => disposition,
            OperatorIntentOrigin() => null,
          },
      ],
      'activities': [
        for (final i in intents)
          switch (i.origin) {
            OperatorIntentOrigin(:final activityId) => activityId,
            CanonicalIntentOrigin() => null,
          },
      ],
      'messages': [for (final i in intents) i.messageId],
      'outputs': [for (final i in intents) i.destination.id],
      'payloads': [for (final i in intents) i.payload],
      'definitions': jsonEncode([
        for (final d in destinations)
          {
            'id': d.id,
            'kind': d.kind,
            'digest': d.definitionDigest,
            'url': d.url,
            'ref': d.reference,
            'commitment': d.commitment,
          },
      ]),
    }),
    transaction: tx,
    timeoutInSeconds: 5,
  );
}

/// Records a grouped refusal or exact saturation for one already locked lane.
Future<void> recordOutputOverflow(
  Session session,
  Transaction tx,
  String output,
  DateTime now, {
  required String reason,
  int discarded = 0,
}) async {
  await session.db.unsafeQuery(
    'SELECT correlia_mark_overflow(@output::uuid,@reason,@discarded,@now)',
    parameters: QueryParameters.named({
      'output': output,
      'reason': reason,
      'discarded': discarded,
      'now': now,
    }),
    transaction: tx,
    timeoutInSeconds: 5,
  );
}
