import 'package:correlia_server/src/access/session_watch.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/sign_in_bench.dart';
import '../support/stream_watch_bench.dart';

const _ana = 'ana@example.org';

void main() {
  withServerpod(
    'stream limits',
    (builder, _) {
      late SignInBench bench;
      late int ana;
      late FakeWatchTime time;
      late ScriptedCheckStore store;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        ana = await bench.person(_ana, state: 'active', role: 'viewer');
        time = FakeWatchTime();
        store = ScriptedCheckStore(
          SqlStreamCheckStore(bench.transact(), origin: benchOrigin),
          time,
        );
      });

      SessionWatch process({int limit = defaultStreamLimit}) => SessionWatch(
        store: store,
        rules: tableRule,
        time: time,
        limit: limit,
      );

      test('MA8b too many streams for one session', () async {
        final [session] = await bench.seedSessions(ana, 1);
        final w = process();
        final eight = [
          for (var i = 0; i < 8; i++) openStream(w, ana, session),
        ];
        expect(w.take(session), isNull);
        expect(w.openStreams, 8);
        for (final open in eight) {
          open.source.add(1);
        }
        expect([for (final open in eight) open.events], everyElement([1]));
        expect([for (final open in eight) open.error].nonNulls, isEmpty);

        await eight.first.subscription.cancel();
        expect(w.openStreams, 7);
        final again = openStream(w, ana, session);
        again.source.add(2);
        expect(again.events, [2]);
        expect(w.openStreams, 8);
      });

      test('MA8c too many streams in a process', () async {
        expect(
          streamLimitFor(testHooks: false, environment: const {}),
          defaultStreamLimit,
        );
        expect(defaultStreamLimit, 2000);
        // Outside test mode the hook is not a setting.
        expect(
          streamLimitFor(
            testHooks: false,
            environment: const {streamLimitHook: '3'},
          ),
          2000,
        );
        final limit = streamLimitFor(
          testHooks: true,
          environment: const {streamLimitHook: '3'},
        );
        expect(limit, 3);
        expect(process().limit, 2000);

        final sessions = await bench.seedSessions(ana, 4);
        final small = process(limit: limit);
        for (final session in sessions.take(3)) {
          openStream(small, ana, session);
        }
        expect(small.take(sessions[3]), isNull);
        expect(small.openStreams, 3);
        final other = process(limit: limit);
        final open = openStream(other, ana, sessions[3]);
        open.source.add(1);
        expect(open.events, [1]);
      });

      test('MA8d two streams race for the last place', () async {
        final sessions = await bench.seedSessions(ana, 5);
        final w = process(limit: 3);
        final held = [
          for (final session in sessions.take(2)) openStream(w, ana, session),
        ];
        final race = await Future.wait([
          Future(() => w.take(sessions[2])),
          Future(() => w.take(sessions[3])),
        ]);
        expect(race.nonNulls, hasLength(1));
        race.nonNulls.single.release();
        final third = openStream(w, ana, sessions[2]);
        expect(w.openStreams, 3);

        // The client cancels while a check that refuses the stream is in
        // flight, and the check then closes it.
        await bench.endSessionElsewhere(ana, sessions[2]);
        final read = store.holdNext();
        final check = w.recheck();
        await read;
        final cancelled = third.subscription.cancel();
        store.release();
        await check;
        await cancelled;
        expect(w.openStreams, 2);

        // The client cancels from inside the check's own closing.
        final fourth = openStream(w, ana, sessions[4]);
        fourth.subscription.onError((Object _) => fourth.subscription.cancel());
        await bench.endSessionElsewhere(ana, sessions[4]);
        await w.recheck();
        await pumpEventQueue();
        expect(w.openStreams, 2);

        final last = openStream(w, ana, sessions[3]);
        last.source.add(1);
        expect(last.events, [1]);
        expect(w.openStreams, 3);
        expect(w.take(sessions[0]), isNull);
        expect([for (final open in held) open.error].nonNulls, isEmpty);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
