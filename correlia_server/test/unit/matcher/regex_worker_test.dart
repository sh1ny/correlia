import 'dart:isolate';

import 'package:correlia_server/src/matcher/matcher_regex_worker.dart';
import 'package:test/test.dart';

void _exitBeforeReady(SendPort owner) => Isolate.exit();

void main() {
  test(
    'required regex caches both answers only within the unspent row',
    () async {
      var calls = 0;
      var now = Duration.zero;
      final worker = MatcherRegexWorker(
        elapsed: () => now,
        arm: (delay, _) {
          if (delay <= const Duration(milliseconds: 20)) calls++;
          return () {};
        },
      );
      addTearDown(worker.close);
      var left = const Duration(seconds: 10);
      final row = worker.correlationRow(() => left);
      for (var n = 0; n < 2; n++) {
        expect(await row.matches('yes', 'yes'), isTrue);
        expect(await row.matches('yes', 'no'), isFalse);
      }
      expect(calls, 2);
      for (var i = 0; i < 4095; i++) {
        expect(await row.matches('yes', 'n$i'), isFalse);
      }
      expect(await row.matches('yes', 'yes'), isTrue);
      expect(calls, 4098);
      left = Duration.zero;
      await expectLater(
        row.matches('yes', 'yes'),
        throwsA(isA<MatcherRegexUnavailable>()),
      );
      left = const Duration(seconds: 10);
      await expectLater(
        row.matches('yes', 'yes'),
        throwsA(isA<MatcherRegexUnavailable>()),
      );
      expect(
        await worker.correlationRow(() => left).matches('yes', 'yes'),
        isTrue,
      );
      expect(calls, 4099);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'required regex spends one second cumulatively, including startup',
    () async {
      var time = Duration.zero;
      final worker = MatcherRegexWorker(
        elapsed: () => time,
        arm: (limit, _) {
          time += limit > const Duration(milliseconds: 20)
              ? const Duration(milliseconds: 100)
              : const Duration(milliseconds: 10);
          return () {};
        },
      );
      addTearDown(worker.close);
      final row = worker.correlationRow(() => const Duration(seconds: 10));
      for (var i = 0; i < 89; i++) {
        expect(await row.matches('item', 'item$i'), isTrue);
      }
      // A reply exactly at the deadline loses, even if the timer hasn't fired.
      await expectLater(
        row.matches('item', 'item89'),
        throwsA(isA<MatcherRegexUnavailable>()),
      );
      await expectLater(
        row.matches('item', 'item1'),
        throwsA(isA<MatcherRegexUnavailable>()),
      );
    },
  );
  test('pre-ready exit and row regex exhaustion', () async {
    final exiting = MatcherRegexWorker(
      entryPoint: _exitBeforeReady,
      arm: (_, _) => () {},
    );
    try {
      await expectLater(
        exiting.newRow(() => const Duration(minutes: 1)).matches('a', 'a'),
        throwsA(isA<MatcherRegexUnavailable>()),
      );
    } finally {
      exiting.close();
    }
    var elapsed = Duration.zero;
    final worker = MatcherRegexWorker(
      elapsed: () => elapsed,
      arm: (limit, _) {
        if (limit <= const Duration(milliseconds: 20)) {
          elapsed += const Duration(milliseconds: 10);
        }
        return () {};
      },
    );
    try {
      final row = worker.newRow(() => const Duration(minutes: 1));
      expect(await row.matches('a', 'a'), isTrue);
      elapsed += const Duration(seconds: 1);
      for (var i = 0; i < 8; i++) {
        expect(await row.matches('a', 'a'), isTrue);
      }
      await expectLater(
        row.matches('a', 'b'),
        throwsA(isA<MatcherRegexUnavailable>()),
      );
      expect(
        await worker.newRow(() => const Duration(minutes: 1)).matches('a', 'a'),
        isTrue,
      );
    } finally {
      worker.close();
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('late reply cannot beat an overdue timer', () async {
    var elapsed = Duration.zero;
    var arms = 0;
    final worker = MatcherRegexWorker(
      elapsed: () => elapsed,
      arm: (_, _) {
        if (++arms == 2) elapsed = const Duration(milliseconds: 20);
        return () {};
      },
    );
    addTearDown(worker.close);
    await expectLater(
      worker.newRow(() => const Duration(minutes: 1)).matches('a', 'a'),
      throwsA(
        isA<MatcherRegexUnavailable>().having(
          (e) => e.code,
          'code',
          'regex_timeout',
        ),
      ),
    );
    expect(
      await worker.newRow(() => const Duration(minutes: 1)).matches('a', 'a'),
      isTrue,
    );
  });
}
