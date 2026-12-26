@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_client/correlia_client.dart';
import 'package:test/test.dart';

import '../support/incident_operator_process.dart';
import '../support/team_fixture.dart';
import '../support/test_people.dart';

void main() {
  test(
    'P10 Removal clears every team role',
    () => withOperatorProcess((p) async {
      final api = await p.start();
      final pg = await p.connect();
      final people = await p.admin(api);
      final sam = await p.join(api, 'sam', PersonRole.viewer);
      final kim = await p.join(api, 'kim', PersonRole.viewer);
      const email = 'sam@example.test';
      for (final (person, team, role) in [
        (sam, 'red', 'viewer'),
        (sam, 'blue', 'operator'),
        (kim, 'blue', 'operator'),
      ]) {
        await pg.execute(teamGrant(person.id, team, role));
      }
      Future<List<String>> roles(TestPerson person) async => [
        for (final row in await pg.execute(
          'SELECT team_id,role FROM team_member '
          "WHERE person_id='${person.id}' ORDER BY team_id",
        ))
          '${row[0]} ${row[1]}',
      ];

      await people.changeRole(email, PersonRole.incidentOperator);
      expect(await roles(sam), ['blue operator', 'red viewer']);
      await people.remove(email);
      expect(await roles(sam), isEmpty);
      await people.invite(email, PersonRole.viewer);
      final me = await p.client(api, await p.signIn(api, email)).me.get();
      expect((me.id, me.role), (sam.id, PersonRole.viewer));
      expect(await roles(sam), isEmpty);
      expect(await roles(kim), ['blue operator']);
    }),
  );
}
