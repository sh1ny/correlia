import 'dart:convert';

import '../correlation/correlation_document.dart';
import '../correlation/correlation_evaluation.dart';
import '../correlation/group_key.dart';
import '../event/canonical_event.dart';
import '../event/cloud_event.dart';
import '../event/validation.dart';
import '../generated/protocol.dart' hide ConditionTrace;
import '../generated/protocol.dart' as wire show ConditionTrace;
import '../matcher/matcher_condition.dart';
import '../matcher/matcher_document.dart';
import '../matcher/matcher_evaluation.dart';
import '../matcher/matcher_regex_worker.dart';
import '../matcher/query_client.dart';
import '../pipeline/pipeline.dart'
    show pipelineFanoutLimit, pipelineRowDeadline;

/// The rule outcome of a rule whose condition matched and whose patch applied.
const ruleOutcomeMatched = 'matched';

/// The rule outcome of a rule whose condition did not match.
const ruleOutcomeNotMatched = 'not matched';

/// The rule outcome of a rule that failed; [RuleTrace.failureCode] has the code.
const ruleOutcomeFailed = 'failed';

/// The rule outcome of a rule the simulation never evaluated.
const ruleOutcomeNotAttempted = 'not attempted';

/// The rule matched, but a required dimension of its group key was absent.
const ruleOutcomeMissingGroup = 'missing group';

/// The statement that added routes are not checked for delivery eligibility.
const simulationRouteNote =
    'Routes are hypothetical: delivery eligibility is not evaluated.';

/// The statement that a stored event's pipeline run shared its budgets.
const simulationStoredBudgetNote =
    "The pipeline shared its regex and time budgets across the whole raw row, "
    'so rules may have been stopped for this event without a recorded error. '
    'This simulation used fresh budgets.';

/// The optional matcher budget, including any query phase.
const simulationOptionalBudget = Duration(seconds: 8);

/// Where the simulated rules came from.
enum SimulationRuleSource {
  /// The active snapshot's matcher section.
  active,

  /// A draft matcher section supplied with the request.
  draft,
}

/// What the pipeline stored for the event being simulated.
final class StoredEventInfo {
  const StoredEventInfo({
    required this.snapshotId,
    required this.labels,
    required this.labelsOrigin,
    required this.enrichmentErrors,
  });

  /// Reads the stored values from the stored event payload.
  factory StoredEventInfo.fromEvent(
    CanonicalEvent stored, {
    required String snapshotId,
  }) => StoredEventInfo(
    snapshotId: snapshotId,
    labels: stored.labels,
    labelsOrigin: stored.labelsOrigin,
    enrichmentErrors: stored.pipeline.enrichmentErrors,
  );

  /// The snapshot the event was processed under.
  final String snapshotId;

  /// The stored event's labels.
  final Map<String, String> labels;

  /// The stored event's label origins.
  final Map<String, String> labelsOrigin;

  /// The stored event's `enrichment_errors`.
  final List<EventEnrichmentError> enrichmentErrors;
}

/// Everything about a simulation that is not the event or the rules.
final class SimulationContext {
  SimulationContext({
    required this.ruleSource,
    this.snapshotId,
    this.snapshotRevision,
    this.baselineRoutes = const [],
    this.sourceAbsent = false,
    this.stored,
  });

  /// Whether the rules are the active snapshot's or a draft.
  final SimulationRuleSource ruleSource;

  /// The active snapshot's ID, or `null` when none is active.
  final String? snapshotId;

  /// The active snapshot's revision, or `null` when none is active.
  final int? snapshotRevision;

  /// The route IDs of the event's source in the active snapshot.
  final List<String> baselineRoutes;

  /// Whether the event's source is missing from the active snapshot.
  final bool sourceAbsent;

  /// Stored-event data, or `null` for a pasted event.
  final StoredEventInfo? stored;
}

final class _Cutoff implements Exception {
  const _Cutoff();
}

/// The result that carries only [error].
/// The entries of [labels] in its order, as a result carries them.
List<SimulatedLabel> labelEntries(Map<String, String> labels) => [
  for (final MapEntry(:key, :value) in labels.entries)
    SimulatedLabel(key: key, value: value),
];

