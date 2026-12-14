import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../generated/protocol.dart';
import '../incident/incident_operator_repository.dart';
import '../incident/incident_writer.dart';
import 'incident_snapshot.dart';
import 'queue_intents.dart';

/// Queues all of an action's subscriber copies or aborts the action.
Future<void> publishOperatorIncidents(
  OperatorTransaction sql,
  DateTime now,
  List<OperatorIncidentEffect> effects, {
  IncidentOperatorProbe? probe,
}) async {
  if (effects.isEmpty) return;
  // Finalizers and the pipeline also acquire the parent before the lanes.
  await sql.query('LOCK TABLE ONLY outbox IN ROW EXCLUSIVE MODE');
  final registry = await sql.query(
    'SELECT "snapshotId" FROM ingest_active_config WHERE singleton=1 FOR SHARE',
  );
  if (registry.isEmpty) return;
  final pin = registry.single[0] as String;
  // A new statement sees the snapshot inserted by a publisher we waited for.
  final document =
      jsonDecode(
            (await sql.query(
                  '''
    SELECT correlia_queue_snapshot("publicJson")::text FROM ingest_config_snapshot WHERE "snapshotId"=@pin
  ''',
                  {'pin': pin},
                )).single[0]
                as String,
          )
          as Map<String, Object?>;
  final subscribed =
      (document['incident_output_ids'] as List<Object?>? ?? const [])
          .cast<String>()
          .toSet();
  if (subscribed.isEmpty) return;
  final destinations = [
    for (final item
        in (document['outputs'] as List<Object?>).cast<Map<String, Object?>>())
      if (subscribed.contains(item['id'])) QueueDestination.fromSnapshot(item),
  ];
  final intents = <QueueIntent>[];
  var bytes = 0;
  for (final OperatorIncidentEffect(:activityId, :state) in effects) {
    final message = const Uuid().v4();
    final payload = encodeIncidentSnapshot(state, message, causeEventId: null);
    if (payload.length > maxIncidentSnapshotBytes) {
      throw IncidentOperatorException(code: 'output_capacity');
    }
    bytes += payload.length;
    final origin = OperatorIntentOrigin(activityId);
    for (final destination in destinations) {
      intents.add((
        origin: origin,
        messageId: message,
        destination: destination,
        payload: payload,
      ));
    }
  }
  final session = sql.session, tx = sql.transaction;
  await sql.beforeQuery();
  final limits = await lockOutputCapacity(session, tx, subscribed);
  for (final id in subscribed) {
    if (limits[id]?.fits(effects.length, bytes) != true) {
      throw IncidentOperatorException(code: 'output_capacity');
    }
  }
  await probe?.call(IncidentOperatorPhase.outputLocked, tx);
  await sql.beforeQuery();
  await lockOutputCommitments(session, tx, pin, subscribed);
  await sql.query('SELECT correlia_lock_outbox_insert(@now,@outputs::jsonb)', {
    'now': now,
    'outputs': jsonEncode(subscribed.toList()),
  });
  await sql.beforeQuery();
  await insertQueueIntents(session, tx, pin, now, intents);
  for (final MapEntry(key: id, value: cap) in limits.entries) {
    if (cap.rows == effects.length || cap.bytes == bytes) {
      await sql.beforeQuery();
      await recordOutputOverflow(session, tx, id, now, reason: 'saturated');
    }
  }
  final retained = await sql.query("SELECT correlia_storage_settle('accept')");
  if (retained.single[0] != true) {
    throw IncidentOperatorException(code: 'storage_capacity');
  }
}
