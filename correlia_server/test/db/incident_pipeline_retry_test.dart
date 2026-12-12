@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/pipeline/queue_operations.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/storage_budget.dart';

void main() {
  withServerpod(
    'incident retries',
    (builder, _) {
      late IncidentPipeline p;
      setUp(() async {
        p = IncidentPipeline(builder.build());
        await IncidentHarness.reset(p.session);
        await installStorageFixture(p.session, p.clock());
      });
      test('Correct and replay a failing regex selection', () async {
        final first = await p.publish([
          incidentRule('old'),
          incidentRule('bad', when: matchName),
        ]);
        await p.seed([problem('node', 0)]);
        final worker = p.worker(regex: controlledRegex(expire: () => true));
        for (var attempt = 0; attempt < 5; attempt++) {
          expect(await worker.processOne(), isTrue);
        }
        await p.ledger([]);
        final ops = QueueOperations(p.session, clock: p.clock);
        final failure = (await ops.list(
          QueueFailureFilter(kind: QueueFailureKind.raw),
        )).failures.single;
        expect(
          await p.scalar('SELECT config_snapshot_id FROM raw_inbox'),
          first,
        );
        final corrected = await p.publish([incidentRule('fixed', count: 1)]);
        expect(
          (await ops.replayOne(
            QueueFailureKind.raw,
            failure.occurrence,
            'operator',
          )).queued,
          1,
        );
        await worker.pinOne();
        expect(await worker.processOne(), isTrue);
        final row = (await p.incidents()).single;
        expect(row['snapshot_id'], corrected);
        expect(row['rule_id'], 'fixed');
        expect(row['observation_count'], 1);
        await p.ledger(['opened', 'threshold_crossed']);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: true,
    testGroupTagsOverride: ['db'],
  );
}
