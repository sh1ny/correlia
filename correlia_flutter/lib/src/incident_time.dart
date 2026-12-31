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
  return same && year > 0 && year < 10000 ? time : null;
}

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
    return second.year > 0 && second.year < 10000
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
