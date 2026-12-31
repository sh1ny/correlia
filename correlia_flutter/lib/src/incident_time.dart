import 'package:flutter/foundation.dart';

final _wire = RegExp(
  r'^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.(\d{1,9}))?(Z|[+-]\d\d:\d\d)$',
);

/// The time that [parts] give from the year down, or null if it is not real.
///
/// The result says UTC, but it only holds the numbers of a clock on a wall.
DateTime? realTime(List<int> parts) {
  final [year, month, day, hour, minute, second] = parts;
  final time = DateTime.utc(year, month, day, hour, minute, second);
  final same = listEquals(parts, [
    time.year,
    time.month,
    time.day,
    time.hour,
    time.minute,
    time.second,
  ]);
  return same && _valid(time) ? time : null;
}

/// Whether the year of [time] has the four digits that an address can hold.
bool _valid(DateTime time) => time.year > 0 && time.year < 10000;

/// An opening time, exact to the nanosecond.
///
/// A [DateTime] in a browser holds only milliseconds.
@immutable
final class OpeningTime implements Comparable<OpeningTime> {
  /// The instant [nanos], nine digits, after the whole UTC [second].
  const OpeningTime(this.second, [this.nanos = '000000000']);

  /// Reads an exact instant as links and calls write it, or gives null.
  static OpeningTime? parse(String text) {
    final match = _wire.firstMatch(text);
    if (match == null) return null;
    final wall = realTime([for (var n = 1; n <= 6; n++) int.parse(match[n]!)]);
    final offset = readOffset(match[8]!);
    if (wall == null || offset == null) return null;
    final second = wall.subtract(offset);
    return _valid(second)
        ? OpeningTime(second, (match[7] ?? '').padRight(9, '0'))
        : null;
  }

  /// Reads `Z` or an offset like `+01:00`, or gives null.
  static Duration? readOffset(String text) {
    if (text == 'Z') return Duration.zero;
    final hours = int.parse(text.substring(1, 3));
    final minutes = int.parse(text.substring(4));
    if (hours > 23 || minutes > 59) return null;
    return Duration(hours: hours, minutes: minutes) * (text[0] == '-' ? -1 : 1);
  }

  /// The whole second in UTC.
  final DateTime second;

  /// The rest of the instant as nine digits.
  final String nanos;

  /// The decimal places that [nanos] needs, with their point: 0, 3, 6 or 9.
  String get fraction => nanos == '000000000'
      ? ''
      : '.${nanos.replaceFirst(RegExp(r'(000){1,2}$'), '')}';

  /// The one spelling that the console writes.
  String get utc => '${second.toIso8601String().substring(0, 19)}${fraction}Z';

  @override
  int compareTo(OpeningTime other) => second == other.second
      ? nanos.compareTo(other.nanos)
      : second.compareTo(other.second);

  @override
  bool operator ==(Object other) =>
      other is OpeningTime && compareTo(other) == 0;
  @override
  int get hashCode => Object.hash(second, nanos);
}

/// What a clock on the wall shows at [utc], and how far it is ahead of UTC.
///
/// The wall time says UTC, but it only holds the numbers of that clock.
typedef LocalClock = ({DateTime wall, Duration offset}) Function(DateTime utc);

/// The clock of the browser that shows this page.
({DateTime wall, Duration offset}) browserClock(DateTime utc) {
  final local = utc.toLocal();
  return (
    wall: DateTime.utc(
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute,
      local.second,
    ),
    offset: local.timeZoneOffset,
  );
}

/// What a reader means by the text in an opening time field.
sealed class TimeEntry {
  const TimeEntry();
}

/// The field is empty, so that side of the range is open.
final class NoTime extends TimeEntry {
  const NoTime();
}

/// The text is no real date and time.
final class WrongTime extends TimeEntry {
  const WrongTime();
}

/// The clocks went from [from] straight to [until] and never showed [wall].
final class SkippedTime extends TimeEntry {
  const SkippedTime(this.wall, this.from, this.until);
  final DateTime wall, from, until;
}

/// The clocks showed [wall] at each of [moments].
final class RealTime extends TimeEntry {
  const RealTime(this.wall, this.moments, this.at);
  final DateTime wall;

