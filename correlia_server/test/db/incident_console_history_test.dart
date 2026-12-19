@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/db/sql_tx.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';

void main() {
  withServerpod(
    'prospective incident history',
    (builder, _) {
      late Session session;
      late IncidentHarness h;

      setUp(() async {
        session = builder.build();
        addTearDown(session.close);
        await IncidentHarness.reset(session);
        h = IncidentHarness(session);
      });

      Future<OperatorIncident> reference(int id) async =>
          (id: id, version: (await h.incident(id))['version'] as int);

      Future<MembershipActionResult> move(MembershipAction action) =>
          session.db.transaction(($tx) async {
            final tx = ServerpodSqlTx(session, $tx, timeoutInSeconds: 5);
            return IncidentWriter(
              session,
              beforeQuery: () async {},
            ).changeMembership(
              tx,
              action,
              actor: const OperatorActor('moves'),
              now: h.now,
            );
          });

      test(
        'reopen records both observation times, including a late re-fire',
        () async {
          h.publish([incidentRule('r', count: 1, reopen: 300)]);
          await h.fire('x', t: 0);
          await h.clear('x', t: 40);
          final id = (await h.incidentIds()).single;
          final openedAgain = await h.fire('y', t: 39, nanos: 987654321);
          expect(openedAgain.reopened, 1);
          final row = await h.incident(id);
          expect(row['prior_resolved_seconds'], at(40).seconds);
          expect(row['prior_resolved_nanos'], 0);
          expect(row['reopened_seconds'], at(39).seconds);
          expect(row['reopened_nanos'], 987654321);
          expect(row['resolved_seconds'], isNull);
          expect((await h.membership(id, 'x'))!['departure_kind'], 'cleared');
        },
      );

      test(
        'rejoining an old row leaves its placement absent and stamps its reorder',
        () async {
          await h.fire('stays', t: 0);
          await h.fire('returns', t: 1);
          final id = (await h.incidentIds()).single;
          await h.clear('returns', t: 2);
          final old = (await h.membership(id, 'returns'))!;
          await session.db.unsafeExecute(
            '''
          UPDATE incident_alerts SET first_placement_version=NULL,
            last_reorder_version=NULL,departure_kind=NULL
          WHERE incident_id=@id AND alert_id=@alert
        ''',
            parameters: QueryParameters.named({
              'id': id,
              'alert': old['alert_id'],
            }),
          );
          await h.fire('returns', t: 1);
          final member = (await h.membership(id, 'returns'))!;
          final row = await h.incident(id);
          expect(member['first_joined_seconds'], old['first_joined_seconds']);
          expect(member['last_joined_seconds'], old['first_joined_seconds']);
          expect(member['rejoined'], isTrue);
          expect(member['first_placement_version'], isNull);
          expect(member['left_seconds'], isNull);
          expect(member['departure_kind'], isNull);
          expect(member['last_reorder_version'], row['version']);
          expect(row['member_reorder_version'], row['version']);
          await h.fire('returns', t: 3, severity: EventSeverity.critical);
          final changed = await h.incident(id);
          expect(changed['member_reorder_version'], changed['version']);
          expect(
            (await h.membership(id, 'returns'))!['last_reorder_version'],
            changed['version'],
          );
        },
      );

      test(
        'move back keeps the original join and flags the new ordering',
        () async {
          h.publish([incidentRule('r', count: 2)]);
          await h.fire('stays', t: 0);
          await h.fire('moves', t: 1);
          final id = (await h.incidentIds()).single;
          final initial = (await h.membership(id, 'moves'))!;
          final crossed = await reference(id);
          expect(initial['first_placement_version'], crossed.version - 1);
          final split = await move(
            SplitIncident(crossed, initial['alert_id'] as int),
          );
          final splitMember = (await h.membership(id, 'moves'))!;
          expect(splitMember['departure_kind'], 'split');
          expect(splitMember['departure_incident_id'], split.target.id);
          expect(splitMember['last_reorder_version'], split.source.version);
          final merged = await move(MergeIncidents(split.target, split.source));
          final returned = (await h.membership(id, 'moves'))!;
          final child = (await h.membership(split.target.id, 'moves'))!;
          expect(
            returned['first_placement_version'],
            initial['first_placement_version'],
          );
          expect(
            returned['first_joined_seconds'],
            initial['first_joined_seconds'],
          );
          expect(returned['rejoined'], isTrue);
          expect(returned['departure_kind'], isNull);
          expect(returned['departure_incident_id'], isNull);
          expect(returned['last_reorder_version'], merged.target.version);
          expect(
            (await h.incident(id))['member_reorder_version'],
            merged.target.version,
          );
          expect((await h.incident(split.target.id))['merged_member_count'], 1);
          expect(child['departure_kind'], 'merge');
          expect(child['departure_incident_id'], id);
          await h.fire('moves', t: 2, severity: EventSeverity.critical);
          expect(
            (await h.membership(split.target.id, 'moves'))!['severity'],
            'warning',
          );
          expect(
            (await h.membership(
              split.target.id,
              'moves',
            ))!['departure_incident_id'],
            id,
          );
          await h.expectCountersMatch();
        },
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
