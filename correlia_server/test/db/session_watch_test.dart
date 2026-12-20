import 'dart:async';

import 'package:correlia_server/src/access/access.dart';
import 'package:correlia_server/src/access/first_admin_setup.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';
import '../support/stream_watch_bench.dart';

const _ana = 'ana@example.org';
const _admin = 'admin@example.org';

/// A key store whose reads can be made to fail.
final class _FlakyKeys implements KeyStore {
  _FlakyKeys(this.inner);

  final KeyStore inner;
  var fail = false;

  @override
  Future<TxResult<KeyRead>> read(Duration limit) async => fail
      ? TxRolledBack<KeyRead>(StateError('key check read failed'))
      : inner.read(limit);

  @override
  Future<(TxResult<GuardedSetup>, TokenWrite?)> setup(
    SetupMemory memory,
    Duration Function() elapsed,
  ) => inner.setup(memory, elapsed);
}

void main() {
  withServerpod(
    'session watch',
    (builder, _) {
      late SignInBench bench;
      late int ana;
      late FakeWatchTime time;
      late ScriptedCheckStore store;

      /// A fresh process clock reading [start] and a store on it.
      void clockAt(Duration start) {
        time = FakeWatchTime(start);
        store = ScriptedCheckStore(
          SqlStreamCheckStore(bench.transact(), origin: benchOrigin),
          time,
        );
      }

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        await bench.person(_admin, state: 'active', role: 'admin');
        ana = await bench.person(_ana, state: 'active', role: 'viewer');
        clockAt(Duration.zero);
      });

      SessionWatch watch({
        Future<void> Function()? keyCheck,
        Duration? Function()? keyValidUntil,
        AccessCheck check = const RuleAccessCheck(),
      }) => SessionWatch(
        store: store,
        rules: tableRule,
        time: time,
        check: check,
        keyCheck: keyCheck,
        keyValidUntil: keyValidUntil,
      );

      Future<void> tickAt(SessionWatch w, num seconds) async {
        time.advanceTo(secs(seconds));
        await w.tick();
      }

      /// A key watch on the bench clock over a store that can fail.
      Future<(KeyWatch, _FlakyKeys)> keyWatch() async {
        final keys = _FlakyKeys(SqlKeyStore(benchKeys, bench.transact()));
        final key = KeyWatch(
          keys: benchKeys,
          store: keys,
          log: bench.lines.add,
          announce: (_) {},
          clock: time.now,
          periodic: false,
        );
        await key.start();
        expect(key.ready, isTrue);
        addTearDown(key.stop);
        return (key, keys);
      }

      test('MA7 a stream outlives its session', () async {
        final s = await bench.signIn(ana, _ana);
        final w = watch();
        final open = openStream(w, ana, s.sessionId);
        time.advanceTo(secs(2));
        open.source.add(1);
        await bench.endSessionElsewhere(ana, s.sessionId);
        final signedOutAt = secs(3);
        time.advanceTo(signedOutAt);
        // No check has seen the sign-out yet.
        open.source.add(2);
        await tickAt(w, 10);
        open.source.add(3);
        expect(open.events, [1, 2]);
        expect(open.refused(AccessRefusedReason.signedOut), isTrue);
        expect(open.endedAt! - signedOutAt, lessThanOrEqualTo(secs(30)));
        expect(w.openStreams, 0);
      });

      test('a re-read is judged by the same check as calls', () async {
        final s = await bench.signIn(ana, _ana);
        var mode = TestCheckMode.rules;
        final w = watch(check: SwitchedAccessCheck(() => mode));
        final open = openStream(w, ana, s.sessionId);
        await tickAt(w, 10);
        open.source.add(1);
        await pumpEventQueue();
        expect(open.events, [1]);
        mode = TestCheckMode.refuse;
        await tickAt(w, 20);
        open.source.add(2);
        await pumpEventQueue();
        expect(open.events, [1]);
        expect(open.refused(AccessRefusedReason.forbidden), isTrue);
        expect(w.openStreams, 0);
      });

      group('MA7b checks fail', () {
        test('every stream check fails', () async {
          final s = await bench.signIn(ana, _ana);
          final w = watch();
          final open = openStream(w, ana, s.sessionId);
          store.failReads = true;
          await tickAt(w, 10);
          time.advanceTo(secs(19.999));
          open.source.add(1);
          time.advanceTo(secs(20));
          open.source.add(2);
          await w.tick();
          time.advanceTo(secs(24.999));
          expect(open.error, isNull);
          time.advanceTo(secs(25));
          expect(open.events, [1]);
          expect(open.unavailable(AccessUnavailableReason.busy), isTrue);
          expect(open.endedAt, secs(25));
        });

        test('every key-check read fails', () async {
          final (key, keys) = await keyWatch();
          final s = await bench.signIn(ana, _ana);
          final w = watch(
            keyCheck: key.tickRead,
            keyValidUntil: () => key.validUntil,
          );
          final open = openStream(w, ana, s.sessionId);
          keys.fail = true;
          await tickAt(w, 10);
          expect(store.readsOf(s.sessionId), hasLength(1));
          time.advanceTo(secs(19.999));
          open.source.add(1);
          time.advanceTo(secs(20));
          open.source.add(2);
          expect(open.events, [1]);
          expect(open.unavailable(AccessUnavailableReason.starting), isTrue);
          expect(open.endedAt, secs(20));
        });

        test('stream checks and key-check reads fail together', () async {
          final (key, keys) = await keyWatch();
          final s = await bench.signIn(ana, _ana);
          final w = watch(
            keyCheck: key.tickRead,
            keyValidUntil: () => key.validUntil,
          );
          final open = openStream(w, ana, s.sessionId);
          keys.fail = true;
          store.failReads = true;
          await tickAt(w, 10);
          time.advanceTo(secs(25));
          expect(open.unavailable(AccessUnavailableReason.starting), isTrue);
          expect(open.endedAt, secs(20));
        });
      });

      test('MA7f unequal batches do not stop a healthy stream', () async {
        final ids = await bench.seedSessions(ana, 2001);
        var keyTakes = Duration.zero;
        final w = watch(keyCheck: () async => time.advance(keyTakes));
        final opens = {
          for (final id in ids.sublist(1)) id: openStream(w, ana, id),
        };
        // The last session of the first batch.
        final moved = ids[1000];
        await tickAt(w, 10);
        expect([for (final read in store.reads) read.ids.length], [1000, 1000]);
        expect(store.reads.first.ids.last, moved);
        opens[moved]!.source.add(1);

        // One stream of the second batch closes and a lower session opens
        // one, so the session moves to the second batch.
        await opens.remove(ids.last)!.subscription.cancel();
        time.advanceTo(secs(15));
        opens[ids.first] = openStream(w, ana, ids.first);
        keyTakes = full(const Duration(seconds: 2));
        store.readTakes = (batch) => batch.first == ids.first
            ? full(const Duration(seconds: 2))
            : Duration.zero;
        time.advanceTo(secs(19.9));
        opens[moved]!.source.add(2);
        await tickAt(w, 20);
        expect(store.reads[3].ids.first, moved);
        final starts = [
          for (final read in store.readsOf(moved)) read.started,
        ];
        expect(starts, hasLength(2));
        expect(starts[1] - starts[0], lessThanOrEqualTo(secs(14.25)));

        opens[moved]!.source.add(3);
        await tickAt(w, 30);
        opens[moved]!.source.add(4);
        expect(opens[moved]!.events, [1, 2, 3, 4]);
        expect([
          for (final open in opens.values)
            if (open.error != null) open.sessionId,
        ], isEmpty);
      });

      group(
        'MA7g a stream registers just after a tick picked its sessions',
        () {
          /// 1,499 streams opened before time 0, the new session's one
          /// opened at time 0 and registered at [registered]; wake-ups at
          /// 20.5 s and 22 s.
          Future<({OpenStream fresh, BatchRead first, List<OpenStream> all})>
          run({
            required num registered,
            required Duration freshRead,
          }) async {
            clockAt(secs(-4));
            final ids = await bench.seedSessions(ana, 1500);
            final freshId = ids.last;
            var keyTakes = Duration.zero;
            final w = watch(keyCheck: () async => time.advance(keyTakes));
            final all = [
              for (final id in ids.sublist(0, 1499)) openStream(w, ana, id),
            ];
            OpenStream? fresh;
            void register() {
              time.advanceTo(secs(registered));
              fresh = openStream(w, ana, freshId, openedAt: Duration.zero);
              all.add(fresh!);
              time
                ..at(secs(20.5), () => fresh!.source.add(1))
                ..at(secs(22), () => fresh!.source.add(2));
            }

            void slowTicks() {
              keyTakes = full(const Duration(seconds: 2));
              store
                ..allDue = true
                ..touchTakes = ((_) => full(const Duration(milliseconds: 250)))
                ..readTakes = ((batch) => batch.contains(freshId)
                    ? freshRead
                    : full(const Duration(seconds: 2)));
            }

            if (registered > 4.99) {
              await tickAt(w, 4.99);
              expect(
                [for (final read in store.reads) read.ids.length],
                [
                  1000,
                  499,
                ],
              );
              register();
              slowTicks();
              await tickAt(w, 14.99);
            } else {
              register();
              slowTicks();
              await tickAt(w, 4.99);
            }
            time.advanceTo(secs(23));
            return (
              fresh: fresh!,
              first: store.readsOf(freshId).first,
              all: all,
            );
          }

          test('the read withholds a wake-up', () async {
            final (:fresh, :first, :all) = await run(
              registered: 5,
              freshRead: secs(1.5),
            );
            expect(first.started, lessThanOrEqualTo(secs(19.25)));
            expect(first.ended, lessThanOrEqualTo(secs(21.25)));
            expect(first.ended, greaterThan(secs(20.5)));
            // The opening verdict's age counts from time 0, so the 20.5 s
            // wake-up is withheld and never sent later.
            expect(fresh.events, [2]);
            expect([for (final o in all) o.error].nonNulls, isEmpty);
          });

          test('the control run sends both', () async {
            final (:fresh, :first, :all) = await run(
              registered: 5,
              freshRead: secs(0.1),
            );
            expect(first.started, lessThanOrEqualTo(secs(19.25)));
            expect(first.ended, lessThanOrEqualTo(secs(19.35)));
            expect(fresh.events, [1, 2]);
            expect([for (final o in all) o.error].nonNulls, isEmpty);
          });

          test('an early registration joins the 4.99 s tick', () async {
            final (:fresh, :first, :all) = await run(
              registered: 1.5,
              freshRead: secs(0.1),
            );
            expect(first.started, lessThanOrEqualTo(secs(9.24)));
            expect(first.ended, lessThanOrEqualTo(secs(9.34)));
            expect(fresh.events, [1, 2]);
            expect([for (final o in all) o.error].nonNulls, isEmpty);
          });
        },
      );

      test('MA7c a slow check does not undo a newer one', () async {
        final s = await bench.signIn(ana, _ana);
        final w = watch();
        final open = openStream(w, ana, s.sessionId);
        final read = store.holdNext();
        time.advanceTo(secs(10));
        final slow = w.tick();
        // The older check has read the session as live.
        await read;
        await bench.endSessionElsewhere(ana, s.sessionId);
        time.advanceTo(secs(11));
        await w.recheck();
        expect(open.refused(AccessRefusedReason.signedOut), isTrue);
        store.release();
        await slow;
        expect(open.refused(AccessRefusedReason.signedOut), isTrue);
        expect(open.done, isTrue);
        expect(w.openStreams, 0);
      });

      test('MA7d a paused stream across a revocation', () async {
        final s = await bench.signIn(ana, _ana);
        final w = watch();
        final open = openStream(w, ana, s.sessionId);
        await tickAt(w, 10);
        open.subscription.pause();
        time.advanceTo(secs(12));
        open.source.add(1);
        // The admin removes the viewer, which ends the session.
        await bench.session.db.unsafeExecute(
          "UPDATE person SET \"state\" = 'removed' WHERE id = @id",
          parameters: QueryParameters.named({'id': ana}),
        );
        await bench.endSessionElsewhere(ana, s.sessionId, reason: 'removed');
        store.failReads = true;
        await tickAt(w, 20);
        await tickAt(w, 30);
        time.advanceTo(secs(31));
        open.subscription.resume();
        await pumpEventQueue();
        expect(open.events, isEmpty);
        expect(open.error, isNull);
        store.failReads = false;
        await tickAt(w, 32);
        await pumpEventQueue();
        expect(open.events, isEmpty);
        expect(open.refused(AccessRefusedReason.signedOut), isTrue);
      });

      test('MA7e checks starved of connections', () async {
        final s = await bench.signIn(ana, _ana);
        final w = watch();
        final open = openStream(w, ana, s.sessionId);
        store.hangReads = true;
        time.advanceTo(secs(10));
        var failed = false;
        final first = w.tick().whenComplete(() => failed = true);
        time.advance(secs(1.999));
        await pumpEventQueue();
        expect(failed, isFalse);
        time.advance(secs(0.001));
        await first;
        expect(time.now(), secs(12));
        time.advanceTo(secs(19.999));
        open.source.add(1);
        time.advanceTo(secs(20));
        open.source.add(2);
        final second = w.tick();
        time.advance(secs(2));
        await second;
        time.advanceTo(secs(24.999));
        expect(open.error, isNull);
        time.advanceTo(secs(25));
        expect(open.events, [1]);
        expect(open.unavailable(AccessUnavailableReason.busy), isTrue);
      });

      test('MA8 opening without a session', () async {
        final w = watch();
        final outcome = await bench.call(
          bench.lookup(),
          null,
          method: wakeUpMethod,
        );
        expect(
          outcome,
          isA<Refusal>().having(
            (r) => r.answer,
            'answer',
            AccessAnswer.unauthorized,
          ),
        );
        expect(w.openStreams, 0);
      });

      test('a batch read that finds another console origin', () async {
        final s = await bench.signIn(ana, _ana);
        String? seen;
        final w = SessionWatch(
          store: ScriptedCheckStore(
            SqlStreamCheckStore(
              bench.transact(),
              origin: 'http://localhost:9099',
            ),
            time,
          ),
          rules: tableRule,
          time: time,
          onOriginMismatch: (recorded) => seen = recorded,
        );
        final open = openStream(w, ana, s.sessionId);
        await tickAt(w, 10);
        expect(open.unavailable(AccessUnavailableReason.starting), isTrue);
        expect(seen, benchOrigin);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
