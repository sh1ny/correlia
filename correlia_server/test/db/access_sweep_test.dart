import 'dart:async';

import 'package:correlia_server/src/access/access_sweep.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/session_store.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/db/sql_tx.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

const _second = Duration(seconds: 1);
const _month = Duration(days: 30);
const _day = Duration(days: 1);
const _ana = 'ana@example.test';

void main() {
  withServerpod(
    'access sweep',
    (builder, _) {
      late SignInBench bench;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
      });

      /// Inserts [count] sessions of [personId] with ids from [from], created
      /// and last used at [used] and ended at [ended] (null for live).
      Future<void> sessions(
        int personId, {
        required int from,
        required int count,
        required DateTime used,
        DateTime? ended,
      }) => bench.session.db.unsafeExecute(
        '''
        INSERT INTO person_session ("personId", "tokenDigest", handle,
          "createdAt", "lastUsedAt", "endedAt", "endReason", browser)
        SELECT @person, decode(md5('t' || i) || md5('u' || i), 'hex'),
          decode(md5('h' || i), 'hex'),
          @used::timestamptz AT TIME ZONE 'UTC',
          @used::timestamptz AT TIME ZONE 'UTC',
          @ended::timestamptz AT TIME ZONE 'UTC',
          CASE WHEN @ended::timestamptz IS NULL THEN NULL ELSE 'signed out'
          END,
          'Other on Other'
        FROM generate_series(@from::int, @from::int + @count::int - 1) i
        ''',
        parameters: QueryParameters.named({
          'person': personId,
          'used': used,
          'ended': ended,
          'from': from,
          'count': count,
        }),
      );

      Future<int?> sessionWithToken(int i) async {
        final rows = await bench.session.db.unsafeQuery(
          "SELECT id FROM person_session WHERE \"tokenDigest\" = "
          "decode(md5('t' || $i) || md5('u' || $i), 'hex')",
        );
        return rows.isEmpty ? null : rows.single[0]! as int;
      }

      Future<void> codeExpiringAt(int personId, DateTime at) =>
          bench.session.db.unsafeExecute(
            '''
            INSERT INTO sign_in_code ("personId", challenge, "codeHmac",
              "expiresAt", "wrongTries")
            VALUES (@id, 1, '\\x00'::bytea,
              @at::timestamptz AT TIME ZONE 'UTC', 0)
            ''',
            parameters: QueryParameters.named({'id': personId, 'at': at}),
          );

      Future<List<String>> rows(String table) async => [
        for (final row in await bench.session.db.unsafeQuery(
          'SELECT to_jsonb(x)::text FROM $table x ORDER BY id',
        ))
          row[0]! as String,
      ];

      Future<int> count(String table) async =>
          (await bench.session.db.unsafeQuery(
                'SELECT count(*) FROM $table',
              )).single[0]!
              as int;

      test('SI40 deletion at the boundaries', () async {
        await bench.setClock(benchStart.add(const Duration(days: 60)));
        final now = bench.now;
        final ana = await bench.person('ana@example.test', state: 'active');
        final used = now.subtract(const Duration(days: 40));
        await sessions(
          ana,
          from: 1,
          count: 1,
          used: used,
          ended: now.subtract(_month).add(_second),
        );
        await sessions(
          ana,
          from: 2,
          count: 1,
          used: used,
          ended: now.subtract(_month),
        );
        await sessions(
          ana,
          from: 3,
          count: 1,
          used: used,
          ended: now.subtract(_month).subtract(_second),
        );
        await sessions(
          ana,
          from: 4,
          count: 1,
          used: now.subtract(const Duration(hours: 1)),
        );
        await sessions(ana, from: 5, count: 1, used: now.subtract(_second));
        final doomed = (await sessionWithToken(3))!;
        await bench.session.db.unsafeExecute(
          '''
          INSERT INTO access_event ("occurredAt", kind, "actorRef",
            "subjectPersonId", "subjectSessionId", "eventCount", detail)
          VALUES (now(), 'sign_in', 'person:$ana', $ana, $doomed, 1, NULL)
          ''',
        );
        final codeOwners = [
          for (final name in ['b', 'c', 'd'])
            await bench.person('$name@example.test'),
        ];
        await codeExpiringAt(codeOwners[0], now.subtract(_day).add(_second));
        await codeExpiringAt(codeOwners[1], now.subtract(_day));
        await codeExpiringAt(
          codeOwners[2],
          now.subtract(_day).subtract(_second),
        );
        final sessionsBefore = await rows('person_session');
        final codesBefore = await rows('sign_in_code');
        final eventsBefore = await rows('access_event');

        final outcome = await AccessSweep(
          transact: bench.transact(),
          log: bench.lines.add,
        ).run();

        expect(outcome, isA<SweepFinished>());
        expect(outcome.deleted, 2);
        expect(outcome.expired, 0);
        expect(await sessionWithToken(3), isNull);
        for (final i in [1, 2, 4, 5]) {
          expect(await sessionWithToken(i), isNotNull, reason: 'session $i');
        }
        final codeOwnersLeft = [
          for (final row in await bench.session.db.unsafeQuery(
            'SELECT "personId" FROM sign_in_code ORDER BY "personId"',
          ))
            row[0]! as int,
        ];
        expect(codeOwnersLeft, codeOwners.take(2));
        expect(await rows('access_event'), eventsBefore);
        expect(
          await rows('person_session'),
          [
            for (final r in sessionsBefore)
              if (!r.contains('"id": $doomed,')) r,
          ],
        );
        expect(await rows('sign_in_code'), codesBefore.take(2));
      });

      // A request replaces an expired code in place, keeping its row id.
      // The sweep must judge the row it deletes, not the id it chose.
      for (final first in ['request', 'sweep']) {
        test('SI40c a sweep never deletes the code a request is replacing '
            '($first holds the row first)', () async {
          await bench.setClock(benchStart.add(const Duration(days: 60)));
          final ana = await bench.person(_ana, state: 'active');
          await codeExpiringAt(ana, bench.now.subtract(_day * 2));
          final codes = ScriptedCodes();

          // Holds the first transaction of [inner] after its body ran, until
          // [gate] completes; later ones run straight through.
          final gate = Completer<void>();
          final bodyRan = Completer<void>();
          Transact holding(Transact inner) =>
              <T>(Future<T> Function(SqlTx tx) body) => inner<T>((tx) async {
                final result = await body(tx);
                if (!bodyRan.isCompleted) {
                  bodyRan.complete();
                  await gate.future;
                }
                return result;
              });

          final requestTransact = first == 'request'
              ? holding(bench.transact())
              : bench.transact();
          final sweepTransact = first == 'sweep'
              ? holding(bench.transact())
              : bench.transact();
          final service = bench.service(
            codes: codes,
            transact: requestTransact,
          );
          final sweep = AccessSweep(
            transact: sweepTransact,
            log: bench.lines.add,
          );

          late Future<RequestAnswer> request;
          late Future<SweepOutcome> sweeping;
          if (first == 'request') {
            request = service.requestCode(_ana);
            await bodyRan.future;
            sweeping = sweep.run();
            await bench.waitForLockWaiter('DELETE FROM sign_in_code');
          } else {
            sweeping = sweep.run();
            await bodyRan.future;
            request = service.requestCode(_ana);
            await bench.waitForLockWaiter('INSERT INTO sign_in_code');
          }
          gate.complete();
          expect(await request, isA<RequestAnswered>());
          expect(await sweeping, isA<SweepFinished>());

          expect(await count('sign_in_code'), 1);
          expect(
            await bench.service().enterCode(_ana, codes.drawn.single),
            isA<EntrySignedIn>(),
          );
        });
      }

      for (final held in ['person', 'session']) {
        test(
          'SI40d a busy $held row is skipped and the rest is swept',
          () async {
            await bench.setClock(benchStart.add(const Duration(days: 90)));
            final ben = await bench.person('ben@example.test', state: 'active');
            final ana = await bench.person(_ana, state: 'active');
            final stale = bench.now.subtract(const Duration(days: 1));
            // Ben's expired sessions come first in id order.
            await sessions(ben, from: 1, count: 2, used: stale);
            await sessions(ana, from: 3, count: 3, used: stale);
            final benFirst = (await sessionWithToken(1))!;

            // Another transaction holds Ben's row until the sweeps are done.
            final locked = Completer<void>();
            final release = Completer<void>();
            final holder = bench.transact()<void>((tx) async {
              await tx.query(
                switch (held) {
                  'person' => 'SELECT id FROM person WHERE id = @id FOR UPDATE',
                  _ =>
                    'SELECT id FROM person_session WHERE id = @id FOR UPDATE',
                },
                {'id': held == 'person' ? ben : benFirst},
              );
              locked.complete();
              await release.future;
            });
            await locked.future;

            final writes = await bench.placesTransact();
            final outcome = await AccessSweep(
              transact: writes,
              log: bench.lines.add,
            ).run();
            // A batch whose every candidate is busy ends the run.
            final onlyBusy = await AccessSweep(
              transact: writes,
              log: bench.lines.add,
              batch: 1,
            ).run();
            release.complete();
            expect(await holder, isA<TxCommitted<void>>());

            expect(outcome, isA<SweepFinished>());
            expect(onlyBusy, isA<SweepFinished>());
            final live = await bench.session.db.unsafeQuery(
              'SELECT "personId", count(*) FROM person_session '
              'WHERE "endedAt" IS NULL GROUP BY "personId"',
            );
            expect(
              {for (final r in live) r[0]! as int: r[1]! as int},
              {
                ben: held == 'person' ? 2 : 1,
              },
            );
            expect(outcome.expired, held == 'person' ? 3 : 4);
            expect(onlyBusy.expired, 0);
            expect(bench.lines, isEmpty);
          },
        );
      }

      for (final fault in ['stopped', 'acknowledgement lost']) {
        test(
          'SI40b a sweep across several batches, interrupted ($fault)',
          () async {
            await bench.setClock(benchStart.add(const Duration(days: 90)));
            final ana = await bench.person('ana@example.test', state: 'active');
            await sessions(
              ana,
              from: 1,
              count: 2500,
              used: bench.now.subtract(const Duration(days: 60)),
              ended: bench.now.subtract(const Duration(days: 45)),
            );
            var deleted = 0;
            if (fault == 'stopped') {
              final interrupted = AccessSweep(
                transact: bench.transact(),
                log: bench.lines.add,
                probe: (step) async {
                  if (step == SessionStep.sweepBatchCommitted) {
                    throw StateError('test fault after the first batch');
                  }
                },
              );
              await expectLater(interrupted.run(), throwsStateError);
            } else {
              final armed = ArmedTransact(
                bench.transact(),
                CommitFault.applied,
              );
              final lossy = AccessSweep(
                transact: armed.transact,
                log: bench.lines.add,
                probe: (step) async {
                  if (step == SessionStep.sweepLockWon) armed.arm();
                },
              );
              final outcome = await lossy.run();
              expect(outcome, isA<SweepStopped>());
              expect(armed.hits, 1);
              expect(bench.lines, [
                'Access sweep batch outcome unknown: StateError',
              ]);
            }
            expect(await count('person_session'), 1500);

            // Two processes start their next sweeps at once, on the two
            // write places they share with code requests.
            final places = await bench.ownPlaces();
            final writes = bench.transactOn(
              places,
              length: const Duration(seconds: 5),
            );
            final requests = bench.service(transact: writes);
            final trace = <String>[];
            var cleaning = 0;
            var mostCleaning = 0;
            final firstLoss = Completer<String>();
            final runs = <String, Future<SweepOutcome>>{};
            final answers = <RequestAnswer>[];
            AccessSweep process(String name) => AccessSweep(
              transact: writes,
              log: bench.lines.add,
              probe: (step) async {
                switch (step) {
                  case SessionStep.sweepLockWon:
                    cleaning++;
                    mostCleaning = cleaning > mostCleaning
                        ? cleaning
                        : mostCleaning;
                    trace.add('$name won');
                    // Hold the first win until the other process has tried
                    // and its sweep has ended: its place is back at once.
                    if (!firstLoss.isCompleted) {
                      await runs[await firstLoss.future];
                      expect(places.queue.free, 1);
                    }
                  case SessionStep.sweepLockLost:
                    trace.add('$name lost');
                    if (!firstLoss.isCompleted) firstLoss.complete(name);
                  case SessionStep.sweepBatchCommitted:
                    cleaning--;
                    trace.add('$name committed');
                    // Between batches the sweep holds no place, and a code
                    // request is admitted.
                    expect(places.queue.free, 2);
                    answers.add(
                      await requests.requestCode('ana@example.test'),
                    );
                  case SessionStep.sweepCandidatesRead ||
                      SessionStep.touchLocked ||
                      SessionStep.expiryLocked:
                    break;
                }
              },
            );
            for (final name in ['a', 'b']) {
              runs[name] = process(name).run();
            }
            final outcomes = await Future.wait(runs.values);
            for (final o in outcomes) {
              deleted += o.deleted;
            }
            final yielded = outcomes.whereType<SweepYielded>().single;
            expect(yielded.deleted, 0, reason: 'the loser deleted nothing');
            expect(outcomes.whereType<SweepFinished>(), hasLength(1));
            expect(mostCleaning, 1);
            expect(trace.where((t) => t.endsWith('lost')), hasLength(1));
            expect(deleted, 1500);
            expect(answers, isNotEmpty);
            expect(answers, everyElement(isA<RequestAnswered>()));
            expect(places.queue.busyRefusals, 0);
            expect(await count('person_session'), 0);
          },
        );
      }
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
