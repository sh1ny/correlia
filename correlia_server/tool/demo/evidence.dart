import 'dart:convert';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/event.dart';
import 'package:crypto/crypto.dart';

import 'observations.dart';

/// The broker route used by every observation and the separate replay lane.
const demoNatsOutput = 'e0000000-0000-4000-8000-000000000001';
const demoWebhookOutput = 'f0000000-0000-4000-8000-000000000001';

/// One failed comparison, with no wire body or credentials in its message.
final class DemoEvidenceError implements Exception {
  const DemoEvidenceError(
    this.scenario,
    this.field,
    this.expected,
    this.actual,
  );

  final String scenario;
  final String field;
  final Object? expected;
  final Object? actual;

  @override
  String toString() => '$scenario: $field expected $expected, got $actual';
}

/// Lists one bounded, scoped page.
Future<List<QueueFailure>> listDemoFailures(
  EndpointDeadLetter queue,
  QueueFailureFilter filter,
) async {
  final page = await queue.list(filter, limit: 3);
  requireDemo(
    page.continuation,
    null,
    'dead letters',
    'unexpected continuation',
  );
  return page.failures;
}

/// Finds the named lane in a complete queue snapshot.
QueueOutputStatus demoOutputLane(QueueStatus status, String id) {
  final lane = status.outputs.where((e) => e.outputId == id).singleOrNull;
  requireDemo(
    !status.outputsTruncated && lane != null,
    true,
    'queue status',
    'scoped output lane',
  );
  return lane!;
}

