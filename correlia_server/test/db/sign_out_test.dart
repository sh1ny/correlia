import 'dart:async';

import 'package:correlia_server/src/access/access_check.dart';
import 'package:correlia_server/src/access/access_pipeline.dart';
import 'package:correlia_server/src/access/access_sweep.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/session_store.dart';
import 'package:correlia_server/src/access/session_watch.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/access/sign_out.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';
import '../support/stream_watch_bench.dart';

const _ana = 'ana@example.test';
const _ben = 'ben@example.test';
const _idle = Duration(hours: 12);
const _otherSecret = 'another-test-service-secret-0123456789abcdef';

final _signedOut = isA<Refusal>().having(
  (r) => r.answer,
  'answer',
  AccessAnswer.unauthorized,
);

/// A touch of [sessionId] that has updated its row and holds it
/// uncommitted until the returned function is called; it then commits or
/// rolls back.
Future<Future<void> Function()> _heldTouch(
  SignInBench bench,
  int sessionId, {
  required bool commits,
}) async {
  final updated = Completer<void>();
  final finish = Completer<void>();
  final touch = bench.transact()<bool>((tx) async {
    await touchSession(tx, sessionId);
    updated.complete();
    await finish.future;
    if (!commits) throw StateError('test rollback');
    return true;
  });
  await updated.future;
  return () async {
    finish.complete();
    await touch;
  };
}

Matcher _answered(SignOutAnswer answer) =>
    isA<SignOutAnswered>().having((a) => a.answer, 'answer', answer);

