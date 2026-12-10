@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/correlation/correlation_policy.dart';
import 'package:correlia_server/src/correlation/group_key.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';

void main() {
  withServerpod(
    'incident counting',
    (builder, _) {
      late IncidentHarness h;

      setUp(() async {
        final session = builder.build();
        await IncidentHarness.reset(session);
        h = IncidentHarness(session);
      });

      tearDown(() async => h.expectCountersMatch());

      Future<bool> crossed(int id) async =>
          (await h.incident(id))['crossed_version'] != null;

      Future<int> crossings(int id) async => (await h.ledger(
        id,
      )).where((entry) => entry.$2 == 'threshold_crossed').length;

      Map<String, String> host(String? name) => {'grp': 'g1', 'host': ?name};

      test('threshold_of_three_distinct_active_alerts', () async {
        h.publish([incidentRule('r', count: 3)]);
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        expect(await crossed(id), isFalse);
        await h.fire('y', t: 1);
        expect(await crossed(id), isFalse);
        await h.fire('z', t: 2);
        expect(await crossed(id), isTrue);
        expect(await crossings(id), 1);
      });

      test('a_re_crossing_records_nothing_new', () async {
        h.publish([incidentRule('r', count: 3)]);
        await h.fire('x', t: 0);
        await h.fire('y', t: 1);
        await h.fire('z', t: 2);
        final id = (await h.incidentIds()).single;
        final crossedVersion = (await h.incident(id))['crossed_version'];
        await h.clear('x', t: 3);
        expect((await h.incident(id))['active_members'], 2);
        final result = await h.fire('w', t: 4);
        expect(result.crossed, 0);
        final incident = await h.incident(id);
        expect(incident['active_members'], 3);
        expect(incident['crossed_version'], crossedVersion);
        expect(await crossings(id), 1);
      });

      test('a_reopen_keeps_the_crossing', () async {
        h.publish([incidentRule('r', count: 2)]);
        await h.fire('x', t: 0);
        await h.fire('y', t: 1);
        final id = (await h.incidentIds()).single;
        final crossed = await h.incident(id);
        expect(crossed['crossed_version'], isNotNull);
        await h.clear('x', t: 2);
        await h.clear('y', t: 3);
        expect((await h.incident(id))['status'], 'resolved');
        await h.fire('x', t: 4);
        expect((await h.incident(id))['status'], 'open');
        final result = await h.fire('y', t: 5);
        expect(result.crossed, 0);
        final incident = await h.incident(id);
        expect(incident['active_members'], 2);
        for (final column in [
          'crossed_version',
          'crossed_seconds',
          'crossed_nanos',
        ]) {
          expect(incident[column], crossed[column], reason: column);
        }
        expect(await crossings(id), 1);
      });

      test('an_edited_threshold_does_not_apply_to_an_open_incident', () async {
        h.publish([incidentRule('r', count: 2)]);
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        expect((await h.incident(id))['crossed_version'], isNull);
        h.publish([incidentRule('r', count: 5, unit: 'observations')]);
        final result = await h.fire('y', t: 1);
        expect(result.joined, 1);
        expect(result.crossed, 1);
        expect(await h.incidentIds(), [id]);
        final incident = await h.incident(id);
        expect(incident['threshold_unit'], 'distinct_active_alerts');
        expect(incident['threshold_count'], 2);
        expect(incident['crossed_version'], incident['version']);
        expect((await h.ledger(id)).last, (
          incident['version'] as int,
          'threshold_crossed',
        ));
      });

      test('threshold_of_one_crosses_at_once', () async {
        h.publish([
          incidentRule('alerts', count: 1),
          incidentRule('observations', unit: 'observations', count: 1),
        ]);
        final result = await h.fire('x', t: 0);
        expect(result.opened, 2);
        expect(result.crossed, 2);
        for (final rule in ['alerts', 'observations']) {
          final id = (await h.incidentsOf(rule)).single;
          expect(await h.ledger(id), [(1, 'opened'), (2, 'threshold_crossed')]);
          expect((await h.incident(id))['crossed_version'], 2);
        }
      });

      test('a_host_less_first_alert_under_a_host_threshold_of_one', () async {
        h.publish([
          incidentRule(
            'r',
            unit: 'distinct_hosts',
            count: 1,
            hostField: 'labels.host',
          ),
        ]);
        await h.fire('x', t: 0, labels: host(null));
        final id = (await h.incidentIds()).single;
        expect(await crossed(id), isFalse);
        await h.fire('y', t: 1, labels: host('a'));
        expect(await crossed(id), isTrue);
        expect(await h.ledger(id), [
          (1, 'opened'),
          (2, 'member_joined'),
          (3, 'threshold_crossed'),
        ]);
      });

      test('observation_count_survives_clears_and_the_cap', () async {
        h.publish([
          incidentRule('r', unit: 'observations', count: 5, cap: 300),
        ]);
        await h.fire('x', t: 0);
        await h.fire('x', t: 10);
        await h.fire('y', t: 20);
        await h.fire('y', t: 30);
        await h.clear('y', t: 40);
        await h.fire('z', t: 400);
        final [a, b] = await h.incidentIds();
        expect((await h.incident(a))['admission_end'], 'cap');
        expect(await h.activeIn('z'), [b]);
        var first = await h.incident(a);
        expect(first['observation_count'], 4);
        expect(first['crossed_version'], isNull);
        final result = await h.fire('x', t: 410);
        expect(result.crossed, 1);
        first = await h.incident(a);
        expect(first['observation_count'], 5);
        expect(first['crossed_version'], isNotNull);
      });

      test(
        'observations_stop_at_resolve_and_close_and_continue_after_a_reopen',
        () async {
          h.publish([incidentRule('r', unit: 'observations', count: 3)]);
          await h.fire('x', t: 0);
          await h.fire('x', t: 5);
          final a = (await h.incidentIds()).single;
          await h.clear('x', t: 10);
          expect(await h.status(a), 'resolved');
          expect((await h.incident(a))['observation_count'], 2);
          final result = await h.fire('y', t: 20);
          expect(result.reopened, 1);
          expect(result.crossed, 1);
          final reopened = await h.incident(a);
          expect(reopened['observation_count'], 3);
          expect(reopened['crossed_version'], isNotNull);

          const g2 = {'grp': 'g2'};
          await h.fire('w', t: 0, labels: g2);
          final b = (await h.incidentIds()).last;
          await h.close(b);
          final closed = await h.incident(b);
          await h.fire('w', t: 30, labels: g2);
          await h.fire('w', t: 40, labels: g2);
          final after = await h.incident(b);
          expect(after['observation_count'], closed['observation_count']);
          expect(after['observation_count'], 1);
          expect(after['crossed_version'], isNull);
          expect(after['version'], closed['version']);
        },
      );

      test('a_below_threshold_incident_is_marked_for_consumers', () async {
        h.publish([incidentRule('r', count: 3)]);
        await h.fire('x', t: 0);
        await h.fire('y', t: 1);
        final incident = await h.incident((await h.incidentIds()).single);
        expect(incident['crossed_version'], isNull);
        expect(incident['crossed_seconds'], isNull);
        expect(incident['crossed_nanos'], isNull);
      });

      test('distinct_hosts_count_only_active_members_with_a_host', () async {
        h.publish([
          incidentRule(
            'r',
            unit: 'distinct_hosts',
            count: 2,
            hostField: 'labels.host',
          ),
        ]);
        await h.fire('a1', t: 0, labels: host('a'));
        final id = (await h.incidentIds()).single;
        await h.fire('a2', t: 1, labels: host('a'));
        await h.fire('none', t: 2, labels: host(null));
        var incident = await h.incident(id);
        expect(incident['distinct_hosts'], 1);
        expect(incident['crossed_version'], isNull);
        await h.fire('b1', t: 3, labels: host('b'));
        incident = await h.incident(id);
        expect(incident['distinct_hosts'], 2);
        expect(incident['crossed_version'], isNotNull);
      });

      test('a_closed_incident_does_not_cross_on_a_host_change', () async {
        h.publish([
          incidentRule(
            'r',
            unit: 'distinct_hosts',
            count: 2,
            hostField: 'labels.host',
          ),
        ]);
        await h.fire('a1', t: 0, labels: host('a'));
        final id = (await h.incidentIds()).single;
        await h.fire('a2', t: 1, labels: host('a'));
        await h.close(id);
        final closed = await h.incident(id);
        final entries = await h.entries(id);
        expect(closed['distinct_hosts'], 1);
        expect(closed['crossed_version'], isNull);
        final result = await h.fire('a2', t: 2, labels: host('b'));
        expect(result.crossed, 0);
        final after = await h.incident(id);
        expect(after['status'], 'closed');
        expect(after['distinct_hosts'], 2);
        expect(after['crossed_version'], isNull);
        expect(after['crossed_seconds'], isNull);
        expect(after['version'], closed['version']);
        expect(await h.entries(id), entries);
      });

      test('hosts_are_distinct_by_namespace_in_an_incident', () async {
        h.publish([
          incidentRule(
            'r',
            unit: 'distinct_hosts',
            count: 5,
            hostField: 'labels.host',
            acrossNamespaces: true,
          ),
        ]);
        await h.fire('disk', t: 0, labels: host('a'));
        final id = (await h.incidentIds()).single;
        await h.fire('cpu', t: 1, labels: host('a'));
        await h.fire('other', t: 2, labels: host('a'), namespace: 'payments');
        await h.fire('none', t: 3, labels: host(null));
        expect(await h.incidentIds(), [id]);
        final incident = await h.incident(id);
        expect(incident['active_members'], 4);
        expect(incident['distinct_hosts'], 2);
        expect(
          await h.rows(
            'SELECT members FROM incident_hosts WHERE incident_id = @id '
            'ORDER BY members',
            {'id': id},
          ),
          [
            {'members': 1},
            {'members': 2},
          ],
        );
      });

      test('a_nul_in_a_host_is_stored_and_stays_distinct', () async {
        h.publish([
          incidentRule(
            'r',
            unit: 'distinct_hosts',
            count: 3,
            hostField: 'labels.host',
          ),
        ]);
        await h.fire('x', t: 0, labels: host('h\u0000'));
        final id = (await h.incidentIds()).single;
        await h.fire('y', t: 1, labels: host('h%00'));
        await h.fire('z', t: 2, labels: host('h\u0000'));
        expect((await h.incident(id))['distinct_hosts'], 2);
        final hosts = await h.rows(
          'SELECT host_key FROM incident_hosts WHERE incident_id = @id',
          {'id': id},
        );
        expect(hosts, hasLength(2));
        await h.clear('x', t: 3);
        expect((await h.incident(id))['distinct_hosts'], 2);
        await h.clear('z', t: 4);
        expect((await h.incident(id))['distinct_hosts'], 1);
      });

      test('a_nul_in_a_host_selector_opens_its_incident', () async {
        h.publish([
          incidentRule(
            'r',
            unit: 'distinct_hosts',
            count: 5,
            hostField: 'labels.h\u0000~ost',
          ),
        ]);
        Map<String, String> pair(String nul, String literal) => {
          'grp': 'g1',
          'h\u0000~ost': nul,
          'h%00~ost': literal,
        };
        await h.fire('x', t: 0, labels: pair('a', 'b'));
        final id = (await h.incidentIds()).single;
        expect(
          (await h.incident(id))['host_selector'],
          'labels.h~!!~^^ost',
        );
        await h.fire('y', t: 1, labels: pair('a', 'c'));
        expect((await h.incident(id))['distinct_hosts'], 1);
        await h.fire('z', t: 2, labels: pair('d', 'b'));
        expect((await h.incident(id))['distinct_hosts'], 2);
      });

      test('a_member_s_host_changes', () async {
        h.publish([
          incidentRule(
            'r',
            unit: 'distinct_hosts',
            count: 3,
            hostField: 'labels.host',
          ),
        ]);
        await h.fire('m1', t: 0, labels: host('a'));
        final id = (await h.incidentIds()).single;
        await h.fire('m2', t: 1, labels: host('a'));
        await h.fire('m3', t: 2, labels: host('c'));
        var incident = await h.incident(id);
        expect(incident['distinct_hosts'], 2);
        final version = incident['version'] as int;
        final entries = (await h.ledger(id)).length;
        final result = await h.fire('m1', t: 3, labels: host('b'));
        expect(result.crossed, 1);
        incident = await h.incident(id);
        expect(incident['distinct_hosts'], 3);
        expect(incident['version'], version + 1);
        expect(await h.ledger(id), hasLength(entries + 1));
        expect((await h.ledger(id)).last, (version + 1, 'threshold_crossed'));
        await h.fire('m1', t: 4, labels: host(null));
        incident = await h.incident(id);
        expect(incident['distinct_hosts'], 2);
        expect(incident['version'], version + 1);
        expect(await h.ledger(id), hasLength(entries + 1));
        expect((await h.membership(id, 'm1'))!['host_key'], isNull);
      });

      test('an_edited_selector_applies_only_to_new_incidents', () async {
        Map<String, Object?> rule(String field) => incidentRule(
          'r',
          unit: 'distinct_hosts',
          count: 5,
          hostField: field,
          cap: 300,
        );
        String key(
          String selector,
          String value,
          Map<String, String> labels,
          String name,
        ) {
          final event = h.event(
            name,
            at: at(0),
            labels: labels,
            identity: {'host': value},
          );
          return CorrelationThreshold(
            1,
            ThresholdUnit.distinctHosts,
            hostField: GroupSelector.parse(selector),
          ).contribution(event, activeMember: true, applied: true)!.key;
        }

        h.publish([rule('labels.instance')]);
        await h.fire(
          'x',
          t: 0,
          labels: {'grp': 'g1', 'instance': 'i-x'},
          identity: {'host': 'h-x'},
        );
        final a = (await h.incidentIds()).single;
        h.publish([rule('identity_fields.host')]);
        const yLabels = {'grp': 'g1', 'instance': 'i-y'};
        await h.fire('y', t: 10, labels: yLabels, identity: {'host': 'h-y'});
        const zLabels = {'grp': 'g1', 'instance': 'i-z'};
        await h.fire('z', t: 400, labels: zLabels, identity: {'host': 'h-z'});
        final b = (await h.incidentIds()).last;
        expect(b, isNot(a));
        expect(await h.activeIn('y'), [a]);
        expect(await h.activeIn('z'), [b]);
        expect(
          (await h.membership(a, 'y'))!['host_key'],
          key('labels.instance', 'h-y', yLabels, 'y'),
        );
        expect(
          (await h.membership(b, 'z'))!['host_key'],
          key('identity_fields.host', 'h-z', zLabels, 'z'),
        );
        expect((await h.incident(a))['host_selector'], 'labels.instance');
        expect((await h.incident(b))['host_selector'], 'identity_fields.host');
        // x, a member since before the edit, repeats with new values in both
        // fields: A's stored selector picks the instance label.
        const xLabels = {'grp': 'g1', 'instance': 'i-x2'};
        await h.fire('x', t: 20, labels: xLabels, identity: {'host': 'h-x2'});
        expect(await h.activeIn('x'), [a]);
        expect(
          (await h.membership(a, 'x'))!['host_key'],
          key('labels.instance', 'h-x2', xLabels, 'x'),
        );
        final hosts = await h.rows(
          'SELECT host_key FROM incident_hosts WHERE incident_id = @id '
          'ORDER BY host_key',
          {'id': a},
        );
        expect(
          {for (final row in hosts) row['host_key']},
          {
            key('labels.instance', 'h-x2', xLabels, 'x'),
            key('labels.instance', 'h-y', yLabels, 'y'),
          },
        );
        expect((await h.incident(a))['distinct_hosts'], 2);
      });

      test('current_falls_peak_stays', () async {
        await h.fire('c', t: 0, severity: EventSeverity.critical);
        await h.fire('w', t: 1);
        final id = (await h.incidentIds()).single;
        await h.clear('c', t: 2);
        final incident = await h.incident(id);
        expect(incident['current_severity'], 'warning');
        expect(incident['peak_severity'], 'critical');
      });

      test('severity_follows_the_full_order', () async {
        const order = [
          EventSeverity.unknown,
          EventSeverity.info,
          EventSeverity.warning,
          EventSeverity.error,
          EventSeverity.critical,
        ];
        for (final (i, severity) in order.indexed) {
          await h.fire(severity.name, t: i, severity: severity);
          final incident = await h.incident((await h.incidentIds()).single);
          expect(incident['current_severity'], severity.name);
          expect(incident['peak_severity'], severity.name);
        }
        final id = (await h.incidentIds()).single;
        for (final (i, severity) in order.reversed.indexed.take(4)) {
          await h.clear(severity.name, t: 10 + i);
          final incident = await h.incident(id);
          expect(
            incident['current_severity'],
            order[order.length - 2 - i].name,
          );
          expect(incident['peak_severity'], 'critical');
        }
      });

      test('severity_of_an_active_member_changes', () async {
        await h.fire('w', t: 0);
        final id = (await h.incidentIds()).single;
        await h.fire('w', t: 1, severity: EventSeverity.critical);
        final incident = await h.incident(id);
        expect(incident['current_severity'], 'critical');
        expect(incident['peak_severity'], 'critical');
        expect((await h.membership(id, 'w'))!['severity'], 'critical');
        expect((await h.ledger(id)).last, (2, 'severity_changed'));
      });

      test('no_active_member', () async {
        await h.fire('w', t: 0);
        final id = (await h.incidentIds()).single;
        await h.clear('w', t: 1);
        final incident = await h.incident(id);
        expect(incident['current_severity'], isNull);
        expect(incident['peak_severity'], 'warning');
      });

      test('an_edited_cap_does_not_apply_to_an_open_incident', () async {
        await h.fire('x', t: 0);
        final a = (await h.incidentIds()).single;
        h.publish([incidentRule('r', cap: 60)]);
        await h.fire('y', t: 600);
        expect(await h.activeIn('y'), [a]);
        expect(await h.incidentIds(), [a]);
        expect((await h.incident(a))['max_open_seconds'], isNull);
      });

      test('an_incident_keeps_its_opening_snapshot_id', () async {
        h.publish([incidentRule('r', cap: 60)]);
        final opening = h.snapshotId;
        await h.fire('x', t: 0);
        final a = (await h.incidentIds()).single;
        h.publish([incidentRule('r', cap: 60)]);
        final edited = h.snapshotId;
        expect(edited, isNot(opening));
        await h.fire('w', t: 10);
        expect(await h.activeIn('w'), [a]);
        await h.fire('y', t: 600);
        final [_, b] = await h.incidentIds();
        expect(await h.activeIn('y'), [b]);
        expect((await h.incident(a))['snapshot_id'], opening);
        expect((await h.incident(b))['snapshot_id'], edited);
      });

      test('a_removed_rule_s_member_still_updates_its_incident', () async {
        await h.fire('x', t: 0);
        final a = (await h.incidentIds()).single;
        h.publish(const []);
        await h.fire('x', t: 1, severity: EventSeverity.critical);
        expect((await h.membership(a, 'x'))!['severity'], 'critical');
        expect((await h.incident(a))['current_severity'], 'critical');
        expect(await h.incidentIds(), [a]);
      });

      test('a_removed_rule_s_incident_still_resolves', () async {
        await h.fire('x', t: 0);
        final a = (await h.incidentIds()).single;
        h.publish(const []);
        await h.clear('x', t: 1);
        expect(await h.status(a), 'resolved');
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
