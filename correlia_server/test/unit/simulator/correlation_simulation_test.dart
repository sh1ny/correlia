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
  correlation: (source: SimulationRuleSource.draft, document: rules ?? _rules),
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

  test('exhausted matcher regex allowance carries into correlation', () async {
    var sharedCalls = 0;
    final result = await _simulate(
      matcher: _matcher(_regex),
      rules: CorrelationDocument.parse(
        correlationSection([
          correlationRule('regex', _sameHost, when: _regex),
          correlationRule('exact', _site),
        ]),
      ),
      regex: (_, _) async {
        if (++sharedCalls == 1) return true;
        throw const MatcherRegexUnavailable('regex_budget');
      },
    );
    final rules = result.correlation!.rules;
    expect(result.trace.single.outcome, 'matched');
    expect(rules.first.failureCode, 'regex_budget');
    expect(rules.last.parts.single.value, 'new');
  });

  test(
    'matcher cutoff and baseline bound leave correlation not attempted',
    () async {
      for (final (fanout, remaining, code) in [
        (1, const Duration(seconds: 1), 'batch_bound'),
        (1024 * 1024, Duration.zero, 'matcher_cutoff'),
      ]) {
        final preview = (await _simulate(
          matcher: _matcher(_exists),
          fanout: fanout,
          remaining: () => remaining,
        )).correlation!;
        expect(preview.stopReason, code);
        expect(
          preview.rules.map((r) => r.outcome),
          everyElement('not attempted'),
        );
      }
    },
  );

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
