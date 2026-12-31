import 'package:correlia_flutter/src/incident_fields.dart';
import 'package:correlia_flutter/src/incident_time.dart';
import 'package:flutter_test/flutter_test.dart';

import 'incident_console_fakes.dart';

const _pasted = '1893-03-01T12:00:00Z';

void main() {
  final now = DateTime.utc(2026, 12, 30, 14, 20);
  final newYork = clockOf(-300, {
    '2026-03-08T07:00:00Z': -240,
    '2026-11-01T06:00:00Z': -300,
  });
  // Half an hour back on 5 April 2026.
  final lordHowe = clockOf(660, {
    '2026-04-04T15:00:00Z': 630,
    '2026-10-03T15:30:00Z': 660,
  });
  // A whole day is missing.
  final apia = clockOf(-600, {'2011-12-30T10:00:00Z': 840});
  final lateGap = clockOf(0, {'2026-03-28T23:30:00Z': 60});
  // The browser reports old offsets without their seconds.
  ({DateTime wall, Duration offset}) old(DateTime utc) => (
    wall: utc.add(const Duration(minutes: 53, seconds: 28)),
    offset: const Duration(minutes: 53),
  );

  test('SG13 A text becomes the moments that it names', () {
    for (final (clock, text, moments, written) in [
      (berlin, '14:05', ['2026-12-30T13:05:00Z'], '2026-12-30 14:05'),
      (berlin, ' 9:05:07 ', ['2026-12-30T08:05:07Z'], '2026-12-30 09:05:07'),
      (berlin, '2026-12-30T14:05', ['2026-12-30T13:05:00Z'], null),
      (berlin, '2026-07-01 14:05', ['2026-07-01T12:05:00Z'], null),
      (
        berlin,
        '2026-12-30 14:05:00.123456789',
        ['2026-12-30T13:05:00.123456789Z'],
        '2026-12-30 14:05:00.123456789',
      ),
      (berlin, '2026-12-30 14:05:00.1', ['2026-12-30T13:05:00.100Z'], null),
      (berlin, '2024-02-29 00:00', ['2024-02-28T23:00:00Z'], null),
      (
        berlin,
        '2026-10-25 02:30',
        ['2026-10-25T00:30:00Z', '2026-10-25T01:30:00Z'],
        null,
      ),
      (berlin, '2026-10-25 03:00', ['2026-10-25T02:00:00Z'], null),
      (berlin, '2026-03-29 03:00', ['2026-03-29T01:00:00Z'], null),
      (
        newYork,
        '2026-11-01 01:30',
        ['2026-11-01T05:30:00Z', '2026-11-01T06:30:00Z'],
        null,
      ),
      (
        lordHowe,
        '2026-04-05 01:45',
        ['2026-04-04T14:45:00Z', '2026-04-04T15:15:00Z'],
        null,
      ),
      // A paste with an offset names one moment, whatever the clocks show.
      (
        berlin,
        '2026-03-29T02:30:00+01:00',
        ['2026-03-29T01:30:00Z'],
        '2026-03-29 03:30',
      ),
      (
        berlin,
        '2026-12-30T14:10:00+02:00',
        ['2026-12-30T12:10:00Z'],
        '2026-12-30 13:10',
      ),
      (
        berlin,
        '2026-10-25 01:30:00Z',
        ['2026-10-25T01:30:00Z'],
        '2026-10-25 02:30',
      ),
      (
        berlin,
        '9999-12-31T23:59:59Z',
        ['9999-12-31T23:59:59Z'],
        '9999-12-31T23:59:59Z',
      ),
    ]) {
      final times = LocalTimes(clock);
      final entry = times.read(text, now);
      expect(entry, isA<RealTime>(), reason: text);
      final found = (entry as RealTime).moments;
      expect([for (final moment in found) moment.utc], moments, reason: text);
      expect(entry.at, moments.length == 1 ? found.single : null);
      if (written != null) expect(times.write(found.first), written);
      for (final moment in found) {
        expect(
          times.twice(moment),
          written == '2026-10-25 02:30' || found.length > 1,
        );
        if (found.length > 1) {
          expect(
            (times.read(text, now, chosen: moment) as RealTime).at,
            moment,
          );
        }
      }
    }
    // The same moment has another wall time for a reader somewhere else.
    final shared = OpeningTime.parse('2026-12-30T13:10:00Z')!;
    expect(LocalTimes(berlin).write(shared), '2026-12-30 14:10');
    expect(LocalTimes(newYork).write(shared), '2026-12-30 08:10');
  });

  test('SG13 A time alone means today on the clock of the reader', () {
    final late = DateTime.utc(2026, 12, 30, 23, 30);
    expect(LocalTimes(berlin).dated('0:10', late), '2026-12-31 00:10');
    expect(LocalTimes(newYork).dated('0:10', late), '2026-12-30 00:10');
    expect(
      LocalTimes(berlin).dated('2026-01-02 00:10', late),
      '2026-01-02 00:10',
    );
  });

  test('SG13 A skipped time names the edges of the gap', () {
    for (final (clock, text, from, until) in [
      (berlin, '2026-03-29 02:30', '2026-03-29T02:00', '2026-03-29T03:00'),
      (berlin, '2026-03-29 02:00', '2026-03-29T02:00', '2026-03-29T03:00'),
      (newYork, '2026-03-08 02:59', '2026-03-08T02:00', '2026-03-08T03:00'),
      (lordHowe, '2026-10-04 02:10', '2026-10-04T02:00', '2026-10-04T02:30'),
      (apia, '2011-12-30 12:00', '2011-12-30T00:00', '2011-12-31T00:00'),
      (lateGap, '2026-03-29 00:10', '2026-03-28T23:30', '2026-03-29T00:30'),
    ]) {
      final entry = LocalTimes(clock).read(text, now);
      expect(entry, isA<SkippedTime>(), reason: text);
      entry as SkippedTime;
      expect(entry.from, DateTime.parse('$from:00Z'), reason: text);
      expect(entry.until, DateTime.parse('$until:00Z'), reason: text);
    }
  });

  test('SG13 Everything else is no real date and time', () {
    for (final (clock, text) in [
      for (final text in [
        'yesterday',
        '24:00',
        '14:60',
        '14:05Z',
        '14:05:00.5',
        '2026-12-30',
        '2026-12-30 1410',
        '2026-02-30 14:10',
        '2026-12-30 14:05.5',
        '2026-12-30 14:05:60',
        '2026-12-30T14:10:00+25:00',
        '2026-12-30T14:10:00+14:01',
        '2026-12-30T14:10:00+01',
        '2026-12-30 14:10:00.1234567891',
        '0000-01-01 00:00',
        '0001-01-01 00:00',
      ])
        (berlin, text),
      (old, '1893-03-01 12:00'),
    ]) {
      expect(
        LocalTimes(clock).read(text, now),
        isA<WrongTime>(),
        reason: text,
      );
    }
    expect(LocalTimes(berlin).read('  ', now), isA<NoTime>());
  });

  test('SG13 A pasted instant survives leaving the field', () {
    final times = LocalTimes(old);
    final draft = TimeDraft('14:05')..text.text = _pasted;
    addTearDown(draft.dispose);
    for (final _ in ['leave', 'leave again']) {
      draft.spellOut(times, now);
      expect(draft.text.text, '1893-03-01 12:53:28');
      expect(
        draft.read(times, now),
        isA<RealTime>().having((time) => time.at?.utc, 'at', _pasted),
      );
    }
    // An edit makes it a local time again.
    draft
      ..text.text = '1893-03-01 12:53'
      ..edited();
    expect(draft.read(times, now), isA<WrongTime>());
  });
}
