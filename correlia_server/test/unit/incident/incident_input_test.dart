import 'package:correlia_server/src/incident/incident_input.dart';
import 'package:correlia_server/src/state/transition.dart';
import 'package:test/test.dart';

void main() {
  test('only applied and repaired outcomes reach the incident writer', () {
    expect(
      {
        for (final outcome in StreamOutcome.values)
          if (reachesIncidentWriter(outcome)) outcome,
      },
      {StreamOutcome.applied, StreamOutcome.repaired},
    );
  });
}