void main() {
  withServerpod(
    'sign-out',
    (builder, _) {
      late SignInBench bench;
      late int ana;
      late String installation;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        ana = await bench.person(_ana);
        installation = await bench.installationId();
      });

      Future<SignOutResult> signOut(
        String? cookie,
        String handle, {
        SignOutService? through,
        String? expectedInstallation,
      }) => (through ?? bench.signOuts()).signOut(
        cookieSecret: cookie,
        expectedSession: handle,
        expectedInstallation: expectedInstallation ?? installation,
      );

      Future<String> sessionState(int id) async {
        final row = await bench.sessionRow(id);
        return row.ended == null ? 'live' : 'ended:${row.reason}';
      }

      test('SI18 a kept cookie stops working', () async {
        final s = await bench.signIn(ana, _ana);
        final handle = await bench.handleOf(s.sessionId);
        await bench.advance(const Duration(minutes: 5));
        expect(
          await signOut(s.secret, handle),
          _answered(SignOutAnswer.signedOut),
        );
        final row = await bench.sessionRow(s.sessionId);
        expect(row.reason, 'signed out');
        expect(row.ended, bench.now);
        expect(
          (await bench.events(s.sessionId)).map((e) => (e.kind, e.actor)),
          [('sign_in', 'person:$ana'), ('session_ended', 'person:$ana')],
        );
        // The copy of the old cookie.
        expect(await bench.call(bench.lookup(), s.secret), _signedOut);
        expect(
          await signOut(s.secret, handle),
          _answered(SignOutAnswer.notSignedIn),
        );
      });

      test('SI18b a lost sign-in reply', () async {
        await bench.seedCode(ana, '135790');
        final service = bench.service();
        // The reply of the first entry never reaches the browser.
        expect(await service.enterCode(_ana, '135790'), isA<EntrySignedIn>());
        expect(
          await service.enterCode(_ana, '135790'),
          same(const EntryRefused()),
        );
        final unused =
            (await bench.session.db.unsafeQuery(
                  'SELECT id FROM person_session WHERE "personId" = @id',
                  parameters: QueryParameters.named({'id': ana}),
                )).single[0]!
                as int;

        await bench.advance(_idle);
        final sweep = await AccessSweep(
          transact: bench.transact(),
          log: bench.lines.add,
        ).run();
        expect(sweep.expired, 1);
        expect(
          await service.enterCode(_ana, '135790'),
          same(const EntryRefused()),
        );
        final row = await bench.sessionRow(unused);
        expect(row.reason, 'expired');
        expect(row.ended, benchStart.add(_idle));
        final fresh = await bench.signIn(ana, _ana);
        expect(await bench.call(bench.lookup(), fresh.secret), isA<Proceed>());
      });

      test(
        'SI18c another account signed in before a recovered sign-out',
        () async {
          final ben = await bench.person(_ben);
          final s = await bench.signIn(ana, _ana);
          final sHandle = await bench.handleOf(s.sessionId);
          // Another tab signs in as Ben; the browser now holds T's cookie.
          final t = await bench.signIn(ben, _ben);
          expect(
            await signOut(t.secret, sHandle),
            _answered(SignOutAnswer.sessionChanged),
          );
          expect(await sessionState(t.sessionId), 'live');
          expect(await sessionState(s.sessionId), 'live');
          expect(await bench.call(bench.lookup(), t.secret), isA<Proceed>());
        },
      );

      group('SI19g the session ends while sign-out waits', () {
        final runs = <String, Future<void> Function(int person)>{
          'admin': (person) async {
            final ended = await bench.transact()<List<int>>(
              (tx) => endSessions(
                tx,
                personId: person,
                reason: 'admin',
                actor: 'person:999',
              ),
            );
            expect(ended, isA<TxCommitted<List<int>>>());
          },
          'flagged key reset': (_) => _reset(
            bench,
            AccessKeys.fromSecret(_otherSecret, benchOrigin),
            const ResetFlags(newServiceSecret: true),
          ),
          'origin-only reset': (_) => _reset(
            bench,
            AccessKeys(benchKeys.hmac, 'http://localhost:9099'),
            const ResetFlags(newConsoleOrigin: true),
          ),
          'plain reset': (_) => _reset(bench, benchKeys, const ResetFlags()),
          'control': (_) async {},
        };
        for (final MapEntry(key: name, value: interfere) in runs.entries) {
          test(name, () async {
            final s = await bench.signIn(ana, _ana);
            final handle = await bench.handleOf(s.sessionId);
            await bench.advance(const Duration(minutes: 5));
            final eventsBefore = await bench.allEvents();
            final steps = <SignOutStep>[];
            final result = await signOut(
              s.secret,
              handle,
              through: bench.signOuts(
                probe: (step) async {
                  steps.add(step);
                  await interfere(ana);
                },
              ),
            );
            expect(steps, [SignOutStep.beforePersonLock]);
            final row = await bench.sessionRow(s.sessionId);
            expect(row.lastUsed, benchStart, reason: 'no use recorded');
            final added = (await bench.allEvents()).skip(eventsBefore.length);
            switch (name) {
              case 'admin':
                expect(result, _answered(SignOutAnswer.notSignedIn));
                expect(row.reason, 'admin');
                expect(added, [('session_ended', 'admin')]);
              case 'flagged key reset' || 'origin-only reset':
                expect(result, isA<SignOutUnavailable>());
                expect(row.reason, 'reset');
                expect(added.map((e) => e.$1), ['reset']);
              case 'plain reset':
                expect(result, _answered(SignOutAnswer.notSignedIn));
                expect(row.reason, 'reset');
                expect(added.map((e) => e.$1), ['reset']);
              case _:
                expect(result, _answered(SignOutAnswer.signedOut));
                expect(row.reason, 'signed out');
                expect(added, [('session_ended', 'signed out')]);
            }
          });
        }
      });

      test('SI19 signing out without a session', () async {
        final s = await bench.signIn(ana, _ana);
        final handle = await bench.handleOf(s.sessionId);
        final events = await bench.allEvents();
        expect(
          await signOut(null, handle),
          _answered(SignOutAnswer.notSignedIn),
        );
        expect(
          await signOut('cs1.not-a-secret', handle),
          _answered(SignOutAnswer.notSignedIn),
        );
        expect(await bench.allEvents(), events);
        expect(await sessionState(s.sessionId), 'live');
        await bench.transact()<List<int>>(
          (tx) => endSessions(
            tx,
            personId: ana,
            reason: 'admin',
            actor: 'person:999',
          ),
        );
        final ended = await bench.allEvents();
        expect(
          await signOut(s.secret, handle),
          _answered(SignOutAnswer.notSignedIn),
        );
        expect(await bench.allEvents(), ended);
        expect((await bench.sessionRow(s.sessionId)).reason, 'admin');
      });

      for (final bFirst in [true, false]) {
        test('SI19b sign-out and sign-in replies cross '
            '(${bFirst ? "B's reply first" : "A's reply first"})', () async {
          final ben = await bench.person(_ben);
          final s = await bench.signIn(ana, _ana);
          final sHandle = await bench.handleOf(s.sessionId);
          await bench.seedCode(ben, '424242');
          // Tab A signs out S while tab B signs in as Ben, at once.
          final (out, entry) = await (
            signOut(s.secret, sHandle),
            bench.service().enterCode(_ben, '424242'),
          ).wait;
          expect(out, _answered(SignOutAnswer.signedOut));
          final t = entry as EntrySignedIn;
          // The browser applies the replies in the test's order: one
          // cookie name, so the last reply wins.
          final replies = bFirst ? [t.secret, null] : [null, t.secret];
          String? jar = s.secret;
          for (final reply in replies) {
            jar = reply;
          }
          expect(await sessionState(s.sessionId), 'ended:signed out');
          final tId =
              (await bench.session.db.unsafeQuery(
                    'SELECT id FROM person_session WHERE "personId" = @id',
                    parameters: QueryParameters.named({'id': ben}),
                  )).single[0]!
                  as int;
          expect(await sessionState(tId), 'live');
          if (bFirst) {
            expect(jar, isNull, reason: "the browser lost T's cookie");
          } else {
            final outcome = await bench.call(bench.lookup(), jar);
            expect(
              outcome,
              isA<Proceed>().having(
                (p) => (p.caller as PersonCaller).personId,
                'person',
                ben,
              ),
            );
          }
        });
      }

      test('SI19c a remembered sign-out fails again', () async {
        final s = await bench.signIn(ana, _ana);
        final handle = await bench.handleOf(s.sessionId);
        // The server is unreachable: the send fails before any answer.
        final unreachable = bench.signOuts(
          transact: <T>(body) async =>
              TxRolledBack<T>(StateError('connection refused')),
        );
        expect(
          await signOut(s.secret, handle, through: unreachable),
          isA<SignOutUnavailable>(),
        );
        expect(await sessionState(s.sessionId), 'live');
        // The next load's send carries no cookie of this installation.
        expect(
          await signOut(null, handle),
          _answered(SignOutAnswer.notSignedIn),
        );
        expect(
          await sessionState(s.sessionId),
          'live',
          reason: 'notSignedIn is no proof that an earlier send ended S',
        );
      });

      test(
        'SI19e a stale sign-out does not extend the new session',
        () async {
          final ben = await bench.person(_ben);
          final s = await bench.signIn(ana, _ana);
          final sHandle = await bench.handleOf(s.sessionId);
          final t = await bench.signIn(ben, _ben);
          await bench.advance(const Duration(minutes: 10));
          final before = await bench.sessionRow(t.sessionId);
          expect(
            await signOut(t.secret, sHandle),
            _answered(SignOutAnswer.sessionChanged),
          );
          final after = await bench.sessionRow(t.sessionId);
          expect(after.ended, isNull);
          expect(after.lastUsed, before.lastUsed);
        },
      );

      for (final commits in [true, false]) {
        test('SI19h a sign-out races a touch at the idle deadline '
            '(the touch ${commits ? 'commits' : 'rolls back'})', () async {
          final s = await bench.signIn(ana, _ana);
          final handle = await bench.handleOf(s.sessionId);
          await bench.advance(_idle - const Duration(seconds: 1));
          final touchedAt = bench.now;
          final updated = Completer<void>();
          final finish = Completer<void>();
          final touch = bench.transact()<bool>((tx) async {
            await touchSession(tx, s.sessionId);
            updated.complete();
            await finish.future;
            if (!commits) throw StateError('test rollback');
            return true;
          });
          await updated.future;
          await bench.advance(const Duration(seconds: 2));
          final result = await signOut(
            s.secret,
            handle,
            through: bench.signOuts(
              probe: (_) async {
                // The sign-out has read the session; the touch settles
                // while it waits for its locks.
                finish.complete();
                await touch;
              },
            ),
          );
          final row = await bench.sessionRow(s.sessionId);
          final events = await bench.events(s.sessionId);
          if (commits) {
            expect(result, _answered(SignOutAnswer.signedOut));
            expect(row.reason, 'signed out');
            expect(row.lastUsed, touchedAt);
            expect(events.map((e) => (e.kind, e.detail)).last, (
              'session_ended',
              'signed out',
            ));
            expect(await bench.call(bench.lookup(), s.secret), _signedOut);
          } else {
            expect(result, _answered(SignOutAnswer.notSignedIn));
            expect(row.reason, 'expired');
            expect(row.ended, benchStart.add(_idle));
          }
          expect(
            events.where((e) => e.kind == 'session_ended'),
            hasLength(1),
          );
        });
      }

      test('SI19h a sign-out races a touch at the idle deadline '
          '(the touch holds the row past the lock cutoff)', () async {
        final s = await bench.signIn(ana, _ana);
        final handle = await bench.handleOf(s.sessionId);
        await bench.advance(_idle - const Duration(seconds: 1));
        final release = await _heldTouch(bench, s.sessionId, commits: false);
        var released = false;
        addTearDown(() async {
          if (!released) await release();
        });
        await bench.advance(const Duration(seconds: 2));
        final before = await bench.sessionRow(s.sessionId);
        final events = await bench.events(s.sessionId);
        final result = await signOut(
          s.secret,
          handle,
          through: bench.signOuts(transact: await bench.placesTransact()),
        );
        expect(result, isA<SignOutUnavailable>());
        released = true;
        await release();
        expect(await bench.sessionRow(s.sessionId), before);
        expect(await bench.events(s.sessionId), events);
      });

      for (final holder in ['touch commits', 'touch rolls back', 'raise']) {
        test('SI19i a stream check reads a session as expired '
            '($holder)', () async {
          final s = await bench.signIn(ana, _ana);
          await bench.advance(_idle - const Duration(seconds: 1));
          final touchedAt = bench.now;
          // Fresh sessions of another person make batches of 1,000 and 500.
          final ben = await bench.person(_ben, state: 'active');
          final others = await bench.seedSessions(ben, 1499);
          final time = FakeWatchTime();
          final w = SessionWatch(
            store: SqlStreamCheckStore(bench.transact(), origin: benchOrigin),
            rules: tableRule,
            time: time,
          );
          final stream = openStream(w, ana, s.sessionId);
          final rest = [for (final id in others) openStream(w, ben, id)];
          final release = holder == 'raise'
              ? await bench.hold((other, tx) async {
                  await other.db.unsafeQuery(
                    'SELECT 1 FROM person WHERE id = $ana FOR UPDATE',
                    transaction: tx,
                  );
                  await other.db.unsafeQuery(
                    'SELECT 1 FROM person_session WHERE "personId" = $ana '
                    'ORDER BY id FOR UPDATE',
                    transaction: tx,
                  );
                  await other.db.unsafeExecute(
                    "UPDATE person SET \"role\" = 'operator' WHERE id = $ana",
                    transaction: tx,
                  );
                })
              : await _heldTouch(
                  bench,
                  s.sessionId,
                  commits: holder == 'touch commits',
                );
          var released = false;
          addTearDown(() async {
            if (!released) await release();
          });
          await bench.advance(const Duration(seconds: 2));
          time.advanceTo(const Duration(seconds: 10));
          // The lock-free check finishes while the row is held.
          await w.tick();
          expect(stream.refused(AccessRefusedReason.signedOut), isTrue);
          expect([for (final o in rest) o.error].nonNulls, isEmpty);
          expect(await sessionState(s.sessionId), 'live');
          expect(
            (await bench.events(s.sessionId)).where(
              (e) => e.kind == 'session_ended',
            ),
            isEmpty,
          );
          released = true;
          await release();

          final whoAmI = await bench.call(
            bench.lookup(),
            s.secret,
            method: 'me.whoAmI',
          );
          final row = await bench.sessionRow(s.sessionId);
          final ended = (await bench.events(
            s.sessionId,
          )).where((e) => e.kind == 'session_ended');
          if (holder == 'touch commits') {
            expect(whoAmI, isA<Proceed>());
            expect(row.ended, isNull);
            expect(row.lastUsed, touchedAt);
            expect(ended, isEmpty);
          } else {
            expect(whoAmI, _signedOut);
            expect(row.reason, 'expired');
            expect(row.ended, benchStart.add(_idle));
            expect(ended, hasLength(1));
          }
        });
      }

      test('SI19i a stream check reads a session as expired '
          '(the holder stays past the lookup\'s lock cutoff)', () async {
        final s = await bench.signIn(ana, _ana);
        await bench.advance(_idle - const Duration(seconds: 1));
        final time = FakeWatchTime();
        final w = SessionWatch(
          store: SqlStreamCheckStore(bench.transact(), origin: benchOrigin),
          rules: tableRule,
          time: time,
        );
        final stream = openStream(w, ana, s.sessionId);
        final release = await _heldTouch(bench, s.sessionId, commits: false);
        var released = false;
        addTearDown(() async {
          if (!released) await release();
        });
        await bench.advance(const Duration(seconds: 2));
        time.advanceTo(const Duration(seconds: 10));
        await w.tick();
        expect(stream.refused(AccessRefusedReason.signedOut), isTrue);
        final before = await bench.sessionRow(s.sessionId);
        final events = await bench.events(s.sessionId);
        final whoAmI = await bench.call(
          bench.lookup(transact: await bench.placesTransact()),
          s.secret,
          method: 'me.whoAmI',
        );
        expect(
          whoAmI,
          isA<Refusal>().having(
            (r) => r.answer,
            'answer',
            AccessAnswer.unavailable,
          ),
        );
        released = true;
        await release();
        expect(await bench.sessionRow(s.sessionId), before);
        expect(await bench.events(s.sessionId), events);
      });

      test('SI19f a sign-out finds its session expired', () async {
        final s = await bench.signIn(ana, _ana);
        final handle = await bench.handleOf(s.sessionId);
        await bench.advance(_idle + const Duration(hours: 1));
        expect(
          await signOut(s.secret, handle),
          _answered(SignOutAnswer.notSignedIn),
        );
        final row = await bench.sessionRow(s.sessionId);
        expect(row.reason, 'expired');
        expect(row.ended, benchStart.add(_idle));
        expect(
          (await bench.events(s.sessionId)).map((e) => (e.kind, e.detail)),
          [('sign_in', null), ('session_ended', 'expired')],
        );
      });

      test(
        'SI19d a restore cannot make an old handle name a new session',
        () async {
          final remembered = await bench.signIn(ana, _ana);
          final oldHandle = await bench.handleOf(remembered.sessionId);
          // Restored from a backup older than the session, then reset;
          // the next session gets the remembered session's integer id.
          await bench.session.db.unsafeSimpleExecute('''
            DELETE FROM person_session WHERE id = ${remembered.sessionId};
            SELECT setval(pg_get_serial_sequence('person_session', 'id'),
              ${remembered.sessionId}, false);
          ''');
          final fresh = await bench.signIn(ana, _ana);
          expect(fresh.sessionId, remembered.sessionId);
          expect(
            await signOut(fresh.secret, oldHandle),
            _answered(SignOutAnswer.sessionChanged),
          );
          expect(
            await bench.call(
              bench.lookup(),
              fresh.secret,
              method: 'alertConsole.wakeUps',
              sessionHeader: oldHandle,
            ),
            isA<Refusal>()
                .having((r) => r.answer, 'answer', AccessAnswer.unauthorized)
                .having((r) => r.reason, 'reason', 'session_changed'),
          );
          expect(await sessionState(fresh.sessionId), 'live');
        },
      );

      test('SI19j a sign-out reaches a process on the old secret', () async {
        final newKeys = AccessKeys.fromSecret(_otherSecret, benchOrigin);
        await _reset(
          bench,
          newKeys,
          const ResetFlags(newServiceSecret: true),
        );
        // The person signs in through process B, on the new secret.
        final t = await bench.signIn(
          ana,
          _ana,
          through: bench.service(keys: newKeys),
        );
        final handle = await bench.handleOf(t.sessionId);
        final mismatches = <bool>[];
        final processA = bench.signOuts(
          onMismatch: ({required origin, recorded}) => mismatches.add(origin),
        );
        final events = await bench.allEvents();
        expect(
          await signOut(t.secret, handle, through: processA),
          isA<SignOutUnavailable>(),
        );
        expect(mismatches, [false]);
        expect(await sessionState(t.sessionId), 'live');
        expect(await bench.allEvents(), events);
        // The control: process B answers at once.
        expect(
          await signOut(
            t.secret,
            handle,
            through: bench.signOuts(keys: newKeys),
          ),
          _answered(SignOutAnswer.signedOut),
        );
      });

      test('another installation id answers otherInstallation', () async {
        final s = await bench.signIn(ana, _ana);
        final handle = await bench.handleOf(s.sessionId);
        expect(
          await signOut(s.secret, handle, expectedInstallation: 'f' * 32),
          _answered(SignOutAnswer.otherInstallation),
        );
        expect(await sessionState(s.sessionId), 'live');
      });

      test('SI19k a plain and a flagged reset keep the installation id, '
          'read on an independent connection', () async {
        final installation = await bench.installationId();
        expect(installation, matches(RegExp(r'^[0-9a-f]{32}$')));
        await _reset(bench, benchKeys, const ResetFlags());
        expect(await bench.installationId(), installation);
        await _reset(
          bench,
          AccessKeys.fromSecret(_otherSecret, 'http://localhost:9'),
          const ResetFlags(newServiceSecret: true, newConsoleOrigin: true),
        );
        expect(await bench.installationId(), installation);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}

Future<void> _reset(
  SignInBench bench,
  AccessKeys keys,
  ResetFlags flags,
) async {
  final result = await bench.transact()<ResetOutcome>(
    (tx) async => (await resetAccess(tx, keys, flags)).$1,
  );
  expect(
    result,
    isA<TxCommitted<ResetOutcome>>().having(
      (r) => r.value,
      'value',
      isA<ResetDone>(),
    ),
  );
}
