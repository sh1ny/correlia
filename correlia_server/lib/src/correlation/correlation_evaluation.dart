import '../event/canonical_event.dart';
import '../matcher/matcher_condition.dart';
import '../matcher/matcher_regex_worker.dart';
import 'correlation_document.dart';
import 'group_key.dart';

/// One rule decision, optionally carrying the shared matcher's condition trace.
sealed class CorrelationDecision {
  const CorrelationDecision(this.rule, [this.trace]);

  /// The rule version evaluated against this event.
  final CorrelationRule rule;

  /// Condition evidence when requested by the caller.
  final ConditionTrace? trace;
}

/// A matched rule with all grouping selectors present.
final class CorrelationMatch extends CorrelationDecision {
  const CorrelationMatch(
    CorrelationRule rule,
    this.key, [
    ConditionTrace? trace,
  ]) : super(rule, trace);

  /// The selected group.
  final CorrelationGroupKey key;
}

/// A false rule condition.
final class CorrelationNotMatched extends CorrelationDecision {
  const CorrelationNotMatched(super.rule, [super.trace]);
}

/// A matched condition with an absent group dimension.
final class CorrelationMissingGroup extends CorrelationDecision {
  const CorrelationMissingGroup(
    CorrelationRule rule,
    this.selector, [
    ConditionTrace? trace,
  ]) : super(rule, trace);

  /// The first missing selector in tuple order.
  final String selector;
}

/// An attempted rule that could not finish.
final class CorrelationFailed extends CorrelationDecision {
  const CorrelationFailed(
    CorrelationRule rule,
    this.code, [
    ConditionTrace? trace,
  ]) : super(rule, trace);

  /// A fixed diagnostic code.
  final String code;
}

/// A rule skipped because the caller's evaluation budget has ended.
final class CorrelationNotAttempted extends CorrelationDecision {
  const CorrelationNotAttempted(super.rule);
}

/// Evaluates every eligible correlation rule against the same enriched event.
///
/// [regexTest] must come from a bounded evaluator. A failure is an explicit
/// decision, not an instruction to persist a partial result. [expired] lets a
/// preview stop optional work and account for the remainder of the document.
Future<List<CorrelationDecision>> evaluateCorrelationRules(
  CorrelationDocument document,
  CanonicalEvent event, {
  required MatcherRegexTest regexTest,
  bool explain = false,
  bool Function()? expired,
  bool skipAll = false,
}) async {
  final decisions = <CorrelationDecision>[];
  // Rules can share a grouping, but never a decision or a rule identity.
  final keys = <CorrelationGrouping, CorrelationGroupKey>{};
  var stopped = skipAll;
  for (final rule in document.rules) {
    if (stopped || (expired?.call() ?? false)) {
      stopped = true;
      decisions.add(CorrelationNotAttempted(rule));
      continue;
    }
    ConditionTrace? trace;
    bool matches;
    String? failure;
    try {
      if (explain) {
        final result = await rule.condition.explain(
          event,
          regexTest: regexTest,
        );
        trace = result.trace;
        failure = result.failureCode;
        matches = result.matched ?? false;
      } else {
        matches = await rule.condition.matches(event, regexTest: regexTest);
      }
    } on MatcherRegexUnavailable catch (error) {
      matches = false;
      failure = error.code;
    }
    CorrelationDecision? decision;
    if (failure != null) {
      decision = CorrelationFailed(rule, failure, trace);
    } else if (!matches) {
      decision = CorrelationNotMatched(rule, trace);
    } else if (keys[rule.grouping] case final key?) {
      decision = CorrelationMatch(rule, key, trace);
    } else {
      final parts = <(String, GroupValue)>[];
      for (final selector in rule.grouping.selectors) {
        final value = selector.read(event);
        if (value == null) {
          decision = CorrelationMissingGroup(rule, selector.path, trace);
          break;
        }
        parts.add((selector.path, value));
      }
      decision ??= CorrelationMatch(
        rule,
        keys[rule.grouping] = CorrelationGroupKey(
          rule.grouping.acrossNamespaces ? null : event.namespace,
          parts,
        ),
        trace,
      );
    }
    if (expired?.call() ?? false) {
      stopped = true;
      decision = CorrelationFailed(rule, 'correlation_cutoff', trace);
    }
    decisions.add(decision);
  }
  return decisions;
}
