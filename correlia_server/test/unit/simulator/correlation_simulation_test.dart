import 'package:correlia_server/src/correlation/correlation_document.dart';
import 'package:correlia_server/src/generated/protocol.dart'
    show RuleSimulationResult;
import 'package:correlia_server/src/matcher/matcher_condition.dart';
import 'package:correlia_server/src/matcher/matcher_document.dart';
import 'package:correlia_server/src/matcher/matcher_regex_worker.dart';
import 'package:correlia_server/src/simulator/rule_simulation.dart';
import 'package:test/test.dart';

import '../correlation/fixture.dart';

const _sameHost = {'kind': 'same_host'};
const _site = {
  'kind': 'same_labels',
  'keys': ['site'],
};
const _regex = {'field': 'summary', 'op': 'regex', 'value': 'Example'};
const _exists = {'field': 'summary', 'op': 'exists'};

MatcherDocument _matcher(Map<String, Object?> when) => MatcherDocument.parse({
  'language': 'matcher',
  'version': 1,
  'rules': [
    {
      'id': 'labeler',
      'when': when,
      'actions': [
        {'type': 'set_label', 'key': 'site', 'value': 'new'},
      ],
    },
  ],
}, {});

final _rules = CorrelationDocument.parse(
  correlationSection([
    correlationRule('site', _site, priority: 2),
    correlationRule('host', _sameHost),
  ]),
);

Future<RuleSimulationResult> _simulate({
  CorrelationDocument? rules,
  MatcherDocument? matcher,
  MatcherRegexTest? regex,
  Duration Function()? remaining,
  int fanout = 1024 * 1024,
}) => simulateRules(
  event: correlationEvent(),
  document: matcher ?? MatcherDocument.empty,
  context: SimulationContext(
    ruleSource: SimulationRuleSource.active,
    baselineRoutes: [],
    sourceAbsent: false,
  ),
  correlation: (
    selection: (source: SimulationRuleSource.draft, document: rules ?? _rules),
    regex:
        regex ??
        (_, _) async => throw StateError('unexpected correlation regex'),
    remaining: remaining ?? () => const Duration(seconds: 1),
  ),
  regexTest: regex ?? (_, _) async => throw StateError('unexpected regex'),
  capture: (_, _, _) async => throw StateError('unexpected capture'),
  optionalRemaining: remaining ?? () => const Duration(seconds: 1),
  fanoutLimit: fanout,
);

