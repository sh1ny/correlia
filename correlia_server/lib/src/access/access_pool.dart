/// Database admission and deadlines for access work (D28): call deadlines,
/// per-batch limits, places with a bounded wait, and transactions on
/// connections the process can discard.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

export '../db/sql_tx.dart' show SqlRow;

/// One call's deadline on the process clock, from the start of its
/// authentication step (D28).
final class CallDeadline {
  /// A deadline [length] after now on [clock].
  CallDeadline(this.clock, Duration length) : at = clock() + length;

  /// The process clock.
  final Duration Function() clock;

  /// When the call must have its answer.
  final Duration at;

  /// What is left; zero or less once the deadline has passed.
  Duration get remaining => at - clock();

  /// Whether the deadline has passed.
  bool get passed => remaining <= Duration.zero;
}

const _lockCapKey = #correliaLockCap;

/// The cap [withLockCap] set on lock limits for the code running now.
Duration? get currentLockCap => Zone.current[_lockCapKey] as Duration?;

/// Runs [body] with every batch's lock limit at most [cap] on a place
/// connection: first-admin setup's shared lock allowance (D17, D18).
Future<R> withLockCap<R>(Duration cap, Future<R> Function() body) =>
    runZoned(body, zoneValues: {_lockCapKey: cap});

/// The limits one batch installs with `SET LOCAL`, in whole milliseconds.
typedef BatchLimits = ({Duration idle, Duration statement, Duration lock});

/// The limits a batch sent with [remainder] left installs (D28): the idle
/// limit q is a fifth of the remainder, at most 500 ms; the statement limit
/// is the remainder less [idleInForce] (none before `BEGIN`) and twice q;
/// the lock limit is the statement limit less 1 ms, or [lockAllowance] when
/// that is smaller. Null when a limit would be under 1 ms: the call then
/// answers its deadline error before sending anything.
BatchLimits? batchLimits(
  Duration remainder, {
  Duration idleInForce = Duration.zero,
  Duration? lockAllowance,
}) {
  const ms = Duration(milliseconds: 1);
  final r = remainder.inMicroseconds;
  if (r <= 0) return null;
  final q = r ~/ 5 < 500000 ? r ~/ 5 : 500000;
  final s = r - idleInForce.inMicroseconds - 2 * q;
  var lock = s - ms.inMicroseconds;
  if (lockAllowance != null && lockAllowance.inMicroseconds < lock) {
    lock = lockAllowance.inMicroseconds;
  }
  Duration whole(int us) => Duration(milliseconds: us ~/ 1000);
  final limits = (idle: whole(q), statement: whole(s), lock: whole(lock));
  if (limits.idle < ms || limits.statement < ms || limits.lock < ms) {
    return null;
  }
  return limits;
}

/// The `SET LOCAL` statements that install [limits].
String limitStatements(BatchLimits limits) =>
    "SET LOCAL idle_in_transaction_session_timeout = '"
    "${limits.idle.inMilliseconds}ms'; "
    "SET LOCAL statement_timeout = '${limits.statement.inMilliseconds}ms'; "
    "SET LOCAL lock_timeout = '${limits.lock.inMilliseconds}ms'; ";

final _hex = [
  for (var i = 0; i < 256; i++) i.toRadixString(16).padLeft(2, '0'),
];