  /// The moments to choose from, which are two when the clocks went back.
  final List<OpeningTime> moments;

  /// The moment that the reader means, or null until they choose one.
  final OpeningTime? at;
}

final _short = RegExp(r'^(\d{1,2}):(\d\d(?::\d\d)?)$');
final _dated = RegExp(
  r'^(\d{4}-\d\d-\d\d)[T ](\d\d:\d\d)(?::(\d\d(?:\.\d{1,9})?))? ?(Z|[+-]\d\d:\d\d)?$',
);

/// The furthest that a clock on earth is from UTC.
const _furthest = Duration(hours: 14);

/// Reads and writes opening times as [clock] shows them.
final class LocalTimes {
  const LocalTimes(this.clock);
  final LocalClock clock;

  /// Adds the date of [now] to a [text] that is only a time.
  String dated(String text, DateTime now) {
    final match = _short.firstMatch(text.trim());
    return match == null
        ? text.trim()
        : '${day(now)} ${match[1]!.padLeft(2, '0')}:${match[2]}';
  }

  /// The local date at [now].
  String day(DateTime now) =>
      clock(now.toUtc()).wall.toIso8601String().substring(0, 10);

  /// Reads [text], where [chosen] is the moment picked from two equal ones.
  TimeEntry read(String text, DateTime now, {OpeningTime? chosen}) {
    if (text.trim().isEmpty) return const NoTime();
    final match = _dated.firstMatch(dated(text, now));
    if (match == null) return const WrongTime();
    final zone = match[4] ?? 'Z';
    final offset = OpeningTime.readOffset(zone);
    final time = OpeningTime.parse(
      '${match[1]}T${match[2]}:${match[3] ?? '00'}$zone',
    );
    if (time == null || offset!.abs() > _furthest) return const WrongTime();
    if (match[4] != null) {
      return RealTime(clock(time.second).wall, [time], time);
    }
    final wall = time.second;
    final moments = [
      for (final second in _seconds(wall)) OpeningTime(second, time.nanos),
    ];
    return moments.isEmpty
        ? _skipped(wall) ?? const WrongTime()
        : RealTime(
            wall,
            moments,
            moments.length == 1
                ? moments.single
                : moments.where((moment) => moment == chosen).firstOrNull,
          );
  }

  /// Writes [time] with every digit that is not zero.
  String write(OpeningTime time) {
    final wall = clock(time.second).wall;
    if (!_valid(wall)) return time.utc;
    final text = wall.toIso8601String();
    final seconds = wall.second > 0 || time.fraction.isNotEmpty;
    return '${text.substring(0, 10)} ${text.substring(11, seconds ? 19 : 16)}${time.fraction}';
  }

  /// Whether the clocks showed the wall time of [time] twice.
  bool twice(OpeningTime time) => _seconds(clock(time.second).wall).length > 1;

  /// Three moments around [wall], which no offset puts outside them.
  List<DateTime> _around(DateTime wall) => [
    for (final days in const [-1, 0, 1]) wall.add(Duration(days: days)),
  ];

  /// The seconds at which the clocks showed [wall], the earliest first.
  List<DateTime> _seconds(DateTime wall) =>
      {
            for (final near in _around(wall)) wall.subtract(clock(near).offset),
          }
          .where((second) => _valid(second) && clock(second).wall == wall)
          .toList()
        ..sort();

  /// The change of the clocks that left out [wall], if one did.
  SkippedTime? _skipped(DateTime wall) {
    final [first, middle, last] = _around(wall);
    for (var (before, after) in [(first, middle), (middle, last)]) {
      final offset = clock(before).offset;
      if (clock(after).offset == offset) continue;
      while (after.difference(before).inSeconds > 1) {
        final half = before.add(
          Duration(seconds: after.difference(before).inSeconds ~/ 2),
        );
        clock(half).offset == offset ? before = half : after = half;
      }
      final from = clock(before).wall.add(const Duration(seconds: 1));
      final until = clock(after).wall;
      if (!wall.isBefore(from) && wall.isBefore(until)) {
        return SkippedTime(wall, from, until);
      }
    }
    return null;
  }
}