/// The label lists of a [RuleSimulationResult] as maps.
extension RuleSimulationLabels on RuleSimulationResult {
  /// [finalLabels] as a map.
  Map<String, String> get finalLabelMap => _map(finalLabels);

  /// [finalLabelOrigins] as a map.
  Map<String, String> get finalLabelOriginMap => _map(finalLabelOrigins);

  /// [storedLabels] as a map, `null` when the result has none.
  Map<String, String>? get storedLabelMap =>
      storedLabels == null ? null : _map(storedLabels!);

  /// [storedLabelOrigins] as a map, `null` when the result has none.
  Map<String, String>? get storedLabelOriginMap =>
      storedLabelOrigins == null ? null : _map(storedLabelOrigins!);
}

Map<String, String> _map(List<SimulatedLabel> labels) => {
  for (final label in labels) label.key: label.value,
};

RuleSimulationResult simulationFailure(
  SimulationError error, {
  SimulationRuleSource ruleSource = SimulationRuleSource.active,
}) => RuleSimulationResult(
  error: error,
  ruleSource: ruleSource.name,
  noRulesActive: false,
  eventKind: '',
  trace: [],
  finalLabels: [],
  finalLabelOrigins: [],
  finalLinks: [],
  finalSeverity: '',
  baselineRoutes: [],
  addedRoutes: [],
  routeNote: simulationRouteNote,
  sourceAbsent: false,
  baselineOverFanout: false,
  notes: [],
);

/// The chosen document and its source when correlation preview is requested.
typedef SimulationCorrelation = ({
  SimulationRuleSource source,
  CorrelationDocument document,
});

/// Simulates [event] against [document] with budgets that start now.
///
/// Creates a regex worker unless [worker] is given, bounds optional work by
/// [simulationOptionalBudget] on [elapsed] (a stopwatch by default) and closes
/// a worker it created.
Future<RuleSimulationResult> simulateWithFreshBudgets({
  required CanonicalEvent event,
  required MatcherDocument document,
  required SimulationContext context,
  SimulationCorrelation? correlation,
  MatcherRegexWorker? worker,
  Duration Function()? elapsed,
  Duration optionalBudget = simulationOptionalBudget,
  MatcherQueryClient? queryClient,
  DateTime Function()? queryClock,
}) async {
  final watch = Stopwatch()..start();
  final now = elapsed ?? () => watch.elapsed;
  final regex = worker ?? MatcherRegexWorker();
  try {
    Duration remaining() => pipelineRowDeadline - now();
    const cutoff = Duration(seconds: 2);
    final local =
        !document.hasQueries &&
        event.status == EventStatus.firing &&
        correlation != null &&
        !correlation.document.isEmpty;
    final allowance = local && optionalBudget > cutoff
        ? cutoff
        : optionalBudget;
    Duration optional() => allowance - now();
    final row = regex.newRow(optional);
    return await simulateRules(
      event: event,
      document: document,
      context: context,
      correlation: correlation == null
          ? null
          : (
              selection: correlation,
              regex: regex.correlationRow(remaining).matches,
              remaining: remaining,
            ),
      regexTest: row.matches,
      capture: row.capture,
      optionalRemaining: optional,
      queryPhase: document.hasQueries && queryClient != null
          ? queryClient.startPhase(
              (queryClock ?? DateTime.now)(),
              elapsed: now,
              evaluationRemaining: optional,
            )
          : null,
    );
  } finally {
    if (worker == null) regex.close();
  }
}

