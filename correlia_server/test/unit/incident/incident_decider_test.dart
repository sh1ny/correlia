import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/correlation/correlation_policy.dart';
import 'package:correlia_server/src/incident/incident_decider.dart';
import 'package:test/test.dart';

EventTimestamp at(int seconds, [int nanos = 0]) =>
    EventTimestamp.fromParts(1_000_000 + seconds, nanos);

IncidentFacts incident(
  int id, {
  IncidentStatus status = IncidentStatus.open,
  bool admissionOpen = true,
  AdmissionEnd? end,
  int openedAt = 0,
  int? resolvedAt,
  int resolvedNanos = 0,
  int? cap,
  int reopen = 300,
}) => IncidentFacts(
  id: id,
  status: status,
  admissionOpen: admissionOpen,
  admissionEnd: end,
  openedAt: at(openedAt),
  resolvedAt: resolvedAt == null ? null : at(resolvedAt, resolvedNanos),
  policy: IncidentPolicy(
    threshold: const CorrelationThreshold(
      1,
      ThresholdUnit.distinctActiveAlerts,
    ),
    maxOpenSeconds: cap,
    reopenSeconds: reopen,
  ),
);

CandidateView view({
  LatestMembership? latestMembership,
  IncidentFacts? admitting,
  IncidentFacts? latest,
  bool formerInAdmitting = false,
  bool formerInLatest = false,
}) => CandidateView(
  latestMembership: latestMembership,
  admitting: admitting,
  latest: latest,
  formerInAdmitting: formerInAdmitting,
  formerInLatest: formerInLatest,
);

