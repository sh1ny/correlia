import 'dart:convert';
import 'dart:typed_data';

import '../incident/incident_writer.dart';

/// The byte bound shared by pipeline and manual incident deliveries.
const maxIncidentSnapshotBytes = 2048;

/// Encodes one ledger version, without group values or operator-private data.
Uint8List encodeIncidentSnapshot(
  IncidentProjection effect,
  String id, {
  required String? causeEventId,
}) => utf8.encode(
  jsonEncode({
    'specversion': '1.0',
    'type': 'io.correlia.incident.v1',
    'source': 'urn:correlia:incidents',
    'id': id,
    'subject': '${effect.id}',
    'time': effect.time.toIso8601String(),
    'datacontenttype': 'application/json',
    'data': {
      'tenant': effect.group.tenant,
      'incident_id': '${effect.id}',
      'version': '${effect.version}',
      'change_kind': effect.kind,
      'cause_event_id': causeEventId,
      if (effect.relatedId case final related?)
        'related_incident_id': '$related',
      'rule_id': effect.group.ruleId,
      'snapshot_id': effect.snapshotId,
      'group_digest': effect.group.groupDigest,
      'status': effect.status.wire,
      'admission_open': effect.admissionOpen,
      'crossed': effect.crossed,
      'active_members': effect.activeMembers,
      'distinct_hosts': effect.distinctHosts,
      'observation_count': '${effect.observations}',
      'current_severity': effect.current?.name,
      'peak_severity': effect.peak?.name,
    },
  }),
);