/// Runs [document]'s rules over the one [event] and reports every decision.
///
/// Rules run in order through [applyMatcherRule], the pipeline's own rule
/// code, with [regexTest] and [capture] standing for a fresh row's regex
/// allowance and [optionalRemaining] for the time left: a rule in progress at
/// the cutoff fails with `matcher_cutoff` and later rules are not attempted.
/// A patch is charged against [fanoutLimit] like the pipeline charges it, with
/// the event's baseline routes counted; a patch beyond it fails with
/// `batch_bound`, and a baseline already beyond it leaves every rule not
/// attempted. The function writes nothing.
///
/// The caller supplies the active snapshot's route baseline and, for a stored
/// event, the stored values, through [context]. Stored-event fields of the
/// result stay `null` for a pasted event.
Future<RuleSimulationResult> simulateRules({
  required CanonicalEvent event,
  required MatcherDocument document,
  required SimulationContext context,
  required MatcherRegexTest regexTest,
  required MatcherCapture capture,
  required Duration Function() optionalRemaining,
  ({
    SimulationCorrelation selection,
    MatcherRegexTest regex,
    Duration Function() remaining,
  })?
  correlation,
  int fanoutLimit = pipelineFanoutLimit,
  MatcherQueryPhase? queryPhase,
}) async {
  final rules = document.rules;
  final baseRoutes = context.baselineRoutes.toSet();
  var payload = CloudEvent(event: event).toJsonBytes();
  var copies = 1 + baseRoutes.length;
  var cost = payload.length * copies;
  var available = fanoutLimit - cost;
  final baselineOver = cost > fanoutLimit;
  var stopped = baselineOver;
  var timedOut = false;
  var current = event;
  final added = <String>[];
  String? hint;
  final traces = <RuleTrace>[];

  void check() {
    if (optionalRemaining() <= Duration.zero) throw const _Cutoff();
  }

  for (final rule in rules) {
    if (!stopped && optionalRemaining() <= Duration.zero) {
      stopped = true;
      timedOut = true;
    }
    if (stopped) {
      traces.add(
        RuleTrace(
          ruleId: rule.id,
          outcome: ruleOutcomeNotAttempted,
          conditions: [],
          actions: [],
        ),
      );
      continue;
    }
    ConditionExplanation? explanation;
    final effects = <int, (MatcherActionEffect, String?)>{};
    // Route actions whose output the baseline or an earlier route already has.
    final present = <int>{};
    final addedBefore = added.toList();
    final severityBefore = current.severity;
    String? failure;
    try {
      final patch = await applyMatcherRule(
        rule,
        original: event,
        current: current,
        regexTest: regexTest,
        capture: capture,
        check: check,
        queryPhase: queryPhase,
        onExplained: (value) => explanation = value,
        onAction: (index, effect, value) => effects[index] = (effect, value),
      );
      if (patch != null) {
        final bytes = identical(patch.event, current)
            ? payload
            : CloudEvent(event: patch.event).toJsonBytes();
        final extra = routesAddedByPatch(
          patch.routes,
          baseRoutes,
          added.toSet(),
        );
        final delta = fanoutDelta(
          copies: copies,
          added: extra.length,
          bytes: bytes.length,
          cost: cost,
        );
        check();
        if (delta > available) {
          failure = 'batch_bound';
        } else {
          available -= delta;
          cost += delta;
          copies += extra.length;
          current = patch.event;
          payload = bytes;
          added.addAll(extra);
        }
      }
    } on _Cutoff {
      failure = 'matcher_cutoff';
      stopped = timedOut = true;
    } on QueryError catch (error) {
      stopped = timedOut = optionalRemaining() <= Duration.zero;
      failure = stopped ? 'matcher_cutoff' : error.code;
    } on MatcherRegexUnavailable catch (error) {
      stopped = timedOut = optionalRemaining() <= Duration.zero;
      failure = stopped ? 'matcher_cutoff' : error.code;
    } on EventValidationError catch (error) {
      stopped = timedOut = optionalRemaining() <= Duration.zero;
      failure = stopped ? 'matcher_cutoff' : error.code;
    }
    // A staged route whose output the baseline, an earlier accepted rule or an
    // earlier route of this rule already has, whether or not the patch fits.
    final routed = {...baseRoutes, ...addedBefore};
    for (final (index, action) in rule.actions.indexed) {
      if (action case MatcherRoute(
        :final outputId,
      ) when effects[index]?.$1 == MatcherActionEffect.staged) {
        if (!routed.add(outputId)) present.add(index);
      }
    }
    // A severity mapped to the value the event already has changes nothing.
    final sameSeverity = <int>{
      for (final (index, action) in rule.actions.indexed)
        if (action is MatcherSeverity &&
            effects[index] == (MatcherActionEffect.staged, severityBefore.name))
          index,
    };
    if (failure != null) {
      // A failed action carries its rule's code, the cutoff included.
      for (final MapEntry(:key, :value) in effects.entries.toList()) {
        if (value.$1 == MatcherActionEffect.failed) {
          effects[key] = (MatcherActionEffect.failed, failure);
        }
      }
    }
    final conditionMatched = explanation?.matched ?? false;
    final outcome = failure != null
        ? ruleOutcomeFailed
        : conditionMatched
        ? ruleOutcomeMatched
        : ruleOutcomeNotMatched;
    if (outcome == ruleOutcomeMatched) {
      for (final (index, action) in rule.actions.indexed) {
        if (effects[index]?.$1 != MatcherActionEffect.staged) continue;
        switch (action) {
          case MatcherClassify(:final value):
            hint = value.name;
          case MatcherLabel(:final key) || MatcherExtract(:final key):
            if (key == reservedNoiseKey) hint = null;
          case MatcherRoute() ||
              MatcherSeverity() ||
              MatcherLink() ||
              MatcherLocation() ||
              MatcherQuery():
            break;
        }
      }
    }
    traces.add(
      RuleTrace(
        ruleId: rule.id,
        outcome: outcome,
        failureCode: failure,
        conditions: _flatten(
          explanation?.trace ?? rule.condition.unevaluated(),
          cutoff: stopped ? failure : null,
        ),
        actions: [
          if (conditionMatched)
            for (final (index, action) in rule.actions.indexed)
              _actionTrace(
                index,
                action,
                effects[index],
                original: event.severity,
                routePresent: present.contains(index),
                severityUnchanged: sameSeverity.contains(index),
                applied:
                    outcome == ruleOutcomeMatched &&
                    effects[index]?.$1 == MatcherActionEffect.staged &&
                    !present.contains(index) &&
                    !sameSeverity.contains(index),
              ),
        ],
      ),
    );
  }
  final preview = correlation == null
      ? null
      : await _previewCorrelation(
          correlation.selection,
          current,
          correlation.regex,
          correlation.remaining,
          matcherStop: baselineOver ? 'batch_bound' : null,
        );

  final notes = <String>[
    if (rules.isEmpty && context.ruleSource == SimulationRuleSource.active)
      preview == null ? 'No rules are active.' : 'No matcher rules are active.',
    if (context.sourceAbsent)
      "The event's source is not in the active snapshot, so the route "
          'baseline is empty and every route a rule adds shows as added.',
    if (baselineOver)
      'The baseline routes alone exceed the fanout bound of $fanoutLimit '
          'bytes, so no rule was attempted.',
    if (timedOut)
      'Matching reached its cutoff. Later matcher rules were not attempted.',
  ];
  final stored = context.stored;
  return RuleSimulationResult(
    ruleSource: context.ruleSource.name,
    snapshotId: context.snapshotId,
    snapshotRevision: context.snapshotRevision,
    noRulesActive:
        rules.isEmpty && context.ruleSource == SimulationRuleSource.active,
    eventKind: current.kind.name,
    noiseClassHint: hint,
    trace: traces,
    finalLabels: labelEntries(current.labels),
    finalLabelOrigins: labelEntries({
      for (final key in current.labels.keys)
        key: current.labelsOrigin[key] ?? 'source',
    }),
    finalLinks: [
      for (final link in current.links)
        SimulatedLink(
          href: link.href,
          relation: link.relation,
          text: link.text,
        ),
    ],
    finalSeverity: current.severity.name,
    baselineRoutes: context.baselineRoutes.toList(),
    addedRoutes: added,
    routeNote: simulationRouteNote,
    sourceAbsent: context.sourceAbsent,
    baselineOverFanout: baselineOver,
    notes: notes,
    storedSnapshotId: stored?.snapshotId,
    storedLabels: stored == null ? null : labelEntries(stored.labels),
    storedLabelOrigins: stored == null
        ? null
        : labelEntries(stored.labelsOrigin),
    storedEnrichmentErrors: stored == null
        ? null
        : [
            for (final error in stored.enrichmentErrors)
              StoredEnrichmentError(
                stage: error.stage,
                code: error.code,
                message: error.message,
              ),
          ],
    storedBudgetNote: stored == null ? null : simulationStoredBudgetNote,
    correlation: preview,
  );
}

