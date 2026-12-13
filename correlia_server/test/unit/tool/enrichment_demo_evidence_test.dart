import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/matcher/matcher_document.dart';
import 'package:correlia_server/src/simulator/rule_simulation.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import '../../../tool/demo/evidence.dart';
import '../../../tool/demo/inputs.dart';
import '../../../tool/demo/observations.dart';
import '../event/fixture.dart';

void main() {
  test(
    'A shared wrong query and event time fails against the independent receipt',
    () {
      final receipt = EventTimestamp.parse('2026-11-27T14:00:00.123456Z');
      final wrong = EventTimestamp.parse('2026-11-27T14:00:01.123456Z');
      expect(
        () => verifyDemoQueryTime(receipt, wrong, [wrong, wrong], calls: 2),
        throwsA(
          isA<DemoEvidenceError>().having(
            (e) => e.field,
            'field',
            'receipt time',
          ),
        ),
      );
      verifyDemoQueryTime(receipt, receipt, [receipt, receipt], calls: 2);
    },
  );

  test('Refused and mismatched replays cannot pass', () {
    final refused = QueueReplayResult(
      queued: 0,
      refused: 1,
      items: [QueueReplayItem(occurrence: 2, outcome: 'not_eligible')],
    );
    final wrong = QueueReplayResult(
      queued: 1,
      refused: 0,
      items: [QueueReplayItem(occurrence: 3, outcome: 'queued')],
    );
    for (final result in [refused, wrong]) {
      expect(
        () => verifyDemoReplay('raw replay', 2, result),
        throwsA(isA<DemoEvidenceError>()),
      );
    }
    verifyDemoReplay(
      'raw replay',
      2,
      QueueReplayResult(
        queued: 1,
        refused: 0,
        items: [QueueReplayItem(occurrence: 2, outcome: 'queued')],
      ),
    );
  });

  test('Malformed retained records cannot become verified events', () {
    for (final input in [
      '0 correlia.v1.ev.default.alert.alertmanager.warning {}',
      '1 correlia.v1.ev.default.alert.alertmanager.warning {}',
      '1 correlia.v1.ev.default.alert.alertmanager.warning',
    ]) {
      expect(
        () => RetainedDemoEvent.parse(input),
        throwsA(isA<DemoEvidenceError>()),
      );
    }
  });

  test(
    'Missing, duplicate, wrong-ID, wrong-subject and wrong-label rows fail',
    () {
      final observation = DemoObservation(
        DemoSource.generic,
        DateTime.utc(2026, 11, 27),
      );
      const subject = 'correlia.v1.ev.default.alert.generic.warning';
      RetainedDemoEvent row({
        String observedSubject = subject,
        String nativeId = 'cert-firing',
        String region = 'lab',
      }) {
        final item = CanonicalEvent.create(
          source: SourceContext(
            sourceInstance: DemoSource.generic.id,
            sourceKind: DemoSource.generic.kind,
          ),
          kind: EventKind.alert,
          status: EventStatus.firing,
          severity: EventSeverity.warning,
          summary: 'Demo certificate expiry',
          identityFields: {
            'host': IdentityComponent.fromText('demo-certificate'),
            'check': IdentityComponent.fromText('expiry'),
          },
          observationKey: ObservationKey.native(nativeId),
          observedAt: observation.sourceTime,
          processedAt: observation.sourceTime,
          sourceTime: observation.sourceTime,
          reportedSourceTime: observation.started.toIso8601String(),
          raw: EventRawReference(
            ref:
                'raw:2026-11-27T00:00:00Z/00000000-0000-4000-8000-000000000001',
            size: observation.body.length,
            sha256: sha256.convert(observation.body).toString(),
          ),
          pipeline: EventPipeline(version: 'configuration-3'),
          labels: {'demo.mapping': 'corrected', 'region': region},
          labelsOrigin: const {'demo.mapping': 'matcher'},
        );
        final body = utf8.decode(CloudEvent(event: item).toJsonBytes());
        return RetainedDemoEvent.parse('1 $observedSubject $body');
      }

      final valid = row();
      expect(verifyDemoEvents([observation], [valid]).keys, ['generic firing']);
      for (final (items, field) in <(List<RetainedDemoEvent>, String)>[
        ([], 'missing cases'),
        ([valid, valid], 'row'),
        ([row(nativeId: 'other-id')], 'row'),
        (
          [row(observedSubject: 'correlia.v1.ev.default.alert.generic.info')],
          'subject',
        ),
        ([row(region: 'wrong')], 'labels.region'),
      ]) {
        expect(
          () => verifyDemoEvents([observation], items),
          throwsA(
            isA<DemoEvidenceError>().having((e) => e.field, 'field', field),
          ),
        );
      }
    },
  );

  test(
    'Simulator rejects a link-bound trace with an applied action or wrong failure',
    () async {
      final root = await Directory.systemTemp.createTemp('demo-matcher-');
      addTearDown(() => root.delete(recursive: true));
      final revision = await DemoInputs(root).revision(
        3,
        'mapped',
        nats: Uri.parse('tls://127.0.0.1:4222'),
        natsTrustRoot: '',
        fixtures: Uri.http('127.0.0.1:8000'),
        pluginDigest: '0' * 64,
      );
      final config =
          jsonDecode(await revision.readAsString()) as Map<String, Object?>;
      final document = MatcherDocument.parse(
        config['matcher'],
        {demoNatsOutput, demoWebhookOutput},
        runMode: 'development',
      );
      final data = eventFixture()['data']! as Map<String, Object?>;
      data['labels'] = {
        'alertname': 'DemoCheckoutLatency',
        'instance': 'checkout:9100',
        'severity': 'warning',
      };
      final event = CanonicalEvent.fromJson(data);
      final simulation = await simulateRules(
        event: event,
        document: document,
        context: SimulationContext(
          ruleSource: SimulationRuleSource.active,
          snapshotId: 'current',
          snapshotRevision: 3,
          baselineRoutes: [demoNatsOutput],
          stored: StoredEventInfo.fromEvent(event, snapshotId: 'mapped'),
        ),
        regexTest: (_, _) => fail('the rollback rule should not run a regex'),
        capture: (_, _, _) =>
            fail('the rollback rule should not extract a capture'),
        optionalRemaining: () => const Duration(seconds: 1),
      );
      final observation = DemoObservation(
        DemoSource.alertmanager,
        DateTime.utc(2026, 11, 27),
      );
      final result = parseDemoSimulation(
        'alertmanager simulator',
        jsonEncode(simulation.toJson()),
      );
      verifyDemoSimulation(observation, result, 'current', 'mapped');
      final ruleIndex = result.trace.indexWhere(
        (rule) => rule.outcome == 'failed',
      );
      final failed = result.trace[ruleIndex];
      for (final (index, action) in [
        (0, failed.actions.first.copyWith(applied: true)),
        (
          failed.actions.length - 1,
          failed.actions.last.copyWith(effect: 'staged'),
        ),
      ]) {
        final actions = [...failed.actions]..[index] = action;
        final trace = [...result.trace]
          ..[ruleIndex] = failed.copyWith(actions: actions);
        expect(
          () => verifyDemoSimulation(
            observation,
            result.copyWith(trace: trace),
            'current',
            'mapped',
          ),
          throwsA(
            isA<DemoEvidenceError>().having(
              (e) => e.field,
              'field',
              'demo-link-bound action $index',
            ),
          ),
        );
      }
    },
  );

  test('Simulator malformed JSON and altered matcher actions fail', () {
    final observation = DemoObservation(
      DemoSource.generic,
      DateTime.utc(2026, 11, 27),
    );
    final result = RuleSimulationResult(
      ruleSource: 'active',
      snapshotId: 'current',
      snapshotRevision: 3,
      storedSnapshotId: 'mapped',
      noRulesActive: false,
      eventKind: 'alert',
      trace: [
        for (final rule in [
          'demo-annotate',
          'demo-delivery',
          'demo-link-bound',
          'demo-query',
        ])
          RuleTrace(
            ruleId: rule,
            outcome: 'not matched',
            conditions: [],
            actions: [],
          ),
        RuleTrace(
          ruleId: 'demo-generic',
          outcome: 'matched',
          conditions: [],
          actions: [
            ActionTrace(
              index: 0,
              type: 'label',
              detail: 'demo.mapping = corrected',
              effect: 'staged',
              applied: true,
            ),
          ],
        ),
      ],
      finalLabels: [
        SimulatedLabel(key: 'demo.mapping', value: 'corrected'),
        SimulatedLabel(key: 'region', value: 'lab'),
      ],
      finalLabelOrigins: [
        SimulatedLabel(key: 'demo.mapping', value: 'matcher'),
        SimulatedLabel(key: 'region', value: 'source'),
      ],
      finalLinks: [],
      finalSeverity: 'warning',
      baselineRoutes: [demoNatsOutput],
      addedRoutes: [],
      routeNote: '',
      sourceAbsent: false,
      baselineOverFanout: false,
      notes: [],
    );
    RuleSimulationResult decode() =>
        parseDemoSimulation('generic simulator', jsonEncode(result.toJson()));
    verifyDemoSimulation(observation, decode(), 'current', 'mapped');
    final actual = result.trace.last.actions.single;
    for (final altered in [
      actual.copyWith(type: 'route'),
      actual.copyWith(index: 1),
      actual.copyWith(detail: 'other.label = corrected'),
      actual.copyWith(applied: false),
    ]) {
      result.trace.last.actions[0] = altered;
      expect(
        () => verifyDemoSimulation(observation, decode(), 'current', 'mapped'),
        throwsA(
          isA<DemoEvidenceError>().having(
            (e) => e.field,
            'field',
            'demo-generic action 0',
          ),
        ),
      );
    }
    expect(
      () => parseDemoSimulation('generic simulator', 'malformed-private-text'),
      throwsA(
        isA<DemoEvidenceError>().having(
          (e) => '$e',
          'message',
          isNot(contains('malformed-private-text')),
        ),
      ),
    );
  });
}