/// [sql] with each `@name` outside quotes, dollar quotes and comments replaced by the SQL
/// literal of [parameters]' value, so the statement can travel in one
/// simple-protocol batch with its limits.
///
/// Values are rendered, never concatenated: strings are quoted with their
/// quotes doubled (the connection runs with `standard_conforming_strings`),
/// and only the types listed here are accepted.
String inlineSql(String sql, Map<String, Object?> parameters) {
  final out = StringBuffer();
  var i = 0;
  while (i < sql.length) {
    final c = sql[i];
    if (c == "'" || c == '"') {
      final end = sql.indexOf(c, i + 1);
      final stop = end < 0 ? sql.length : end + 1;
      out.write(sql.substring(i, stop));
      i = stop;
    } else if (c == '-' && sql.startsWith('--', i)) {
      final end = sql.indexOf('\n', i);
      final stop = end < 0 ? sql.length : end;
      out.write(sql.substring(i, stop));
      i = stop;
    } else if (c == '/' && sql.startsWith('/*', i)) {
      final end = sql.indexOf('*/', i + 2);
      final stop = end < 0 ? sql.length : end + 2;
      out.write(sql.substring(i, stop));
      i = stop;
    } else if (c == r'$' && _dollarTag.matchAsPrefix(sql, i) != null) {
      final tag = _dollarTag.matchAsPrefix(sql, i)![0]!;
      final end = sql.indexOf(tag, i + tag.length);
      final stop = end < 0 ? sql.length : end + tag.length;
      out.write(sql.substring(i, stop));
      i = stop;
    } else if (c == '@' &&
        i + 1 < sql.length &&
        _wordStart.hasMatch(sql[i + 1])) {
      var end = i + 1;
      while (end < sql.length && _word.hasMatch(sql[end])) {
        end++;
      }
      final name = sql.substring(i + 1, end);
      if (!parameters.containsKey(name)) {
        throw ArgumentError.value(name, 'parameters', 'missing');
      }
      final literal = sqlLiteral(parameters[name]);
      // `@name:type` names the parameter's type; `_type` is an array of it.
      if (end + 1 < sql.length &&
          sql[end] == ':' &&
          _wordStart.hasMatch(sql[end + 1])) {
        var typeEnd = end + 1;
        while (typeEnd < sql.length && _word.hasMatch(sql[typeEnd])) {
          typeEnd++;
        }
        final type = sql.substring(end + 1, typeEnd);
        out.write(
          type.startsWith('_')
              ? '($literal)::${type.substring(1)}[]'
              : '($literal)::$type',
        );
        i = typeEnd;
      } else {
        out.write(literal);
        i = end;
      }
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

final _dollarTag = RegExp(r'\$([A-Za-z_]\w*)?\$');
final _wordStart = RegExp('[A-Za-z_]');
final _word = RegExp(r'\w');

/// The SQL literal of [value].
String sqlLiteral(Object? value) => switch (value) {
  null => 'NULL',
  true => 'TRUE',
  false => 'FALSE',
  // A negative number is parenthesised, so a minus before it never makes
  // `--`, which would start a comment.
  final int v when v < 0 => '($v)',
  final int v => '$v',
  final double v when v.isFinite && v.isNegative => '($v)',
  final double v when v.isFinite => '$v',
  final String v => _quoted(v),
  final Uint8List v => "'\\x${[for (final b in v) _hex[b]].join()}'::bytea",
  final List<int> v when v.isEmpty => "'{}'::int8[]",
  final List<int> v => 'ARRAY[${v.map(sqlLiteral).join(',')}]::int8[]',
  final List<String> v when v.isEmpty => "'{}'::text[]",
  final List<String> v => 'ARRAY[${v.map(_quoted).join(',')}]::text[]',
  final BigInt v when v.isNegative => '($v)',
  final BigInt v => '$v',
  final List<Object?> v when v.isEmpty => "'{}'",
  final List<Object?> v => 'ARRAY[${v.map(sqlLiteral).join(',')}]',
  final DateTime v => "'${_timestamp(v)}'::timestamp",
  _ => throw ArgumentError.value(value, 'value', 'no SQL literal'),
};

String _quoted(String v) {
  if (v.contains('\u0000')) {
    throw ArgumentError.value(v, 'value', 'contains NUL');
  }
  return "'${v.replaceAll("'", "''")}'";
}

String _timestamp(DateTime v) {
  final iso = v.toUtc().toIso8601String();
  return iso.endsWith('Z') ? iso.substring(0, iso.length - 1) : iso;
}

/// Decodes a text-format value the driver left undecoded: `bytea`, the
/// integer and text arrays, and anything else as its text.
Object? decodeText(int typeOid, List<int> bytes) {
  final text = utf8.decode(bytes);
  switch (typeOid) {
    case 17:
      if (!text.startsWith(r'\x')) {
        throw FormatException('bytea not in hex form', text);
      }
      final out = Uint8List((text.length - 2) ~/ 2);
      for (var i = 0; i < out.length; i++) {
        out[i] = int.parse(text.substring(2 + 2 * i, 4 + 2 * i), radix: 16);
      }
      return out;
    case 1005 || 1007 || 1016:
      final inner = text.substring(1, text.length - 1);
      return inner.isEmpty
          ? <int>[]
          : [for (final part in inner.split(',')) int.parse(part)];
    case 1009 || 1015:
      return [
        for (final item in _arrayItems(text))
          if (item case final value?) value else null,
      ];
    case 1000:
      return [for (final item in _arrayItems(text)) item == 't'];
    default:
      return text;
  }
}

/// The items of a one-dimensional array's text form; null for `NULL`.
List<String?> _arrayItems(String text) {
  if (!text.startsWith('{') || !text.endsWith('}')) {
    throw FormatException('not an array', text);
  }
  final items = <String?>[];
  final inner = text.substring(1, text.length - 1);
  if (inner.isEmpty) return items;
  var i = 0;
  while (i <= inner.length) {
    if (i < inner.length && inner[i] == '"') {
      final out = StringBuffer();
      i++;
      while (inner[i] != '"') {
        if (inner[i] == r'\') i++;
        out.write(inner[i]);
        i++;
      }
      items.add(out.toString());
      i += 2;
    } else {
      final end = inner.indexOf(',', i);
      final item = inner.substring(i, end < 0 ? inner.length : end);
      items.add(item == 'NULL' ? null : item);
      i = end < 0 ? inner.length + 1 : end + 1;
    }
  }
  return items;
}

/// A timer a [PlaceQueue] can cancel.
abstract interface class PlaceTimer {
  /// Stops the timer from firing.
  void cancel();
}

/// Starts a timer that calls [fire] after [delay].
typedef PlaceTimerFactory =
    PlaceTimer Function(Duration delay, void Function() fire);

final class _RealTimer implements PlaceTimer {
  _RealTimer(Duration delay, void Function() fire)
    : _timer = Timer(delay, fire);

  final Timer _timer;

  @override
  void cancel() => _timer.cancel();
}

PlaceTimer _realTimer(Duration delay, void Function() fire) =>
    _RealTimer(delay, fire);

/// How a call's request for a place ended.
sealed class PlaceTake {
  const PlaceTake();
}

/// The call holds [place] until it releases it.
final class PlaceGranted extends PlaceTake {
  /// The granted place.
  const PlaceGranted(this.place);

  /// The place to release once.
  final Place place;
}

/// The waiting limit was full; the call was refused at once.
final class PlaceBusy extends PlaceTake {
  /// The refusal.
  const PlaceBusy();
}

/// The deadline passed before a place reached the call; any place handed
/// over late went back unused.
final class PlaceLate extends PlaceTake {
  /// The refusal.
  const PlaceLate();
}

/// One held place of a [PlaceQueue].
final class Place {
  Place._(this._queue, this.index);

  final PlaceQueue _queue;

  /// Which of the queue's fixed places this is.
  final int index;
  var _released = false;

  /// Gives the place back; a second call does nothing.
  void release() {
    if (_released) return;
    _released = true;
    _queue._handOver(index);
  }
}

final class _Waiter {
  _Waiter(this.deadline);

  final CallDeadline deadline;
  final done = Completer<PlaceTake>();
  PlaceTimer? timer;
}

/// A fixed number of places with at most [maxWaiting] calls waiting (D28).
final class PlaceQueue {
  /// [size] places; [timer] starts the deadline timers.
  PlaceQueue(this.size, {this.maxWaiting = 64, PlaceTimerFactory? timer})
    : _timer = timer ?? _realTimer,
      _free = Queue.of(List.generate(size, (i) => i));

  /// How many places there are.
  final int size;

  /// How many calls may wait; one more is refused at once.
  final int maxWaiting;
  final PlaceTimerFactory _timer;

  /// Starts this queue's timers; the places' deadline races use it too.
  PlaceTimerFactory get timerFactory => _timer;
  final Queue<int> _free;
  final _waiters = Queue<_Waiter>();

  /// Places handed over after their call's deadline and put back unused.
  int lateReturns = 0;

  /// Calls refused because the waiting limit was full.
  int busyRefusals = 0;

  /// Calls admitted to wait, ever.
  int admittedWaits = 0;

  /// Calls that asked for a place, ever.
  int takes = 0;

  /// How many calls wait now.
  int get waiting => _waiters.length;

  /// How many places are free now.
  int get free => _free.length;

  /// Asks for a place before [deadline].
  Future<PlaceTake> take(CallDeadline deadline) {
    takes++;
    if (deadline.passed) return Future.value(const PlaceLate());
    if (_free.isNotEmpty && _waiters.isEmpty) {
      return Future.value(PlaceGranted(Place._(this, _free.removeFirst())));
    }
    if (_waiters.length >= maxWaiting) {
      busyRefusals++;
      return Future.value(const PlaceBusy());
    }
    admittedWaits++;
    final waiter = _Waiter(deadline);
    _waiters.add(waiter);
    waiter.timer = _timer(deadline.remaining, () {
      if (_waiters.remove(waiter)) {
        waiter.done.complete(const PlaceLate());
      }
    });
    return waiter.done.future;
  }

  void _handOver(int index) {
    while (_waiters.isNotEmpty) {
      final waiter = _waiters.removeFirst();
      waiter.timer?.cancel();
      if (waiter.deadline.passed) {
        // A place got after the deadline goes back unused (D28).
        lateReturns++;
        waiter.done.complete(const PlaceLate());
        continue;
      }
      waiter.done.complete(PlaceGranted(Place._(this, index)));
      return;
    }
    _free.add(index);
  }
}