Future<CorrelationPreview> _previewCorrelation(
  SimulationCorrelation correlation,
  CanonicalEvent event,
  MatcherRegexTest regexTest,
  Duration Function() remaining, {
  required String? matcherStop,
}) async {
  String? stop = matcherStop;
  final decisions = await evaluateCorrelationRules(
    correlation.document,
    event,
    regexTest: regexTest,
    explain: true,
    skipAll: matcherStop != null,
    expired: () {
      final expired = remaining() <= Duration.zero;
      if (expired) stop = 'correlation_cutoff';
      return expired;
    },
  );
  final failed = decisions.any(
    (d) => d is CorrelationFailed || d is CorrelationNotAttempted,
  );
  return CorrelationPreview(
    source: correlation.source.name,
    stopReason: stop,
    note: [
      'Preview reads no incident state. It does not predict joins, threshold crossings, or new incidents.',
      if (matcherStop != null)
        'The route baseline exceeds the fanout bound. No rule ran.'
      else ...[
        'Row eligibility, historical memberships and other items can change the time available. Processing can omit staged query patches at the commit cutoff, changing the selected groups.',
        if (failed)
          'For an eligible firing, incomplete selection makes the worker retry the whole row. It cannot commit a partial match.',
      ],
    ].join(' '),
    rules: [for (final decision in decisions) _previewRule(event, decision)],
  );
}

