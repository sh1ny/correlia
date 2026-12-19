import 'dart:async';

import 'package:correlia_server/src/access/access_pipeline.dart';
import 'package:correlia_server/src/access/access_sweep.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/session_store.dart';
import 'package:correlia_server/src/access/session_watch.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

const _ana = 'ana@example.test';
const _idle = Duration(hours: 12);

final _signedOut = isA<Refusal>().having(
  (r) => r.answer,
  'answer',
  AccessAnswer.unauthorized,
);

final _unavailable = isA<Refusal>().having(
  (r) => r.answer,
  'answer',
  AccessAnswer.unavailable,
);

void main() {
  withServerpod(
    'session expiry',
    (builder, _) {
      late SignInBench bench;
      late int ana;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        ana = await bench.person(_ana);
      });

      Future<void> expectExpiredOnce(BenchSession s, DateTime at) async {
        final row = await bench.sessionRow(s.sessionId);
        expect(row.ended, at);
        expect(row.reason, 'expired');
        expect(
          (await bench.events(s.sessionId)).map((e) => (e.kind, e.detail)),
          [('sign_in', null), ('session_ended', 'expired')],
        );
        expect(
          (await bench.events(s.sessionId)).last.at,
          at,
          reason: 'the event carries the expiry time',
        );
      }

      test('SI16 an idle session ends', () async {
        final s = await bench.signIn(ana, _ana);
        await bench.advance(_idle + const Duration(minutes: 30));
        expect(await bench.call(bench.lookup(), s.secret), _signedOut);
        await expectExpiredOnce(s, benchStart.add(_idle));
        expect(
          (await bench.events(s.sessionId)).last.actor,
          'server',
        );
      });

      group('SI16b a use whose write is held', () {
        test('run 1: another connection holds the row', () async {
          final s = await bench.signIn(ana, _ana);
          await bench.advance(const Duration(hours: 11, minutes: 59));
          final release = await bench.holdSession(s.sessionId);
          expect(await bench.call(bench.lookup(), s.secret), isA<Proceed>());
          await release();
          expect(bench.lines, ['Session use not recorded: row_locked']);
          expect((await bench.sessionRow(s.sessionId)).lastUsed, benchStart);

          await bench.advance(const Duration(minutes: 2));
          expect(await bench.call(bench.lookup(), s.secret), _signedOut);
          await expectExpiredOnce(s, benchStart.add(_idle));
        });

        test('run 2: nothing holds the row', () async {
          final s = await bench.signIn(ana, _ana);
          await bench.advance(const Duration(hours: 11, minutes: 59));
          final usedAt = bench.now;
          expect(await bench.call(bench.lookup(), s.secret), isA<Proceed>());
          expect((await bench.sessionRow(s.sessionId)).lastUsed, usedAt);
          await bench.advance(const Duration(minutes: 2));
          expect(await bench.call(bench.lookup(), s.secret), isA<Proceed>());
          expect(bench.lines, isEmpty);
        });
      });

      test('SI16e a use whose commit reply is lost', () async {
        final s = await bench.signIn(ana, _ana);
        await bench.advance(const Duration(hours: 11, minutes: 59));
        final usedAt = bench.now;
        final armed = ArmedTransact(bench.transact(), CommitFault.applied);
        final lookup = bench.lookup(
          transact: armed.transact,
          probe: (step) async {
            if (step == SessionStep.touchLocked) armed.arm();
          },
        );
        expect(await bench.call(lookup, s.secret), isA<Proceed>());
        expect(armed.hits, 1);
        expect(bench.lines, ['Session use outcome unknown: StateError']);
        // An independent connection reads the committed use.
        expect((await bench.sessionRow(s.sessionId)).lastUsed, usedAt);
        await bench.advance(const Duration(minutes: 2));
        expect(await bench.call(bench.lookup(), s.secret), isA<Proceed>());
      });

      test('SI17 use keeps a session alive, but not past 7 days', () async {
        final s = await bench.signIn(ana, _ana);
        final lookup = bench.lookup();
        for (var hour = 1; hour < 7 * 24; hour++) {
          await bench.advance(const Duration(hours: 1));
          expect(
            await bench.call(lookup, s.secret),
            isA<Proceed>(),
            reason: 'hour $hour',
          );
        }
        await bench.advance(const Duration(hours: 1));
        expect(await bench.call(lookup, s.secret), _signedOut);
        await expectExpiredOnce(s, benchStart.add(const Duration(days: 7)));
      });

      for (final fault in CommitFault.values) {
        test('SI16f an expiry whose commit reply is lost '
            '(${fault.name})', () async {
          final s = await bench.signIn(ana, _ana);
          await bench.advance(_idle + const Duration(minutes: 5));
          final armed = ArmedTransact(bench.transact(), fault);
          final lookup = bench.lookup(
            transact: armed.transact,
            probe: (step) async {
              if (step == SessionStep.expiryLocked) armed.arm();
            },
          );
          expect(await bench.call(lookup, s.secret), _unavailable);
          expect(armed.hits, 1);
          expect(bench.lines, ['Session expiry outcome unknown: StateError']);
          final afterFirst = await bench.sessionRow(s.sessionId);
          expect(afterFirst.lastUsed, benchStart, reason: 'nothing revived');

          await bench.advance(const Duration(minutes: 1));
          expect(await bench.call(bench.lookup(), s.secret), _signedOut);
          expect(await bench.call(bench.lookup(), s.secret), _signedOut);
          await expectExpiredOnce(s, benchStart.add(_idle));
          expect((await bench.sessionRow(s.sessionId)).lastUsed, benchStart);
        });
      }

      test('SI16c a touch that runs after the idle deadline', () async {
        final s = await bench.signIn(ana, _ana);
        await bench.advance(_idle - const Duration(seconds: 1));
        final lookup = bench.lookup(
          probe: (step) async {
            if (step == SessionStep.touchLocked) {
              await bench.advance(const Duration(seconds: 2));
            }
          },
        );
        expect(await bench.call(lookup, s.secret), isA<Proceed>());
        final row = await bench.sessionRow(s.sessionId);
        expect(row.lastUsed, benchStart);
        expect(row.ended, isNull);
        expect(await bench.call(bench.lookup(), s.secret), _signedOut);
        await expectExpiredOnce(s, benchStart.add(_idle));
      });

      group('SI16g a touch that crosses the idle deadline', () {
        /// A clock that returns its instant and then moves it on by
        /// [step], counting its calls.
        Future<void> steppingClock(DateTime start, Duration step) =>
            bench.session.db.unsafeSimpleExecute('''
              CREATE TABLE IF NOT EXISTS session_test_clock (
                instant timestamptz NOT NULL, step interval NOT NULL,
                calls int NOT NULL);
              DELETE FROM session_test_clock;
              INSERT INTO session_test_clock VALUES
                ('${start.toIso8601String()}',
                 '${step.inMilliseconds} milliseconds', 0);
              CREATE OR REPLACE FUNCTION correlia_now() RETURNS timestamptz
                LANGUAGE sql VOLATILE AS
                'UPDATE session_test_clock SET calls = calls + 1,
                   instant = instant + step RETURNING instant - step';
            ''');

        Future<int> clockCalls() async =>
            (await bench.session.db.unsafeQuery(
                  'SELECT calls FROM session_test_clock',
                )).single[0]!
                as int;

        Future<void> setInstant(DateTime instant) =>
            bench.session.db.unsafeExecute(
              'UPDATE session_test_clock SET instant = @t',
              parameters: QueryParameters.named({'t': instant}),
            );

        tearDown(
          () => bench.session.db.unsafeSimpleExecute(
            'DROP TABLE IF EXISTS session_test_clock',
          ),
        );

        for (final (batch, control) in [
          (false, false),
          (false, true),
          (true, false),
          (true, true),
        ]) {
          test(
            '${batch ? 'a stream batch' : 'a lookup'}: '
            '${control ? 'control: the sample is before the deadline' : 'the clock passes the deadline during the hold'}',
            () async {
              final s = await bench.signIn(ana, _ana);
              final deadline = benchStart.add(_idle);
              await steppingClock(
                deadline.subtract(const Duration(seconds: 1)),
                const Duration(milliseconds: 2),
              );
              var callsBeforeUpdate = 0;
              final firstSample = deadline.subtract(
                const Duration(milliseconds: 1),
              );
              Future<void> probe(SessionStep step) async {
                if (step != SessionStep.touchLocked) return;
                await setInstant(
                  control
                      ? firstSample
                      : deadline.add(const Duration(milliseconds: 1)),
                );
                callsBeforeUpdate = await clockCalls();
              }

              if (batch) {
                final touched = await SqlStreamCheckStore(
                  bench.transact(),
                  probe: probe,
                ).touch([s.sessionId], const Duration(milliseconds: 250));
                expect(
                  touched,
                  isA<TxCommitted<int>>().having(
                    (t) => t.value,
                    'touched',
                    control ? 1 : 0,
                  ),
                );
              } else {
                final lookup = bench.lookup(probe: probe);
                expect(await bench.call(lookup, s.secret), isA<Proceed>());
              }
              expect(
                await clockCalls() - callsBeforeUpdate,
                1,
                reason: 'the update sampled the clock once',
              );
              final row = await bench.sessionRow(s.sessionId);
              expect(row.ended, isNull);
              if (control) {
                expect(row.lastUsed, firstSample);
              } else {
                expect(row.lastUsed, benchStart);
                expect(row.lastUsed.isAfter(deadline), isFalse);
              }
            },
          );
        }
      });

      group('SI16d a sweep that read a session before a touch', () {
        test(
          'run 1: the touch commits between the read and the update',
          () async {
            final s = await bench.signIn(ana, _ana);
            await bench.advance(_idle - const Duration(seconds: 1));
            final touchedAt = bench.now;
            final updated = Completer<void>();
            final commit = Completer<void>();
            final touch = bench.transact()<bool>((tx) async {
              final done = await touchSession(tx, s.sessionId);
              updated.complete();
              await commit.future;
              return done;
            });
            await updated.future;
            await bench.advance(const Duration(seconds: 2));
            final steps = <SessionStep>[];
            final sweep = AccessSweep(
              transact: bench.transact(),
              log: bench.lines.add,
              probe: (step) async {
                steps.add(step);
                if (step == SessionStep.sweepCandidatesRead) {
                  commit.complete();
                  expect(await touch, isA<TxCommitted<bool>>());
                }
              },
            );
            final outcome = await sweep.run();
            expect(steps, contains(SessionStep.sweepCandidatesRead));
            expect(outcome.expired, 0);
            final row = await bench.sessionRow(s.sessionId);
            expect(row.ended, isNull);
            expect(row.lastUsed, touchedAt);
            expect(await bench.call(bench.lookup(), s.secret), isA<Proceed>());
          },
        );

        for (final adminFirst in [true, false]) {
          test('run 2: an admin end and the sweep race '
              '(${adminFirst ? 'admin' : 'sweep'} first)', () async {
            final s = await bench.signIn(ana, _ana);
            await bench.advance(_idle + const Duration(seconds: 1));
            final transact = bench.transact();
            Future<List<int>> adminEnd() async =>
                switch (await transact<List<int>>(
                  (tx) => endSessions(
                    tx,
                    personId: ana,
                    reason: 'admin',
                    actor: 'person:999',
                  ),
                )) {
                  TxCommitted(:final value) => value,
                  final other => fail('admin end failed: $other'),
                };
            var adminEnded = <int>[];
            final sweep = AccessSweep(
              transact: transact,
              log: bench.lines.add,
              probe: (step) async {
                if (adminFirst && step == SessionStep.sweepCandidatesRead) {
                  adminEnded = await adminEnd();
                }
              },
            );
            final outcome = await sweep.run();
            if (!adminFirst) adminEnded = await adminEnd();
            final row = await bench.sessionRow(s.sessionId);
            final events = await bench.events(s.sessionId);
            expect(
              events.where((e) => e.kind == 'session_ended'),
              hasLength(1),
            );
            if (adminFirst) {
              expect(adminEnded, [s.sessionId]);
              expect(outcome.expired, 0);
              expect(row.reason, 'admin');
              expect(events.last.actor, 'person:999');
            } else {
              expect(adminEnded, isEmpty);
              expect(outcome.expired, 1);
              expect(row.reason, 'expired');
              expect(row.ended, benchStart.add(_idle));
            }
          });
        }
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
