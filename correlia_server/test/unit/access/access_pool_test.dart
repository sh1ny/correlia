import 'dart:convert';
import 'dart:typed_data';

import 'package:correlia_server/src/access/access_pool.dart';
import 'package:test/test.dart';

Duration _ms(int ms) => Duration(milliseconds: ms);

/// A process clock and timers the test moves by hand.
final class _Clock {
  Duration now = Duration.zero;
  final _timers = <(Duration, void Function(), _Handle)>[];

  Duration call() => now;

  PlaceTimer timer(Duration delay, void Function() fire) {
    final handle = _Handle();
    _timers.add((now + delay, fire, handle));
    return handle;
  }

  void advance(Duration by) {
    now += by;
    for (final (at, fire, handle) in _timers.toList()) {
      if (at <= now && !handle.cancelled) {
        handle.cancelled = true;
        fire();
      }
    }
  }
}

final class _Handle implements PlaceTimer {
  bool cancelled = false;

  @override
  void cancel() => cancelled = true;
}

void main() {
  group('batch limits (D28)', () {
    test('the second batch of the MA20f example', () {
      // 4.0 s left, the production idle limit of 0.5 s already in force.
      final limits = batchLimits(_ms(4000), idleInForce: _ms(500))!;
      expect(limits.idle, _ms(500));
      expect(limits.statement, _ms(2500));
      expect(limits.lock, _ms(2499));
    });

    test('a first batch has no idle limit in force', () {
      final limits = batchLimits(_ms(5000))!;
      expect(limits.idle, _ms(500));
      expect(limits.statement, _ms(4000));
      expect(limits.lock, _ms(3999));
    });

    test('a short remainder gives a fifth to the idle limit', () {
      final limits = batchLimits(_ms(1000))!;
      expect(limits.idle, _ms(200));
      expect(limits.statement, _ms(600));
      expect(limits.lock, _ms(599));
    });

    test('a smaller lock allowance wins', () {
      final limits = batchLimits(_ms(5000), lockAllowance: _ms(1200))!;
      expect(limits.lock, _ms(1200));
      expect(batchLimits(_ms(5000), lockAllowance: _ms(9000))!.lock, _ms(3999));
    });

    test('the boundary: the smallest remainder that gives every limit at '
        'least 1 ms, and under it none', () {
      // Limits are sent in whole milliseconds: R = 5 ms gives q 1, S 3,
      // lock 2.
      final at = batchLimits(_ms(5))!;
      expect(at.idle, _ms(1));
      expect(at.lock, _ms(2));
      expect(batchLimits(const Duration(microseconds: 4999)), isNull);
      // With an idle limit of 0.5 s in force: 837 ms leaves 1.2 ms of lock
      // limit, 836 ms only 0.6 ms.
      expect(batchLimits(_ms(837), idleInForce: _ms(500))!.lock, _ms(1));
      expect(batchLimits(_ms(836), idleInForce: _ms(500)), isNull);
      expect(batchLimits(Duration.zero), isNull);
      expect(batchLimits(_ms(-5)), isNull);
    });
  });

  group('inlined literals', () {
    test('every supported value', () {
      expect(
        inlineSql(
          'SELECT @n, @b, @i, @d, @s, @bytes, @ids, @texts, @at',
          {
            'n': null,
            'b': true,
            'i': -42,
            'd': 1.5,
            's': "it's",
            'bytes': Uint8List.fromList([0, 15, 255]),
            'ids': [3, 1],
            'texts': ['a', "b'c"],
            'at': DateTime.utc(2026, 12, 19, 10, 5, 6, 7),
          },
        ),
        "SELECT NULL, TRUE, (-42), 1.5, 'it''s', '\\x000fff'::bytea, "
        "ARRAY[3,1]::int8[], ARRAY['a','b''c']::text[], "
        "'2026-12-19T10:05:06.007'::timestamp",
      );
    });

    test('empty lists keep their type', () {
      expect(
        inlineSql('SELECT @a, @b', {'a': <int>[], 'b': <String>[]}),
        "SELECT '{}'::int8[], '{}'::text[]",
      );
    });

    test('names inside quotes, comments and casts are left alone', () {
      expect(
        inlineSql(
          "SELECT '@a', \"@a\", x::int, @a -- @a\n, @a",
          {'a': 1},
        ),
        "SELECT '@a', \"@a\", x::int, 1 -- @a\n, 1",
      );
    });

    test('a negative number cannot join a minus before it', () {
      expect(
        inlineSql('SELECT x-@n, x-@d, x-@z, x-@b, @ids', {
          'n': -5,
          'd': -0.5,
          'z': -0.0,
          'b': BigInt.from(-7),
          'ids': [-1, 2],
        }),
        'SELECT x-(-5), x-(-0.5), x-(-0.0), x-(-7), ARRAY[(-1),2]::int8[]',
      );
    });

    test('names inside block comments and dollar quotes are left alone', () {
      expect(
        inlineSql(
          r'SELECT @a /* @a */, $$ @a $$, $q$ @a $$ @a $q$, @a',
          {'a': 1},
        ),
        r'SELECT 1 /* @a */, $$ @a $$, $q$ @a $$ @a $q$, 1',
      );
    });

    test('a missing parameter or an unsupported value is refused', () {
      expect(() => inlineSql('SELECT @a', const {}), throwsArgumentError);
      expect(
        () => inlineSql('SELECT @a', {'a': Object()}),
        throwsArgumentError,
      );
      expect(
        () => inlineSql('SELECT @a', {'a': double.nan}),
        throwsArgumentError,
      );
    });

    test('a typed parameter casts its literal; a cast stays a cast', () {
      expect(
        inlineSql('SELECT @a:_uuid, @b:_bytea, @c:_int8, @d::uuid, @e:text', {
          'a': ['x', null],
          'b': [
            Uint8List.fromList([1]),
          ],
          'c': <int?>[],
          'd': 'y',
          'e': 'z',
        }),
        "SELECT (ARRAY['x',NULL])::uuid[], "
        "(ARRAY['\\x01'::bytea])::bytea[], ('{}')::int8[], 'y'::uuid, "
        "('z')::text",
      );
      expect(inlineSql('SELECT @a', {'a': BigInt.two}), 'SELECT 2');
    });
  });

  group('place queue', () {
    late _Clock clock;
    late PlaceQueue queue;

    setUp(() {
      clock = _Clock();
      queue = PlaceQueue(2, maxWaiting: 2, timer: clock.timer);
    });

    CallDeadline deadline([int ms = 1000]) => CallDeadline(clock.call, _ms(ms));

    test('free places are granted at once, then calls wait, and the one '
        'past the waiting limit is refused at once', () async {
      final a = await queue.take(deadline());
      final b = await queue.take(deadline());
      expect([a, b], everyElement(isA<PlaceGranted>()));
      final waiting = [queue.take(deadline()), queue.take(deadline())];
      expect(queue.waiting, 2);
      expect(await queue.take(deadline()), isA<PlaceBusy>());
      (a as PlaceGranted).place.release();
      expect(await waiting.first, isA<PlaceGranted>());
      expect(queue.waiting, 1);
      (b as PlaceGranted).place.release();
      expect(await waiting.last, isA<PlaceGranted>());
      expect(queue.waiting, 0);
    });

    test('a wait that reaches its deadline answers late and leaves the '
        'queue', () async {
      final held = await queue.take(deadline());
      await queue.take(deadline());
      final late = queue.take(deadline(300));
      clock.advance(_ms(300));
      expect(await late, isA<PlaceLate>());
      expect(queue.waiting, 0);
      (held as PlaceGranted).place.release();
      expect(queue.free, 1);
    });

    test('a place handed over after the deadline goes back unused', () async {
      final held = await queue.take(deadline()) as PlaceGranted;
      await queue.take(deadline());
      final d = deadline(300);
      final late = queue.take(d);
      // The clock passes the deadline before its timer runs.
      clock.now += _ms(301);
      held.place.release();
      expect(await late, isA<PlaceLate>());
      expect(queue.free, 1);
      expect(queue.lateReturns, 1);
    });

    test('a release happens once', () async {
      final held = await queue.take(deadline()) as PlaceGranted;
      held.place
        ..release()
        ..release();
      expect(queue.free, 2);
    });

    test('a call whose deadline has passed takes no place', () async {
      final d = deadline(10);
      clock.advance(_ms(10));
      expect(await queue.take(d), isA<PlaceLate>());
      expect(queue.free, 2);
    });
  });

  test('text arrays decode from their text form', () {
    expect(decodeText(1009, utf8.encode(r'{a,"b c","d\"e",NULL,""}')), [
      'a',
      'b c',
      'd"e',
      null,
      '',
    ]);
    expect(decodeText(1009, utf8.encode('{}')), <String?>[]);
    expect(decodeText(1000, utf8.encode('{t,f}')), [true, false]);
  });
}
