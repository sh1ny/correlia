import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/correlation/correlation_document.dart';
import 'package:correlia_server/src/correlation/correlation_policy.dart';
import 'package:test/test.dart';

import 'fixture.dart';

CorrelationRule _rule({String? unit, Object? cap}) => CorrelationDocument.parse(
  correlationSection([
    correlationRule(
      'r',
      {'kind': 'same_service'},
      threshold: {'count': 3, 'unit': ?unit},
      cap: cap,
    ),
  ]),
).rules.single;

AdmissionDecision _admit(
  CorrelationRule rule,
  EventTimestamp candidate, {
  bool alreadyActive = false,
}) => rule.admission(
  openedAt: observed,
  candidateObservedAt: candidate,
  alreadyActive: alreadyActive,
);

void main() {
  test('stable fingerprint and distinct applied event IDs', () {
    final a = correlationEvent();
    final b = correlationEvent(observation: 'two');
    final byAlert = _rule().threshold;
    final byEvent = _rule(unit: 'observations').threshold;
    expect(
      byAlert.contribution(a, activeMember: true, applied: true)?.key,
      a.fingerprint,
    );
    expect(
      byAlert.contribution(b, activeMember: true, applied: true),
      byAlert.contribution(a, activeMember: true, applied: true),
    );
    expect(
      byEvent.contribution(b, activeMember: true, applied: true)?.key,
      b.eventId,
    );
    expect(
      byEvent.contribution(b, activeMember: true, applied: true),
      isNot(byEvent.contribution(a, activeMember: true, applied: true)),
    );
  });

  test('distinct hosts are scoped by namespace and missing adds none', () {
    final policy = _rule(unit: 'distinct_hosts').threshold;
    final events = [
      correlationEvent(),
      correlationEvent(service: 'disk'),
      correlationEvent(namespace: 'other'),
      correlationEvent(host: null),
    ];
    final contributions = events
        .map((e) => policy.contribution(e, activeMember: true, applied: true))
        .toList();
    expect(contributions[0], contributions[1]);
    expect(contributions[2], isNot(contributions[0]));
    expect(contributions[3], isNull);
  });

  test('no new contribution for recovery stale or duplicate', () {
    final firing = correlationEvent();
    final recovered = correlationEvent(
      status: EventStatus.resolved,
      observation: 'recover',
    );
    final observations = _rule(unit: 'observations').threshold;
    expect(
      observations.contribution(recovered, activeMember: false, applied: true),
      isNull,
    );
    expect(
      observations.contribution(firing, activeMember: true, applied: false),
      isNull,
    );
    expect(
      _rule().threshold.contribution(
        recovered,
        activeMember: false,
        applied: true,
      ),
      isNull,
    );
  });

  test('crossing requires rising from below threshold', () {
    final policy = _rule().threshold;
    expect(policy.crosses(previous: 2, current: 3), isTrue);
    expect(policy.crosses(previous: 2, current: 4), isTrue);
    expect(policy.crosses(previous: 3, current: 4), isFalse);
    expect(policy.crosses(previous: 3, current: 2), isFalse);
  });

  test('a later increase can recross', () {
    final policy = _rule().threshold;
    expect(policy.crosses(previous: 3, current: 2), isFalse);
    expect(policy.crosses(previous: 2, current: 3), isTrue);
  });

  test('uncapped admission is independent of observed age', () {
    expect(
      _admit(_rule(), EventTimestamp.parse('9999-12-31T23:59:59Z')),
      AdmissionDecision.admit,
    );
  });

  test('cap expires at the nanosecond boundary only for new members', () {
    final rule = _rule(cap: 300);
    EventTimestamp at(int seconds, int nanos) =>
        EventTimestamp.fromParts(observed.seconds + seconds, nanos);
    expect(_admit(rule, at(300, observed.nanos - 1)), AdmissionDecision.admit);
    expect(
      _admit(rule, at(300, observed.nanos)),
      AdmissionDecision.notAdmitting,
    );
    expect(
      _admit(rule, at(301, observed.nanos)),
      AdmissionDecision.notAdmitting,
    );
    expect(
      _admit(rule, at(301, observed.nanos), alreadyActive: true),
      AdmissionDecision.admit,
    );
  });

  test('observed time controls admission', () {
    final event = correlationEvent(
      observedAt: EventTimestamp.fromParts(observed.seconds + 10, 0),
    );
    final rule = _rule(cap: 5);
    expect(_admit(rule, event.observedAt), AdmissionDecision.notAdmitting);
    expect(_admit(rule, event.sourceTime!), AdmissionDecision.admit);
  });

  test('rejects invalid caps with their field path', () {
    for (final cap in [0, -1, 0.5, '5', 2147483648]) {
      expect(
        () => _rule(cap: cap),
        throwsA(
          isA<CorrelationDocumentError>().having(
            (error) => error.field,
            'field',
            'correlation.rules[0].max_open_seconds',
          ),
        ),
      );
    }
  });

  test('same rule ID uses each supplied admission policy', () {
    final candidate = EventTimestamp.fromParts(
      observed.seconds + 301,
      observed.nanos,
    );
    expect(_admit(_rule(), candidate), AdmissionDecision.admit);
    expect(_admit(_rule(cap: 300), candidate), AdmissionDecision.notAdmitting);
  });
}