void main() {
  test('group reads simulated matcher output', () async {
    final result = await _simulate(
      matcher: _matcher(_exists),
      rules: CorrelationDocument.parse(
        correlationSection([
          correlationRule(
            'site',
            _site,
            when: {
              'field': 'labels.site',
              'op': 'equals',
              'value': 'new',
            },
          ),
        ]),
      ),
    );
    final rule = result.correlation!.rules.single;
    expect(rule.outcome, 'matched');
    expect(rule.parts.single.value, 'new');
  });

  test('preview shows the effective reopen window', () async {
    final result = await _simulate(
      matcher: _matcher(_exists),
      rules: CorrelationDocument.parse(
        correlationSection([
          correlationRule('off', _site, priority: 3, reopen: 0),
          correlationRule('default', _site, priority: 2),
          correlationRule('long', _site, priority: 1, reopen: 3600),
        ]),
      ),
    );
    expect(
      {
        for (final rule in result.correlation!.rules)
          rule.ruleId: rule.reopenSeconds,
      },
      {'off': 0, 'default': 300, 'long': 3600},
    );
  });

  test('preview retains multiple groups with policy in order', () async {
    final result = await _simulate(
      matcher: _matcher(_exists),
      rules: CorrelationDocument.parse(
        correlationSection([
          correlationRule('host', _sameHost),
          correlationRule(
            'site',
            _site,
            priority: 10,
            threshold: {'count': 8, 'unit': 'observations'},
            cap: 60,
          ),
        ]),
      ),
    );
    final preview = result.correlation!;
    expect(preview.source, 'draft');
    expect(preview.rules.map((r) => r.ruleId), ['site', 'host']);
    expect(preview.rules.map((r) => r.outcome), ['matched', 'matched']);
    expect(preview.rules.first.thresholdCount, 8);
    expect(preview.rules.first.thresholdUnit, 'observations');
    expect(preview.rules.first.maxOpenSeconds, 60);
    expect(preview.rules.first.groupNamespace, 'ops');
    expect(preview.rules.first.groupDigest, matches(r'^[0-9a-f]{64}$'));
    expect(preview.rules.first.conditions.single.outcome, 'matched');
    expect(preview.note, contains('incident state'));
  });

  test('missing selector appears without blocking later rules', () async {
    final rules = (await _simulate()).correlation!.rules;
    expect(rules.first.missingSelector, 'labels.site');
    expect(rules.first.outcome, 'missing group');
    expect(rules.first.groupDigest, isNull);
    expect(rules.last.outcome, 'matched');
  });

  test('cutoff preserves completed decisions only', () async {
    var cutoff = false;
    final result = await _simulate(
      rules: CorrelationDocument.parse(
        correlationSection([
          correlationRule('first', _sameHost),
          correlationRule('second', _sameHost, when: _regex),
          correlationRule('last', _sameHost),
        ]),
      ),
      regex: (_, _) async {
        cutoff = true;
        return true;
      },
      remaining: () => cutoff ? Duration.zero : const Duration(seconds: 1),
    );
    final rules = result.correlation!.rules;
    expect(rules.map((r) => r.outcome), ['matched', 'failed', 'not attempted']);
    expect(rules[1].failureCode, 'correlation_cutoff');
    expect(rules[1].groupDigest, isNull);
  });

  test('The matcher stage spent the regex budget', () async {
    var time = Duration.zero;
    var calls = 0;
    final worker = MatcherRegexWorker(
      elapsed: () => time,
      arm: (delay, _) {
        if (++calls == 1) time = const Duration(milliseconds: 100);
        return () {};
      },
    );
    addTearDown(worker.close);
    final result = await simulateWithFreshBudgets(
      event: correlationEvent(),
      document: _matcher(_regex),
      context: SimulationContext(ruleSource: SimulationRuleSource.active),
      worker: worker,
      elapsed: () => time,
      correlation: (
        source: SimulationRuleSource.draft,
        document: CorrelationDocument.parse(
          correlationSection([
            correlationRule('regex', _sameHost, when: _regex),
            correlationRule('exact', _sameHost),
          ]),
        ),
      ),
    );
    expect(result.trace.single.failureCode, 'regex_timeout');
    expect(result.correlation!.rules.map((r) => r.outcome), [
      'matched',
      'matched',
    ]);
  });

  test('The matcher stage stopped before correlation', () async {
    final preview = (await _simulate(
      matcher: _matcher(_exists),
      fanout: 1,
    )).correlation!;
    expect(preview.stopReason, 'batch_bound');
    expect(preview.rules.map((r) => r.outcome), everyElement('not attempted'));
    expect(preview.note, contains('baseline'));
  });

  Future<RuleSimulationResult> atCutoff({bool preview = true}) async {
    var elapsed = Duration.zero;
    final worker = MatcherRegexWorker(
      elapsed: () => Duration.zero,
      arm: (duration, _) {
        if (duration <= const Duration(milliseconds: 20)) {
          elapsed = const Duration(seconds: 2);
        }
        return () {};
      },
    );
    addTearDown(worker.close);
    return simulateWithFreshBudgets(
      event: correlationEvent(),
      document: _matcher(_regex),
      context: SimulationContext(ruleSource: SimulationRuleSource.draft),
      worker: worker,
      elapsed: () => elapsed,
      correlation: preview
          ? (source: SimulationRuleSource.draft, document: _rules)
          : null,
    );
  }

  test('Preview explains a missing patch', () async {
    final result = await atCutoff();
    expect(result.trace.single.failureCode, 'matcher_cutoff');
    expect(result.finalLabelMap, isNot(contains('site')));
    expect(result.correlation!.rules.first.missingSelector, 'labels.site');
    for (final phrase in ['eligibility', 'historical', 'other items']) {
      expect(result.correlation!.note, contains(phrase));
    }
  });
  test('Optional enrichment ends first', () async {
    final result = await atCutoff();
    expect(result.correlation!.rules.map((r) => r.outcome), [
      'missing group',
      'matched',
    ]);
    expect(result.correlation!.rules.last.parts.single.value, 'host-a');
    expect((await atCutoff(preview: false)).finalLabelMap['site'], 'new');
  });
  test('Incomplete correlation cannot predict a partial commit', () async {
    final result = await _simulate(
      rules: CorrelationDocument.parse(
        correlationSection([
          correlationRule('first', _sameHost),
          correlationRule('second', _site, when: _regex),
        ]),
      ),
      regex: (_, _) async =>
          throw const MatcherRegexUnavailable('regex_budget'),
    );
    final preview = result.correlation!;
    expect(preview.rules.first.outcome, 'matched');
    expect(preview.rules.last.failureCode, 'regex_budget');
    expect(preview.note, contains('retry the whole row'));
  });

  test('matching group explains missing distinct-host contribution', () async {
    final result = await _simulate(
      rules: CorrelationDocument.parse(
        correlationSection([
          correlationRule(
            'distinct',
            _sameHost,
            threshold: {
              'count': 4,
              'unit': 'distinct_hosts',
              'host_field': 'labels.host',
            },
          ),
        ]),
      ),
    );
    final rule = result.correlation!.rules.single;
    expect(rule.outcome, 'matched');
    expect(rule.thresholdHostField, 'labels.host');
    expect(rule.thresholdHost, isNull);
    expect(rule.thresholdNote, contains('no host contribution'));
  });
}