CorrelationRulePreview _previewRule(
  CanonicalEvent event,
  CorrelationDecision decision,
) {
  final rule = decision.rule;
  final key = decision is CorrelationMatch ? decision.key : null;
  final hostField = rule.threshold.hostField;
  final host = key == null ? null : hostField?.read(event);
  final (outcome, failure, missing) = switch (decision) {
    CorrelationMatch() => (ruleOutcomeMatched, null, null),
    CorrelationNotMatched() => (ruleOutcomeNotMatched, null, null),
    CorrelationMissingGroup(:final selector) => (
      ruleOutcomeMissingGroup,
      null,
      selector,
    ),
    CorrelationFailed(:final code) => (ruleOutcomeFailed, code, null),
    CorrelationNotAttempted() => (ruleOutcomeNotAttempted, null, null),
  };
  return CorrelationRulePreview(
    ruleId: rule.id,
    priority: rule.priority,
    outcome: outcome,
    failureCode: failure,
    missingSelector: missing,
    conditions: decision.trace == null
        ? []
        : _flatten(
            decision.trace!,
            cutoff: failure == 'correlation_cutoff' ? failure : null,
          ),
    groupNamespace: key?.namespace,
    groupDigest: key?.digest,
    parts: key == null
        ? []
        : [for (final part in key.parts) _previewPart(part)],
    thresholdCount: rule.threshold.count,
    thresholdUnit: rule.threshold.unit.wire,
    thresholdHostField: hostField?.path,
    thresholdHostNamespace: host == null ? null : event.namespace,
    thresholdHost: host == null
        ? null
        : _previewPart(host.display(hostField!.path)),
    thresholdNote: key != null && hostField != null && host == null
        ? 'Missing threshold host field; no host contribution.'
        : null,
    maxOpenSeconds: rule.maxOpenSeconds,
    reopenSeconds: rule.reopenSeconds,
  );
}

CorrelationGroupPartPreview _previewPart(CorrelationGroupPart part) =>
    CorrelationGroupPartPreview(
      selector: part.selector,
      value: part.value,
      truncated: part.truncated,
      isDigest: part.isDigest,
    );