void main() {
  group('selection order', () {
    test('an empty group opens an unlinked incident', () {
      final placement = decidePlacement(view(), at(0));
      expect(placement, isA<OpenNew>());
      placement as OpenNew;
      expect(placement.link, isNull);
      expect(placement.endAdmissionOf, isNull);
      expect(placement.closedLink, isNull);
    });

    test('an open latest membership wins over an admitting incident', () {
      final placement = decidePlacement(
        view(
          latestMembership: LatestMembership(
            incident: incident(1, admissionOpen: false, end: AdmissionEnd.cap),
            leftAfterClose: false,
          ),
          admitting: incident(2),
        ),
        at(10_000),
      );
      expect(placement, isA<RejoinLatest>());
      expect((placement as RejoinLatest).incidentId, 1);
    });

    test('a new alert joins the admitting incident under its cap', () {
      final placement = decidePlacement(
        view(admitting: incident(2, cap: 300)),
        at(299),
      );
      expect(placement, isA<JoinAdmitting>());
      expect((placement as JoinAdmitting).former, isFalse);
    });

    test('a cap refusal ends admission and opens a cap successor', () {
      final placement = decidePlacement(
        view(admitting: incident(2, cap: 300)),
        at(300),
      );
      expect(placement, isA<OpenNew>());
      placement as OpenNew;
      expect(placement.endAdmissionOf, 2);
      expect(placement.link, (predecessor: 2, reason: LinkReason.cap));
    });

    test('a former member joins the admitting incident past the cap', () {
      final placement = decidePlacement(
        view(admitting: incident(2, cap: 60), formerInAdmitting: true),
        at(600),
      );
      expect(placement, isA<JoinAdmitting>());
      expect((placement as JoinAdmitting).former, isTrue);
    });
  });

  group('reopen window', () {
    IncidentFacts resolved({int reopen = 300, bool marker = true, int? cap}) =>
        incident(
          3,
          status: IncidentStatus.resolved,
          resolvedAt: 1000,
          reopen: reopen,
          admissionOpen: marker,
          end: marker ? null : AdmissionEnd.cap,
          cap: cap,
        );

    test('inside the window reopens, including before the resolve', () {
      for (final observed in [at(1299), at(1000), at(-2600)]) {
        expect(
          decidePlacement(view(latest: resolved()), observed),
          isA<Reopen>(),
          reason: '${observed.seconds}',
        );
      }
    });

    test('at the window end a resolved link opens', () {
      final placement = decidePlacement(view(latest: resolved()), at(1300));
      expect(placement, isA<OpenNew>());
      expect(
        (placement as OpenNew).link,
        (predecessor: 3, reason: LinkReason.resolved),
      );
    });

    test('the window end counts nanoseconds', () {
      final latest = incident(
        3,
        status: IncidentStatus.resolved,
        resolvedAt: 1000,
        resolvedNanos: 500,
      );
      expect(
        decidePlacement(view(latest: latest), at(1300, 499)),
        isA<Reopen>(),
      );
      final placement = decidePlacement(view(latest: latest), at(1300, 500));
      expect(placement, isA<OpenNew>());
      expect(
        (placement as OpenNew).link,
        (predecessor: 3, reason: LinkReason.resolved),
      );
    });

    test('a window of zero never reopens', () {
      for (final observed in [at(1000, 1), at(999)]) {
        expect(
          decidePlacement(view(latest: resolved(reopen: 0)), observed),
          isA<OpenNew>(),
        );
      }
    });

    test('an incident whose admission ended does not reopen', () {
      final placement = decidePlacement(
        view(latest: resolved(marker: false)),
        at(1010),
      );
      expect(placement, isA<OpenNew>());
      expect(
        (placement as OpenNew).link,
        (predecessor: 3, reason: LinkReason.cap),
      );
    });

    test('a former member reopens past the cap; a new alert does not', () {
      expect(
        decidePlacement(
          view(latest: resolved(cap: 60), formerInLatest: true),
          at(1100),
        ),
        isA<Reopen>(),
      );
      final refused = decidePlacement(
        view(latest: resolved(cap: 60)),
        at(1100),
      );
      expect(refused, isA<OpenNew>());
      expect((refused as OpenNew).endAdmissionOf, 3);
    });
  });

  group('closed link (D9)', () {
    final closedLatest = LatestMembership(
      incident: incident(
        5,
        status: IncidentStatus.closed,
        admissionOpen: false,
        end: AdmissionEnd.close,
      ),
      leftAfterClose: true,
    );

    test('a member that left after the close links its destination', () {
      final placement = decidePlacement(
        view(latestMembership: closedLatest, admitting: incident(6)),
        at(0),
      );
      expect(placement, isA<JoinAdmitting>());
      expect(placement.closedLink, 5);
    });

    test('a member that left before the close gets no closed link', () {
      final placement = decidePlacement(
        view(
          latestMembership: LatestMembership(
            incident: closedLatest.incident,
            leftAfterClose: false,
          ),
          latest: closedLatest.incident,
        ),
        at(0),
      );
      expect(placement.closedLink, isNull);
      expect(
        (placement as OpenNew).link,
        (predecessor: 5, reason: LinkReason.closed),
      );
    });
  });

  test('severity order and current severity', () {
    expect(
      higherSeverity(EventSeverity.warning, EventSeverity.critical),
      EventSeverity.critical,
    );
    expect(higherSeverity(null, EventSeverity.info), EventSeverity.info);
    expect(
      currentSeverity({EventSeverity.warning: 1, EventSeverity.info: 2}),
      EventSeverity.warning,
    );
    expect(currentSeverity({EventSeverity.critical: 0}), isNull);
  });

  test('only an open, uncrossed incident at its threshold crosses', () {
    expect(
      crossesNow(
        status: IncidentStatus.open,
        crossed: false,
        count: 3,
        threshold: 3,
      ),
      isTrue,
    );
    expect(
      crossesNow(
        status: IncidentStatus.open,
        crossed: true,
        count: 3,
        threshold: 3,
      ),
      isFalse,
    );
    expect(
      crossesNow(
        status: IncidentStatus.closed,
        crossed: false,
        count: 9,
        threshold: 3,
      ),
      isFalse,
    );
  });
}
