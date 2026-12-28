import 'package:correlia_server/event.dart';

final observed = EventTimestamp.parse('2026-11-10T00:00:00.123456789Z');
final _sourceTime = EventTimestamp.fromParts(observed.seconds - 60, 0);

CanonicalEvent correlationEvent({
  String namespace = 'ops',
  String sourceKind = 'icinga2',
  String? host = 'host-a',
  String? service = 'redis',
  String observation = 'one',
  Map<String, IdentityComponent>? identity,
  Map<String, String> labels = const {},
  EventStatus status = EventStatus.firing,
  EventSeverity severity = EventSeverity.warning,
  EventTimestamp? observedAt,
}) => CanonicalEvent.create(
  source: SourceContext(
    sourceInstance: '11111111-1111-4111-8111-111111111111',
    sourceKind: sourceKind,
    namespace: namespace,
  ),
  kind: EventKind.state,
  status: status,
  severity: severity,
  summary: 'Example alert',
  identityFields:
      identity ??
      identityComponents({
        if (host == null && service == null) 'object': 'example',
        'host': ?host,
        'service': ?service,
      }),
  labels: labels,
  observationKey: ObservationKey.native(observation),
  observedAt: observedAt ?? observed,
  processedAt: EventTimestamp.fromParts(observed.seconds + 60, 0),
  raw: EventRawReference(ref: 'raw:example', sha256: '0' * 64, size: 1),
  pipeline: EventPipeline(version: 'example'),
  sourceTime: _sourceTime,
  reportedSourceTime: _sourceTime.toRfc3339(),
);

Map<String, Object?> correlationSection(List<Map<String, Object?>> rules) => {
  'language': 'matcher',
  'version': 1,
  'rules': rules,
};

Map<String, Object?> correlationRule(
  String id,
  Map<String, Object?> grouping, {
  int? priority,
  Map<String, Object?>? when,
  Map<String, Object?> threshold = const {'count': 3},
  Object? cap,
  Object? reopen,
  String? team,
}) => {
  'id': id,
  'team': ?team,
  'when': when ?? {'field': 'summary', 'op': 'exists'},
  'group_by': grouping,
  'priority': ?priority,
  'threshold': threshold,
  'max_open_seconds': ?cap,
  'reopen_seconds': ?reopen,
};