ActionTrace _actionTrace(
  int index,
  MatcherAction action,
  (MatcherActionEffect, String?)? effect, {
  required EventSeverity original,
  required bool routePresent,
  required bool severityUnchanged,
  required bool applied,
}) {
  final (type, detail) = switch (action) {
    MatcherLabel(:final key, :final value) => ('label', '$key = $value'),
    MatcherClassify(:final value) => (
      'classify',
      '$reservedNoiseKey = ${value.name}',
    ),
    MatcherRoute(:final outputId) => ('route', outputId),
    MatcherSeverity(:final values) => (
      'severity',
      switch ((effect, values[original])) {
        // The mapping that fired, from the event's original severity. The
        // target comes from the mapping: a failed action reports its failure
        // code as its value.
        ((_, _)?, final target?) => '${original.name} -> ${target.name}',
        _ => [
          for (final entry in values.entries)
            '${entry.key.name} -> ${entry.value.name}',
        ].join(', '),
      },
    ),
    // The URL and the display text are JSON-quoted, so each has a clear
    // boundary: a URL may hold spaces and quotes, and links that differ only
    // in their text read apart.
    MatcherLink(:final link) => (
      'link',
      [
        link.relation,
        jsonEncode(link.href),
        if (link.text case final text?) jsonEncode(text),
      ].join(' '),
    ),
    MatcherExtract(:final key) => (
      'extract',
      switch (effect) {
        (
          MatcherActionEffect.staged || MatcherActionEffect.superseded,
          final String value,
        ) =>
          '$key = $value',
        _ => key,
      },
    ),
    MatcherLocation() => (
      'location',
      switch (effect) {
        (
          MatcherActionEffect.staged || MatcherActionEffect.superseded,
          final String labels,
        )
            when labels != '' =>
          labels,
        _ => 'location table lookup',
      },
    ),
    MatcherQuery(:final key) => (
      'query',
      switch (effect) {
        (
          MatcherActionEffect.staged || MatcherActionEffect.superseded,
          final String value,
        ) =>
          '$key = $value',
        _ => key,
      },
    ),
  };
  return ActionTrace(
    index: index,
    type: type,
    detail: detail,
    effect: switch (effect?.$1) {
      MatcherActionEffect.staged when routePresent =>
        'skipped: route already present',
      MatcherActionEffect.staged when severityUnchanged =>
        'skipped: severity already ${effect!.$2}',
      MatcherActionEffect.staged => 'staged',
      MatcherActionEffect.noInput => 'skipped: field missing',
      MatcherActionEffect.noCapture => 'skipped: nothing captured',
      MatcherActionEffect.noEntry => 'skipped: no entry matched',
      MatcherActionEffect.noMapping => 'skipped: no mapping for severity',
      MatcherActionEffect.noQueryData => 'skipped: query returned no data',
      MatcherActionEffect.superseded =>
        'skipped: overwritten later in its rule',
      MatcherActionEffect.failed =>
        effect?.$2 == null ? 'failed' : 'failed: ${effect!.$2}',
      null => 'not run',
    },
    applied: applied,
  );
}

/// Flattens [root] into a pre-order list whose entries name their parent.
///
/// When the simulation's deadline stopped the rule, [cutoff] is its code: the
/// failed leaf carries it, since the leaf's own regex still had time.
List<wire.ConditionTrace> _flatten(ConditionTrace root, {String? cutoff}) {
  final nodes = <wire.ConditionTrace>[];
  void visit(ConditionTrace node, int? parent) {
    final index = nodes.length;
    switch (node) {
      case LeafTrace(:final field, :final operator, :final outcome):
        nodes.add(
          wire.ConditionTrace(
            parentIndex: parent,
            kind: node.kind.name,
            field: field,
            op: operator,
            outcome: switch (outcome) {
              LeafOutcome.valueFails => '${outcome.label} $operator',
              _ => outcome.label,
            },
            failureCode: node.failureCode == null
                ? null
                : cutoff ?? node.failureCode,
          ),
        );
      case CompositeTrace():
        nodes.add(
          wire.ConditionTrace(
            parentIndex: parent,
            kind: node.kind.name,
            outcome: switch (node.result) {
              true => 'matched',
              false => 'no match',
              null => _failed(node) ? 'failed' : 'not evaluated',
            },
          ),
        );
        for (final child in node.children) {
          visit(child, index);
        }
    }
  }

  visit(root, null);
  return nodes;
}

bool _failed(ConditionTrace node) => switch (node) {
  LeafTrace(:final outcome) => outcome == LeafOutcome.failed,
  CompositeTrace(:final children) => children.any(_failed),
};
