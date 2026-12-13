@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/correlation/correlation_document.dart';
import 'package:correlia_server/src/generated/protocol.dart'
    show RuleSimulationResult;
import 'package:correlia_server/src/matcher/matcher_document.dart';
import 'package:correlia_server/src/matcher/matcher_evaluation.dart';
import 'package:correlia_server/src/matcher/matcher_regex_worker.dart';
import 'package:correlia_server/src/matcher/query_client.dart';
import 'package:correlia_server/src/simulator/rule_simulation.dart';
import 'package:test/test.dart';

import '../correlation/fixture.dart';
import '../event/fixture.dart';

const _output = '11111111-1111-4111-8111-111111111111';
const _token = 'echo-token';
final _phaseStart = DateTime.utc(2026, 11, 10, 1);

void main() {
  test('Query preview states the difference', () async {
    final clock = _Clock();
    final query = await _Queries.start((expr, _) {
      clock.advance(const Duration(milliseconds: 1100));
      return _scalar(expr == 'first' ? '1' : '2');
    }, clock: clock);
    final result = await simulateWithFreshBudgets(
      event: _event(),
      document: query.document([
        _rule('one', [_action('first', timeoutMs: 2000)]),
        _rule('two', [_action('last', timeoutMs: 2000)]),
      ]),
      context: SimulationContext(ruleSource: SimulationRuleSource.active),
      elapsed: clock.read,
      queryClock: () => _phaseStart,
      queryClient: query.client,
      correlation: (
        source: SimulationRuleSource.draft,
        document: CorrelationDocument.parse(
          correlationSection([
            correlationRule('q', {
              'kind': 'same_labels',
              'keys': ['context'],
            }),
          ]),
        ),
      ),
    );
    expect(result.correlation!.rules.single.parts.single.value, '2');
    expect(result.correlation!.note, contains('staged'));
    expect(result.correlation!.note, contains('commit cutoff'));
  });
  test('one_numeric_value_is_a_matcher_label_in_order', () async {
    final query = await _Queries.start(
      (expr, _) => switch (expr) {
        'scalar' => _scalar('1.230e+01'),
        'up{instance="original"}' => _vector('2.50'),
        _ => throw StateError('Unexpected expression'),
      },
    );
    final result = await query.simulate([
      _rule('first', [
        _label('context', 'source'),
        _action('scalar'),
        _label('site', 'changed'),
      ]),
      _rule('second', [_action('up{instance="{{labels.site}}"}')]),
    ]);
    expect(result.finalLabelMap['context'], '2.50');
    expect(result.finalLabelOriginMap['context'], 'matcher');
    expect(result.trace.first.actions[1].detail, 'context = 1.230e+01');
    expect(result.trace.last.actions.single.applied, isTrue);
    expect(query.expressions, ['scalar', 'up{instance="original"}']);
  });

  test('empty_result_leaves_label_and_trace_is_sanitized', () async {
    final query = await _Queries.start(
      (expr, _) => switch (expr) {
        'empty' =>
          '{"status":"success","data":{"resultType":"vector","result":[]}}',
        'bad' =>
          '{"status":"error","error":"upstream-diagnostic-private-text"}',
        _ => throw StateError('Unexpected expression'),
      },
    );
    final result = await query.simulate([
      _rule('empty', [_label('context', 'keep'), _action('empty')]),
      _rule('bad', [_label('context', 'discard'), _action('bad')]),
    ]);
    expect(result.finalLabelMap['context'], 'keep');
    expect(
      result.trace.first.actions.last.effect,
      'skipped: query returned no data',
    );
    expect(result.trace.last.failureCode, 'query_result');
    expect(
      result.trace.last.actions.every((action) => !action.applied),
      isTrue,
    );
    expect(
      jsonEncode(result),
      isNot(contains('upstream-diagnostic-private-text')),
    );
  });

  test(
    'failed_query_discards_the_whole_rule_and_does_not_follow_redirects',
    () async {
      final cases = <String, String>{
        'redirect': '{"status":"success"}',
        'http_error': '{"status":"error","error":"untrusted-error-text"}',
        'invalid':
            '{"status":"success","data":{"resultType":"scalar","result":null}}',
        'many':
            '{"status":"success","data":{"resultType":"vector","result":[{"metric":{},"value":[1,"1"]},{"metric":{},"value":[1,"2"]}]}}',
        'histogram':
            '{"status":"success","data":{"resultType":"vector","result":[{"metric":{},"histogram":[1,{}]}]}}',
        'nonfinite': _scalar('NaN'),
      };
      final query = await _Queries.start((expr, request) {
        if (expr == 'redirect') {
          request.response
            ..statusCode = HttpStatus.seeOther
            ..headers.set(HttpHeaders.locationHeader, '/unexpected');
        } else if (expr == 'http_error') {
          request.response.statusCode = HttpStatus.serviceUnavailable;
        }
        return cases[expr]!;
      });
      final result = await query.simulate([
        for (final expr in cases.keys)
          _rule(expr, [
            _label('discard', expr),
            {'type': 'route', 'output_id': _output},
            _action(expr),
          ]),
        _rule('next', [_label('keep', 'yes')]),
      ]);
      expect(result.addedRoutes, isEmpty);
      expect(result.finalLabelMap['discard'], isNull);
      expect(result.finalLabelMap['keep'], 'yes');
      expect(result.trace.take(cases.length).map((rule) => rule.failureCode), [
        'query_http_status',
        'query_http_status',
        'query_result',
        'query_result',
        'query_result',
        'query_result',
      ]);
      expect(query.paths, everyElement('/api/v1/query'));
      expect(query.paths, hasLength(cases.length));
      expect(jsonEncode(result), isNot(contains('untrusted-error-text')));
    },
  );

  test('missing_query_input_discards_prior_actions_before_sending', () async {
    final query = await _Queries.start((_, _) => _scalar('1'));
    final result = await query.simulate([
      _rule('blocked', [
        _label('discard', 'yes'),
        {'type': 'route', 'output_id': _output},
        _action('up'),
        _action('up{instance="{{labels.missing}}"}'),
      ]),
      _rule('next', [_label('keep', 'yes')]),
    ]);
    expect(result.trace.first.failureCode, 'query_input_missing');
    expect(result.trace.first.actions.map((action) => action.applied), [
      false,
      false,
      false,
      false,
    ]);
    expect(result.trace.first.actions[2].effect, 'not run');
    expect(result.trace.first.actions[3].effect, 'failed: query_input_missing');
    expect(result.finalLabelMap['discard'], isNull);
    expect(result.finalLabelMap['keep'], 'yes');
    expect(result.addedRoutes, isEmpty);
    expect(query.paths, isEmpty);
  });

  test('large_finite_value_fails_without_exposing_sample', () async {
    final value = '1.${'0' * 1024}';
    final query = await _Queries.start((_, _) => _scalar(value));
    final result = await query.simulate([
      _rule('large', [_label('context', 'discard'), _action('large')]),
    ]);
    expect(result.trace.single.failureCode, 'query_label_too_large');
    expect(result.finalLabelMap['context'], isNull);
    expect(jsonEncode(result), isNot(contains(value)));
  });

  test('escaped_echo_fails_before_label_or_trace', () async {
    final query = await _Queries.start(
      (_, _) =>
          r'{"status":"success","data":{"resultType":"scalar","result":[1,"\u0065cho-token"]}}',
      bearer: true,
    );
    final result = await query.simulate([
      _rule('echo', [_label('context', 'discard'), _action('echo')]),
    ]);
    expect(query.authorizations, ['Bearer $_token']);
    expect(result.trace.single.failureCode, 'query_credential_echo');
    expect(result.finalLabelMap['context'], isNull);
    expect(jsonEncode(result), isNot(contains(_token)));
  });

  test('unused_echo_is_not_copied_or_counted', () async {
    final query = await _Queries.start(
      (_, _) =>
          '{"status":"success","warnings":["$_token"],"data":{"resultType":"vector","result":[{"metric":{"ignored":"$_token"},"value":[1,"0.5"]}]}}',
      bearer: true,
    );
    final result = await query.simulate([
      _rule('value', [_action('value')]),
    ]);
    expect(result.trace.single.failureCode, isNull);
    expect(result.finalLabelMap['context'], '0.5');
    expect(jsonEncode(result), isNot(contains(_token)));
  });

  test('local_rule_still_runs_after_query_phase_deadline', () async {
    final manual = _Clock();
    final query = await _Queries.start((expression, _) {
      manual.advance(
        Duration(milliseconds: expression == 'at-deadline' ? 500 : 1750),
      );
      return _scalar('9');
    }, clock: manual);
    final result = await query.simulate([
      _rule('warmup-one', [_action('warmup-one', timeoutMs: 2000)]),
      _rule('warmup-two', [_action('warmup-two', timeoutMs: 2000)]),
      _rule('at-deadline', [_action('at-deadline')]),
      _rule('no-outbound', [_action('no-outbound')]),
      _rule('local', [_label('context', 'local')]),
    ]);
    expect(result.trace.map((rule) => rule.failureCode), [
      null,
      null,
      'query_phase_limit',
      'query_phase_limit',
      null,
    ]);
    expect(result.finalLabelMap['context'], 'local');
    expect(query.expressions, ['warmup-one', 'warmup-two', 'at-deadline']);
  });

  test('the_simulator_budget_cancels_a_query_before_the_phase_ends', () async {
    final arrived = Completer<void>();
    final release = Completer<void>();
    final manual = _Clock();
    final query = await _Queries.start((_, _) async {
      arrived.complete();
      await release.future;
      return _scalar('9');
    }, clock: manual);
    addTearDown(release.complete);
    const budget = Duration(milliseconds: 500);
    final result = query.simulate([
      _rule('at-deadline', [_action('at-deadline')]),
      _rule('local', [_label('context', 'never')]),
    ], budget: budget);
    await Future.any([
      arrived.future,
      result.then<void>(
        (_) => throw StateError('Query did not reach the target'),
      ),
    ]);
    manual.advance(budget);
    final done = await result;
    expect(done.trace.first.failureCode, 'matcher_cutoff');
    expect(done.trace.last.outcome, ruleOutcomeNotAttempted);
    expect(done.finalLabelMap['context'], isNull);
    expect(query.expressions, ['at-deadline']);
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('staged_effects_use_original_capture_and_do_not_repeat_query', () async {
    final query = await _Queries.start((_, _) => _scalar('2.0'));
    final original = _event();
    final doc = query.document([
      _rule('one', [_label('site', 'changed')]),
      _rule('two', [
        {
          'type': 'extract',
          'field': 'labels.site',
          'pattern': '(.+)',
          'group': 1,
          'key': 'captured',
        },
        _action('up{instance="{{labels.site}}"}'),
      ]),
    ]);
    final regex = MatcherRegexWorker(
      elapsed: query.clock.read,
      arm: query.clock.arm,
    );
    addTearDown(regex.close);
    Duration remaining() => const Duration(seconds: 5);
    final staging = MatcherStaging(
      doc,
      regex.newRow(remaining),
      query.client.startPhase(_phaseStart, elapsed: query.clock.read),
      remaining,
    );
    await staging.evaluate([(event: original, position: 11)]);
    final batch = MatcherBatch.staged(staging, remaining, availableBytes: 8192);
    final result = await batch.enrich(
      original,
      CloudEvent(event: original).toJsonBytes(),
      const {},
      false,
      stagedPosition: 11,
    );
    final event = CloudEvent.decode(result.payload).event;
    expect(event.labels['site'], 'changed');
    expect(event.labels['captured'], 'original');
    expect(event.labels['context'], '2.0');
    expect(query.expressions, ['up{instance="original"}']);
  });
}

String _scalar(String value) =>
    '{"status":"success","data":{"resultType":"scalar","result":[1,${jsonEncode(value)}]}}';
String _vector(String value) =>
    '{"status":"success","data":{"resultType":"vector","result":[{"metric":{"ignored":"no"},"value":[1,${jsonEncode(value)}]}]}}';

Map<String, Object?> _rule(String id, List<Map<String, Object?>> actions) => {
  'id': id,
  'when': {'field': 'summary', 'op': 'exists'},
  'actions': actions,
};
Map<String, Object?> _label(String key, String value) => {
  'type': 'set_label',
  'key': key,
  'value': value,
};
Map<String, Object?> _action(String expr, {int? timeoutMs}) => {
  'type': 'query',
  'target': 'prom',
  'expr': expr,
  'key': 'context',
  'timeout_ms': ?timeoutMs,
};

CanonicalEvent _event() {
  final data = eventFixture()['data']! as Map<String, Object?>;
  (data['labels']! as Map<String, Object?>)['site'] = 'original';
  return CanonicalEvent.fromJson(data);
}

final class _Queries {
  _Queries(this.url, this.client, this.bearer, this.clock);

  final String url;
  final MatcherQueryClient client;
  final bool bearer;
  final _Clock clock;
  final expressions = <String>[];
  final paths = <String>[];
  final authorizations = <String?>[];

  static Future<_Queries> start(
    FutureOr<String> Function(String, HttpRequest) respond, {
    bool bearer = false,
    _Clock? clock,
  }) async {
    const fixture = '../correlia_icinga2_notify/test/fixtures';
    final loopback = InternetAddress.loopbackIPv4;
    final server = bearer
        ? await HttpServer.bindSecure(
            loopback,
            0,
            SecurityContext()
              ..useCertificateChain('$fixture/server_one.pem')
              ..usePrivateKey('$fixture/server_one.key'),
          )
        : await HttpServer.bind(loopback, 0);
    addTearDown(() => server.close(force: true));
    final time = clock ?? _Clock();
    final client = MatcherQueryClient(
      arm: time.arm,
      securityContext: bearer
          ? (SecurityContext(withTrustedRoots: false)
              ..setTrustedCertificates('$fixture/ca_one.pem'))
          : null,
      resolveBearer: bearer
          ? (_, _) async => Uint8List.fromList(ascii.encode(_token))
          : null,
    );
    addTearDown(client.close);
    final query = _Queries(
      '${bearer ? 'https' : 'http'}://127.0.0.1:${server.port}/api/v1/query',
      client,
      bearer,
      time,
    );
    server.listen((request) async {
      query.paths.add(request.uri.path);
      query.authorizations.add(
        request.headers.value(HttpHeaders.authorizationHeader),
      );
      final form = Uri.splitQueryString(
        await utf8.decoder.bind(request).join(),
      );
      final expression = form['query'];
      if (expression != null) query.expressions.add(expression);
      final response = expression == null
          ? ''
          : await respond(expression, request);
      try {
        request.response.write(response);
        await request.response.close();
      } on HttpException {
        if (expression != 'at-deadline') rethrow;
      } on SocketException {
        if (expression != 'at-deadline') rethrow;
      }
    });
    return query;
  }

  MatcherDocument document(List<Map<String, Object?>> rules) =>
      MatcherDocument.parse(
        {
          'language': 'matcher',
          'version': 1,
          'query_targets': {
            'prom': {'url': url, if (bearer) 'bearer_ref': 'query-bearer'},
          },
          'rules': rules,
        },
        {_output},
        runMode: 'test',
        bindQueryBearer: (_, _) => 'hmac-sha256:${'a' * 64}',
      );

  Future<RuleSimulationResult> simulate(
    List<Map<String, Object?>> rules, {
    Duration budget = simulationOptionalBudget,
  }) => simulateWithFreshBudgets(
    event: _event(),
    document: document(rules),
    context: SimulationContext(ruleSource: SimulationRuleSource.active),
    elapsed: clock.read,
    optionalBudget: budget,
    queryClient: client,
    queryClock: () => _phaseStart,
  );
}

final class _Clock {
  Duration _elapsed = Duration.zero;
  final _alarms = <({Duration at, void Function() expire})>[];
  Duration read() => _elapsed;
  void Function() arm(Duration wait, void Function() expire) {
    final alarm = (at: _elapsed + wait, expire: expire);
    _alarms.add(alarm);
    return () => _alarms.remove(alarm);
  }

  void advance(Duration amount) {
    _elapsed += amount;
    for (final alarm in _alarms.toList()) {
      if (alarm.at <= _elapsed && _alarms.remove(alarm)) alarm.expire();
    }
  }
}
