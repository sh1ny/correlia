import 'dart:async';

import 'package:correlia_server/src/access/access.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/session_manager.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/person_access.dart' show unknownHandle;
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

const _ana = 'ana@example.org';
const _ben = 'ben@example.org';
const _admin = 'admin@example.org';

Matcher _ended({required bool current, required List<int> ended}) =>
    isA<SessionsEnded>()
        .having((e) => e.current, 'current', current)
        .having((e) => e.ended, 'ended', ended);

Matcher _refused(SessionRefusal refusal) =>
    isA<SessionChangeRefused>().having((r) => r.refusal, 'refusal', refusal);

void main() {
  withServerpod(
    'session management',
    (builder, _) {
      late SignInBench bench;
      late int ana;
      late int admin;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        ana = await bench.person(_ana, state: 'active', role: 'operator');
        admin = await bench.person(_admin, state: 'active', role: 'admin');
      });

      Future<List<int>> handleBytes(int sessionId) async =>
          parseSessionHandle(await bench.handleOf(sessionId))!;

      Future<String> state(int sessionId) async {
        final row = await bench.sessionRow(sessionId);
        return row.ended == null ? 'live' : 'ended:${row.reason}';
      }

      Future<bool> works(BenchSession s) async =>
          await bench.call(bench.lookup(), s.secret) is Proceed;

      test('SI20 end another browser', () async {
        final first = await bench.signIn(ana, _ana);
        final other = await bench.signIn(ana, _ana);
        final result = await bench.sessions().endOne(
          personId: ana,
          callerSessionId: first.sessionId,
          handle: await handleBytes(other.sessionId),
        );
        expect(result, _ended(current: false, ended: [other.sessionId]));
        expect(await state(other.sessionId), 'ended:$endedByPersonReason');
        final last = (await bench.events(other.sessionId)).last;
        expect(
          (last.kind, last.actor, last.detail),
          ('session_ended', 'person:$ana', endedByPersonReason),
        );
        expect(await works(other), isFalse);
        expect(await works(first), isTrue);
      });

      test('SI22c a person ends their current session', () async {
        final s = await bench.signIn(ana, _ana);
        await bench.seedCode(ana, '515151');
        final result = await bench.sessions().endOne(
          personId: ana,
          callerSessionId: s.sessionId,
          handle: await handleBytes(s.sessionId),
        );
        expect(result, _ended(current: true, ended: [s.sessionId]));
        expect(await state(s.sessionId), 'ended:signed out');
        final ended = [
          for (final e in await bench.events(s.sessionId))
            if (e.kind == 'session_ended') e,
        ];
        expect(ended, hasLength(1));
        expect(ended.single.actor, 'person:$ana');
        expect(await works(s), isFalse);
        // The unused code still signs the person in.
        expect(
          await bench.service().enterCode(_ana, '515151'),
          isA<EntrySignedIn>(),
        );
      });

      test('SI21 end all others', () async {
        final sessions = [
          for (var i = 0; i < 3; i++) await bench.signIn(ana, _ana),
        ];
        final current = sessions[1];
        final result = await bench.sessions().endAllOthers(
          personId: ana,
          callerSessionId: current.sessionId,
        );
        expect(
          result,
          _ended(
            current: false,
            ended: [sessions[0].sessionId, sessions[2].sessionId],
          ),
        );
        expect(
          [for (final s in sessions) await works(s)],
          [
            false,
            true,
            false,
          ],
        );
      });

      test("SI22 someone else's session", () async {
        final mine = await bench.signIn(ana, _ana);
        final ben = await bench.person(_ben, state: 'active');
        final theirs = await bench.signIn(ben, _ben);
        final events = await bench.allEvents();
        for (final handle in [
          await handleBytes(theirs.sessionId),
          parseSessionHandle(unknownHandle)!,
        ]) {
          expect(
            await bench.sessions().endOne(
              personId: ana,
              callerSessionId: mine.sessionId,
              handle: handle,
            ),
            _refused(SessionRefusal.notFound),
          );
        }
        expect(await bench.allEvents(), events);
        expect(await works(mine), isTrue);
        expect(await works(theirs), isTrue);
      });

      group("SI22b the caller's session ends while the call waits", () {
        final calls =
            <
              String,
              Future<SessionChange> Function(
                SessionManager,
                BenchSession,
                BenchSession,
              )
            >{
              'end another': (m, caller, other) async => m.endOne(
                personId: caller.personId,
                callerSessionId: caller.sessionId,
                handle: parseSessionHandle(
                  await bench.handleOf(other.sessionId),
                )!,
              ),
              'end all others': (m, caller, _) => m.endAllOthers(
                personId: caller.personId,
                callerSessionId: caller.sessionId,
              ),
            };
        for (final MapEntry(key: name, value: call) in calls.entries) {
          test(name, () async {
            final caller = await bench.signIn(ana, _ana);
            final other = await bench.signIn(ana, _ana);
            final adminSession = await bench.signIn(admin, _admin);
            final steps = <SessionChangeStep>[];
            final waiting = bench.sessions(
              probe: (step) async {
                steps.add(step);
                final ended = await bench.sessions().endPersonSessions(
                  adminId: admin,
                  adminSessionId: adminSession.sessionId,
                  targetId: ana,
                );
                expect(
                  ended,
                  _ended(
                    current: false,
                    ended: [caller.sessionId, other.sessionId],
                  ),
                );
              },
            );
            expect(
              await call(waiting, caller, other),
              _refused(SessionRefusal.signedOut),
            );
            expect(steps, [SessionChangeStep.beforeLocks]);
            for (final s in [caller, other]) {
              expect(await state(s.sessionId), 'ended:$endedByAdminReason');
              final ended = [
                for (final e in await bench.events(s.sessionId))
                  if (e.kind == 'session_ended') (e.actor, e.detail),
              ];
              expect(ended, [('person:$admin', endedByAdminReason)]);
            }
          });
        }
      });

      group('SI22 an end that cannot finish in time answers 503', () {
        final calls =
            <
              String,
              Future<SessionChange> Function(
                SessionManager,
                BenchSession,
                BenchSession,
              )
            >{
              'end another': (m, caller, other) async => m.endOne(
                personId: caller.personId,
                callerSessionId: caller.sessionId,
                handle: parseSessionHandle(
                  await bench.handleOf(other.sessionId),
                )!,
              ),
              'end all others': (m, caller, _) => m.endAllOthers(
                personId: caller.personId,
                callerSessionId: caller.sessionId,
              ),
            };
        for (final MapEntry(key: name, value: call) in calls.entries) {
          test('$name: the person lock is held past the lock cutoff', () async {
            final caller = await bench.signIn(ana, _ana);
            final other = await bench.signIn(ana, _ana);
            final release = await bench.hold((o, tx) async {
              await o.db.unsafeQuery(
                'SELECT 1 FROM person WHERE id = $ana FOR UPDATE',
                transaction: tx,
              );
            });
            var released = false;
            addTearDown(() async {
              if (!released) await release();
            });
            final events = await bench.allEvents();
            final m = bench.sessions(transact: await bench.placesTransact());
            expect(
              await call(m, caller, other),
              isA<SessionChangeUnavailable>(),
            );
            released = true;
            await release();
            expect(await bench.allEvents(), events);
            expect(await works(caller), isTrue);
            expect(await works(other), isTrue);
          });

          test('$name: the deadline passes before COMMIT is sent', () async {
            final caller = await bench.signIn(ana, _ana);
            final other = await bench.signIn(ana, _ana);
            final stalled = Completer<void>();
            addTearDown(() {
              if (!stalled.isCompleted) stalled.complete();
            });
            final events = await bench.allEvents();
            final m = bench.sessions(
              transact: await bench.placesTransact(
                length: const Duration(milliseconds: 800),
              ),
              probe: (_) => stalled.future,
            );
            expect(
              await call(m, caller, other),
              isA<SessionChangeUnavailable>(),
            );
            stalled.complete();
            expect(await bench.allEvents(), events);
            expect(await works(caller), isTrue);
            expect(await works(other), isTrue);
          });
        }
      });

      test("SI23 an admin ends a person's sessions", () async {
        final s = await bench.signIn(ana, _ana);
        final adminSession = await bench.signIn(admin, _admin);
        await bench.seedCode(ana, '616161');
        final result = await bench.sessions().endPersonSessions(
          adminId: admin,
          adminSessionId: adminSession.sessionId,
          targetId: ana,
        );
        expect(result, _ended(current: false, ended: [s.sessionId]));
        expect(await works(s), isFalse);
        expect(await bench.code(ana), isNull);
        expect(
          await bench.service().enterCode(_ana, '616161'),
          isA<EntryRefused>(),
        );
        expect(await works(adminSession), isTrue);
      });

      group('SI23b ending sessions races a code entry', () {
        test('the entry commits first', () async {
          final adminSession = await bench.signIn(admin, _admin);
          await bench.seedCode(ana, '717171');
          late Future<SessionChange> end;
          final entry = bench
              .service(
                probe: (SignInStep step, SqlTx tx) async {
                  if (step != SignInStep.budgetLock) return;
                  end = bench.sessions().endPersonSessions(
                    adminId: admin,
                    adminSessionId: adminSession.sessionId,
                    targetId: ana,
                  );
                  await bench.waitForLockWaiter('FROM person WHERE id IN');
                },
              )
              .enterCode(_ana, '717171');
          expect(await entry, isA<EntrySignedIn>());
          expect(await end, isA<SessionsEnded>());
          expect(await bench.liveSessions(ana), 0);
        });

        test('the end commits first', () async {
          final adminSession = await bench.signIn(admin, _admin);
          await bench.seedCode(ana, '818181');
          final charged = await bench.budget(guessBudgetName) ?? 0;
          final entry = await bench
              .service(
                probe: (SignInStep step, SqlTx tx) async {
                  if (step != SignInStep.addressLookup) return;
                  expect(
                    await bench.sessions().endPersonSessions(
                      adminId: admin,
                      adminSessionId: adminSession.sessionId,
                      targetId: ana,
                    ),
                    isA<SessionsEnded>(),
                  );
                },
              )
              .enterCode(_ana, '818181');
          expect(entry, isA<EntryRefused>());
          expect(await bench.budget(guessBudgetName), charged + 1);
          expect(await bench.liveSessions(ana), 0);
        });

        test(
          'the entry holds the person row past the end\'s lock cutoff',
          () async {
            final adminSession = await bench.signIn(admin, _admin);
            await bench.seedCode(ana, '919191');
            final ends = bench.sessions(transact: await bench.placesTransact());
            SessionChange? end;
            final entry = await bench
                .service(
                  probe: (SignInStep step, SqlTx tx) async {
                    if (step != SignInStep.budgetLock) return;
                    end = await ends.endPersonSessions(
                      adminId: admin,
                      adminSessionId: adminSession.sessionId,
                      targetId: ana,
                    );
                  },
                )
                .enterCode(_ana, '919191');
            expect(end, isA<SessionChangeUnavailable>());
            expect(entry, isA<EntrySignedIn>());
            expect(await bench.liveSessions(ana), 1);
            expect(
              await bench.sessions().endPersonSessions(
                adminId: admin,
                adminSessionId: adminSession.sessionId,
                targetId: ana,
              ),
              isA<SessionsEnded>(),
            );
            expect(await bench.liveSessions(ana), 0);
          },
        );

        test(
          'the end holds the person row past the entry\'s lock cutoff',
          () async {
            final adminSession = await bench.signIn(admin, _admin);
            await bench.seedCode(ana, '929292');
            final charged = await bench.budget(guessBudgetName);
            final code = await bench.code(ana);
            final locked = Completer<void>();
            final commit = Completer<void>();
            addTearDown(() {
              if (!commit.isCompleted) commit.complete();
            });
            final inner = bench.transact();
            final end = bench
                .sessions(
                  transact: <T>(Future<T> Function(SqlTx tx) body) =>
                      inner<T>((tx) async {
                        final value = await body(tx);
                        locked.complete();
                        await commit.future;
                        return value;
                      }),
                )
                .endPersonSessions(
                  adminId: admin,
                  adminSessionId: adminSession.sessionId,
                  targetId: ana,
                );
            await locked.future;
            final entry = await bench
                .service(transact: await bench.placesTransact())
                .enterCode(_ana, '929292');
            expect(entry, isA<EntryRefused>());
            expect(await bench.budget(guessBudgetName), charged);
            expect(await bench.code(ana), code);
            expect(await bench.liveSessions(ana), 0);
            commit.complete();
            expect(await end, isA<SessionsEnded>());
            expect(await bench.code(ana), isNull);
            expect(await bench.liveSessions(ana), 0);
          },
        );
      });

      test('SI24b an admin targets their own ID', () async {
        final first = await bench.signIn(admin, _admin);
        final second = await bench.signIn(admin, _admin);
        final events = await bench.allEvents();
        expect(
          await bench.sessions().endPersonSessions(
            adminId: admin,
            adminSessionId: first.sessionId,
            targetId: admin,
          ),
          _refused(SessionRefusal.ownAccount),
        );
        expect(await bench.allEvents(), events);
        expect(await works(first), isTrue);
        expect(await works(second), isTrue);
      });

      test('an admin write refused for a removed or unknown person and for '
          'a caller who is no longer an admin', () async {
        final s = await bench.signIn(ana, _ana);
        final adminSession = await bench.signIn(admin, _admin);
        final gone = await bench.person('gone@example.org', state: 'removed');
        final events = await bench.allEvents();
        for (final target in [gone, 999999]) {
          expect(
            await bench.sessions().endPersonSessions(
              adminId: admin,
              adminSessionId: adminSession.sessionId,
              targetId: target,
            ),
            _refused(SessionRefusal.notFound),
          );
        }
        await bench.session.db.unsafeExecute(
          "UPDATE person SET role = 'operator' WHERE id = $admin",
        );
        expect(
          await bench.sessions().endPersonSessions(
            adminId: admin,
            adminSessionId: adminSession.sessionId,
            targetId: ana,
          ),
          _refused(SessionRefusal.forbidden),
        );
        expect(await bench.allEvents(), events);
        expect(await works(s), isTrue);
      });
    },
    testGroupTagsOverride: ['db'],
    rollbackDatabase: RollbackDatabase.disabled,
  );
}