/// Waits for evidence without extending the stage deadline on a retry.
Future<T> waitDemoEvidence<T>(
  String scenario,
  Future<T?> Function() check, {
  required Duration limit,
  void Function()? checkCancelled,
}) async {
  final clock = Stopwatch()..start();
  while (clock.elapsed < limit) {
    checkCancelled?.call();
    if (await check().timeout(limit - clock.elapsed) case final T result) {
      return result;
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  throw DemoEvidenceError(
    scenario,
    'deadline',
    'committed expected result',
    'expired',
  );
}

/// Replays the listed delivery and reports recovery only after the commit and
/// the caller's independent checks of its recovered output.
Future<void> replayDemoDelivery(
  EndpointDeadLetter queue,
  QueueFailure dead, {
  required bool Function() acknowledged,
  required Future<void> Function() verifyRecovered,
  required void Function(String) report,
  required Duration limit,
  void Function()? checkCancelled,
}) async {
  verifyDemoReplay(
    'delivery replay',
    dead.occurrence,
    await queue.replay(QueueFailureKind.delivery, dead.occurrence),
  );
  final filter = QueueFailureFilter(
    kind: QueueFailureKind.delivery,
    scopeId: dead.scopeId,
  );
  await waitDemoEvidence<bool>(
    'delivery replay commit',
    () async {
      if (!acknowledged()) return null;
      final lane = demoOutputLane(await queue.status(), dead.scopeId);
      if (lane.usedRows != 0 || lane.usedBytes != 0) return null;
      return (await listDemoFailures(queue, filter)).isEmpty ? true : null;
    },
    limit: limit,
    checkCancelled: checkCancelled,
  );
  await verifyRecovered();
  checkCancelled?.call();
  report(
    'Delivery replay ${dead.scopeId} #${dead.occurrence}: committed; JetStream unchanged.',
  );
}

/// Parses the simulator result without exposing its output on malformed JSON.
RuleSimulationResult parseDemoSimulation(String scenario, String output) {
  try {
    return RuleSimulationResult.fromJson(
      jsonDecode(output) as Map<String, Object?>,
    );
  } on Object {
    throw DemoEvidenceError(
      scenario,
      'CLI result',
      'valid JSON result',
      'malformed',
    );
  }
}

/// Requires an exact scalar observation, or reports its safe comparison names.
void requireDemo(
  Object? actual,
  Object? expected,
  String scenario,
  String field,
) {
  if (actual != expected) {
    throw DemoEvidenceError(scenario, field, expected, actual);
  }
}

/// The broker's own sequence and unmodified delivered CloudEvent bytes.
final class RetainedDemoEvent {
  const RetainedDemoEvent._(this.sequence, this.subject, this.wire, this.event);

  /// Decodes one `natsdev consume --with-sequence` record, without echoing errors.
  factory RetainedDemoEvent.parse(String line) {
    final separator = line.indexOf(' ');
    final second = separator == -1 ? -1 : line.indexOf(' ', separator + 1);
    final sequence = separator > 0
        ? int.tryParse(line.substring(0, separator))
        : null;
    if (sequence == null ||
        sequence < 1 ||
        second <= separator + 1 ||
        second == line.length - 1) {
      throw const DemoEvidenceError(
        'JetStream',
        'row',
        'sequence, subject and event',
        'malformed',
      );
    }
    final wire = line.substring(second + 1);
    try {
      final cloudEvent = CloudEvent.decode(utf8.encode(wire));
      return RetainedDemoEvent._(
        sequence,
        line.substring(separator + 1, second),
        wire,
        cloudEvent.event,
      );
    } on Object {
      throw const DemoEvidenceError(
        'JetStream',
        'CloudEvent',
        'valid envelope',
        'malformed',
      );
    }
  }

  final int sequence;
  final String subject;
  final String wire;
  final CanonicalEvent event;
}

/// The independent expected table, separate from the sender payload schema.
final class DemoProjection {
  const DemoProjection({
    required this.summary,
    required this.severity,
    required this.original,
    this.sourceLabels = const {},
    this.matcherLabels = const {},
    this.annotations = const {},
    this.description,
    this.link,
    this.linkBoundFailed = false,
  });

  final String summary;
  final String severity;
  final String? original;
  final Map<String, String> sourceLabels;
  final Map<String, String> matcherLabels;
  final Map<String, String> annotations;
  final String? description;
  final (String, String, String)? link;
  final bool linkBoundFailed;

  Map<String, String> get labels => {...sourceLabels, ...matcherLabels};
  Map<String, String> get origins => {
    for (final key in sourceLabels.keys) key: 'source',
    for (final key in matcherLabels.keys) key: 'matcher',
  };
}

/// Expected canonical display and enrichment fields for each input pair.
DemoProjection expectedDemoProjection(DemoObservation observation) {
  final resolved = observation.resolved;
  return switch (observation.source) {
    DemoSource.alertmanager => DemoProjection(
      summary: 'Demo checkout latency',
      severity: resolved ? 'warning' : 'critical',
      original: 'warning',
      sourceLabels: const {
        'alertname': 'DemoCheckoutLatency',
        'instance': 'checkout:9100',
        'severity': 'warning',
      },
      matcherLabels: resolved
          ? const {}
          : const {
              'team': 'checkout',
              'owner': 'checkout-oncall',
              'kind': 'heartbeat',
              'correlia.noise_class': 'test',
            },
      annotations: {
        'summary': 'Demo checkout latency',
        if (!resolved) 'description': '${'x' * 1023}…',
      },
      description: resolved ? null : 'x' * 1025,
      link: resolved
          ? null
          : const (
              'runbook',
              'https://docs.example.invalid/checkout',
              'Checkout runbook',
            ),
      linkBoundFailed: !resolved,
    ),
    DemoSource.thanos => DemoProjection(
      summary: 'Demo Ruler capacity',
      severity: 'warning',
      original: 'warning',
      sourceLabels: const {
        'alertname': 'DemoRulerCapacity',
        'instance': 'demo-ruler:9090',
        'replica': 'a',
        'severity': 'warning',
      },
      matcherLabels: resolved ? const {} : const {'demo.cpu_load': '0.75'},
      annotations: const {'summary': 'Demo Ruler capacity'},
    ),
    DemoSource.icinga2 => DemoProjection(
      summary: resolved ? 'demo-icinga!disk OK' : 'demo-icinga!disk CRITICAL',
      severity: resolved ? 'info' : 'critical',
      original: resolved ? 'OK' : 'CRITICAL',
      annotations: {
        'icinga2.notification_type': resolved ? 'RECOVERY' : 'PROBLEM',
      },
      description: resolved ? 'disk available' : 'disk full',
    ),
    DemoSource.generic => DemoProjection(
      summary: 'Demo certificate expiry',
      severity: 'warning',
      original: null,
      sourceLabels: const {'region': 'lab'},
      matcherLabels: resolved ? const {} : const {'demo.mapping': 'corrected'},
    ),
  };
}

/// Compares the examined stream as a set; JetStream arrival order varies.
Map<String, RetainedDemoEvent> verifyDemoEvents(
  List<DemoObservation> expected,
  List<RetainedDemoEvent> actual,
) {
  final remaining = {
    for (final observation in expected) observation.eventId: observation,
  };
  final matching = <String, RetainedDemoEvent>{};
  final sequences = <int>{};
  for (final row in actual) {
    final event = row.event;
    final observation = remaining.remove(event.eventId);
    if (observation == null || !sequences.add(row.sequence)) {
      throw const DemoEvidenceError(
        'JetStream',
        'row',
        'unique expected event',
        'extra, duplicate or wrong ID',
      );
    }
    final projected = expectedDemoProjection(observation);
    final source = observation.source;
    final name = observation.name;
    requireDemo(
      row.subject,
      'correlia.v1.ev.default.alert.${source.kind}.${projected.severity}',
      name,
      'subject',
    );
    requireDemo(event.observer.sourceInstance, source.id, name, 'observer');
    requireDemo(event.observer.sourceKind, source.kind, name, 'source kind');
    requireDemo(event.namespace, source.id, name, 'namespace');
    requireDemo(event.tenant, 'default', name, 'tenant');
    requireDemo(event.pipeline.generation, 0, name, 'generation');
    requireDemo(event.fingerprint, source.fingerprint, name, 'fingerprint');
    requireDemo(event.kind, EventKind.alert, name, 'event kind');
    requireDemo(event.status.name, observation.status, name, 'status');
    requireDemo(event.severity.name, projected.severity, name, 'severity');
    requireDemo(
      event.severityOriginal,
      projected.original,
      name,
      'original severity',
    );
    requireDemo(event.sourceTime, observation.sourceTime, name, 'source time');
    requireDemo(event.summary, projected.summary, name, 'summary');
    requireDemo(
      event.description == projected.description,
      true,
      name,
      'description',
    );
    requireDemo(
      event.raw.size,
      observation.body.length,
      name,
      'raw byte length',
    );
    requireDemo(
      event.raw.sha256,
      sha256.convert(observation.body).toString(),
      name,
      'raw digest',
    );
    _verifyMap(event.labels, projected.labels, name, 'labels');
    _verifyMap(
      {
        for (final key in event.labels.keys)
          key: event.labelsOrigin[key] ?? 'source',
      },
      projected.origins,
      name,
      'label origins',
    );
    _verifyMap(event.annotations, projected.annotations, name, 'annotations');
    final link = event.links.singleOrNull;
    requireDemo(
      event.links.length,
      projected.link == null ? 0 : 1,
      name,
      'link count',
    );
    requireDemo(
      link == null ? null : (link.relation, link.href, link.text),
      projected.link,
      name,
      'link',
    );
    final failure = event.pipeline.enrichmentErrors.singleOrNull;
    requireDemo(
      event.pipeline.enrichmentErrors.length,
      projected.linkBoundFailed ? 1 : 0,
      name,
      'enrichment failure count',
    );
    requireDemo(
      failure == null ? null : (failure.stage, failure.code, failure.message),
      projected.linkBoundFailed
          ? ('matcher', 'invalid_count', 'demo-link-bound')
          : null,
      name,
      'enrichment failure',
    );
    matching[name] = row;
  }
  if (remaining.isNotEmpty) {
    throw DemoEvidenceError(
      'JetStream',
      'missing cases',
      'none',
      remaining.values.map((o) => o.name).join(', '),
    );
  }
  return matching;
}

void _verifyMap(
  Map<String, String> actual,
  Map<String, String> expected,
  String scenario,
  String field,
) {
  requireDemo(actual.length, expected.length, scenario, '$field count');
  for (final key in expected.keys) {
    requireDemo(actual[key] == expected[key], true, scenario, '$field.$key');
  }
}

/// Ensures a protected replay queued the exact listed occurrence and no others.
void verifyDemoReplay(String label, int occurrence, QueueReplayResult result) {
  requireDemo(result.queued, 1, label, 'queued');
  requireDemo(result.refused, 0, label, 'refused');
  requireDemo(result.continuation, null, label, 'continuation');
  requireDemo(result.items.length, 1, label, 'item count');
  requireDemo(result.items.single.occurrence, occurrence, label, 'occurrence');
  requireDemo(result.items.single.outcome, 'queued', label, 'outcome');
}

/// Uses the independent database receipt, not just worker/CLI agreement.
void verifyDemoQueryTime(
  EventTimestamp receipt,
  EventTimestamp event,
  List<EventTimestamp> evaluations, {
  required int calls,
}) {
  requireDemo(event, receipt, 'Thanos enrichment', 'receipt time');
  requireDemo(evaluations.length, calls, 'Thanos enrichment', 'query count');
  for (final evaluation in evaluations) {
    requireDemo(evaluation, receipt, 'Thanos enrichment', 'query time');
  }
}

/// Checks that the retained raw reference and event time identify a listed receipt.
void verifyDemoRaw(
  CanonicalEvent event,
  String workId,
  DateTime workAt,
  String scenario,
) {
  final receipt = EventTimestamp.parse(workAt.toUtc().toIso8601String());
  final name = event.raw.ref;
  final slash = name.lastIndexOf('/');
  if (!name.startsWith('raw:') || slash < 5) {
    throw DemoEvidenceError(
      scenario,
      'raw reference',
      'receipt reference',
      'wrong format',
    );
  }
  requireDemo(event.observedAt, receipt, scenario, 'observed time');
  requireDemo(name.substring(slash + 1), workId, scenario, 'raw ID');
  requireDemo(
    EventTimestamp.parse(name.substring(4, slash)),
    receipt,
    scenario,
    'raw receipt time',
  );
}

/// Compares matched and failed patches from the real simulator CLI JSON.
void verifyDemoSimulation(
  DemoObservation observation,
  RuleSimulationResult result,
  String active,
  String stored,
) {
  final scenario = '${observation.name} simulator';
  final projected = expectedDemoProjection(observation);
  requireDemo(result.error?.code, null, scenario, 'RPC error');
  requireDemo(result.ruleSource, 'active', scenario, 'rule source');
  requireDemo(result.snapshotId, active, scenario, 'active snapshot');
  requireDemo(result.snapshotRevision, 3, scenario, 'active revision');
  requireDemo(result.storedSnapshotId, stored, scenario, 'stored snapshot');
  requireDemo(result.eventKind, 'alert', scenario, 'event kind');
  requireDemo(result.finalSeverity, projected.severity, scenario, 'severity');
  requireDemo(
    result.noiseClassHint,
    projected.matcherLabels['correlia.noise_class'],
    scenario,
    'classification',
  );
  _verifyMap(
    {for (final label in result.finalLabels) label.key: label.value},
    projected.labels,
    scenario,
    'labels',
  );
  _verifyMap(
    {for (final label in result.finalLabelOrigins) label.key: label.value},
    projected.origins,
    scenario,
    'label origins',
  );
  final link = result.finalLinks.singleOrNull;
  requireDemo(
    result.finalLinks.length,
    projected.link == null ? 0 : 1,
    scenario,
    'link count',
  );
  requireDemo(
    link == null ? null : (link.relation, link.href, link.text),
    projected.link,
    scenario,
    'link',
  );
  final am = observation.source == DemoSource.alertmanager;
  final outcomes = {
    'demo-annotate': am ? 'matched' : 'not matched',
    'demo-delivery': am ? 'matched' : 'not matched',
    'demo-link-bound': am ? 'failed' : 'not matched',
    'demo-query': observation.source == DemoSource.thanos
        ? 'matched'
        : 'not matched',
    'demo-generic': observation.source == DemoSource.generic
        ? 'matched'
        : 'not matched',
  };
  requireDemo(result.trace.length, outcomes.length, scenario, 'rule count');
  for (final rule in result.trace) {
    requireDemo(
      rule.outcome,
      outcomes.remove(rule.ruleId),
      scenario,
      'rule ${rule.ruleId}',
    );
    final matched = rule.outcome == 'matched';
    final failed = rule.outcome == 'failed';
    requireDemo(
      rule.failureCode,
      failed ? 'invalid_count' : null,
      scenario,
      '${rule.ruleId} failure code',
    );
    final expected = matched || failed
        ? _simulationActions[rule.ruleId]!
        : const <(String, String)>[];
    requireDemo(
      rule.actions.length,
      expected.length,
      scenario,
      '${rule.ruleId} action count',
    );
    for (final (index, (type, detail)) in expected.indexed) {
      final action = rule.actions[index];
      requireDemo(
        action.index == index &&
            action.type == type &&
            action.detail == detail &&
            action.effect ==
                (failed && index == expected.length - 1
                    ? 'failed: invalid_count'
                    : 'staged') &&
            action.applied == matched,
        true,
        scenario,
        '${rule.ruleId} action $index',
      );
    }
  }
  requireDemo(
    result.addedRoutes.length,
    am ? 1 : 0,
    scenario,
    'added route count',
  );
  if (am) {
    requireDemo(
      result.addedRoutes.single,
      demoWebhookOutput,
      scenario,
      'added route',
    );
  }
}

final _simulationActions = {
  'demo-annotate': [
    ('label', 'team = checkout'),
    ('label', 'owner = checkout-oncall'),
    ('label', 'kind = heartbeat'),
    ('severity', 'warning -> critical'),
    (
      'link',
      'runbook "https://docs.example.invalid/checkout" "Checkout runbook"',
    ),
    ('classify', 'correlia.noise_class = test'),
  ],
  'demo-delivery': [('route', demoWebhookOutput)],
  'demo-link-bound': [
    ('label', 'demo.partial = must not be applied'),
    for (var number = 1; number <= 16; number++)
      (
        'link',
        'dashboard "https://docs.example.invalid/checkout/dashboard/$number"',
      ),
  ],
  'demo-query': [('query', 'demo.cpu_load = 0.75')],
  'demo-generic': [('label', 'demo.mapping = corrected')],
};
