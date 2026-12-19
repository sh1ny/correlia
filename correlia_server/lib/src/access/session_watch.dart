/// Rechecks the sessions of open streams (D27).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import 'access_check.dart';
import 'access_rules.dart';
import 'session_lookup.dart';
import 'session_secret.dart';

/// One open stream the watch rechecks.
final class WatchedStream {
  WatchedStream._(this.sessionId, this.personId, this.method, this._end);

  /// The session the stream was opened with.
  final int sessionId;

  /// The session's person.
  final int personId;

  /// `endpoint.method`.
  final String method;

  final void Function(SerializableException reason) _end;

  /// When a check last allowed the stream, on the process clock.
  Duration _allowedAt = Duration.zero;
  var _ended = false;

  void _finish(SerializableException reason) {
    if (_ended) return;
    _ended = true;
    _end(reason);
  }
}

/// Holds this process's open streams by session and ends each one whose
/// session ends or whose rule stops allowing it.
///
/// A check runs every [interval] and at once after this process ends a
/// session ([recheck]). A stream with no allowing check for [staleAfter]
/// ends with `AccessUnavailable(busy)`.
final class SessionWatch {
  /// A watch reading through sessions from [openSession].
  SessionWatch({
    required this.openSession,
    required this.rules,
    this.interval = const Duration(seconds: 10),
    this.staleAfter = const Duration(seconds: 25),
  });

  static final _watches = Expando<SessionWatch>('correlia session watch');

  /// The watch of [pod], when its process serves streams.
  static SessionWatch? of(Serverpod pod) => _watches[pod];

  /// Opens a database session for one check.
  final Future<Session> Function() openSession;

  /// The rule in force for a method.
  final AccessRule? Function(String method) rules;

  /// How often the open streams are checked.
  final Duration interval;

  /// How long a stream lives without an allowing check.
  final Duration staleAfter;

  final _clock = Stopwatch()..start();
  final _streams = <WatchedStream>{};
  Timer? _timer;
  Future<void>? _running;
  var _again = false;

  /// Makes this the watch of [pod] and starts its periodic check.
  void start(Serverpod pod) {
    _watches[pod] = this;
    _timer ??= Timer.periodic(interval, (_) => recheck());
  }

  /// Stops checking; open streams end with their transport.
  void stop(Serverpod pod) {
    _timer?.cancel();
    _timer = null;
    if (identical(_watches[pod], this)) _watches[pod] = null;
  }

  /// Registers a stream whose opening read allowed it just now; [end]
  /// closes it with its reason.
  WatchedStream register({
    required int sessionId,
    required int personId,
    required String method,
    required void Function(SerializableException reason) end,
  }) {
    final stream = WatchedStream._(sessionId, personId, method, end)
      .._allowedAt = _clock.elapsed;
    _streams.add(stream);
    return stream;
  }

  /// Ends every open stream with [reason], as when the process stops being
  /// ready for access (D29).
  void endAll(SerializableException reason) {
    for (final stream in _streams.toList()) {
      _end(stream, reason);
    }
  }

  /// Forgets [stream], which ended.
  void unregister(WatchedStream stream) {
    stream._ended = true;
    _streams.remove(stream);
  }

  /// Checks every open stream now, or once more after a running check.
  void recheck() {
    if (_running != null) {
      _again = true;
      return;
    }
    _running = _check().whenComplete(() {
      _running = null;
      if (_again) {
        _again = false;
        recheck();
      }
    });
  }

  Future<void> _check() async {
    if (_streams.isEmpty) return;
    final started = _clock.elapsed;
    final streams = _streams.toList();
    final ids = {for (final stream in streams) stream.sessionId}.toList();
    Map<int, (bool live, String role)>? verdicts;
    try {
      final session = await openSession();
      try {
        final rows = await session.db.unsafeQuery(
          '''
          SELECT s.id,
            s."endedAt" IS NULL AND p."state" = 'active'
              AND s."lastUsedAt" > correlia_now() - make_interval(secs => @idle)
              AND s."createdAt" > correlia_now() - make_interval(secs => @absolute),
            p."role"
          FROM person_session s JOIN person p ON p.id = s."personId"
          WHERE s.id = ANY(@ids)
          ''',
          parameters: QueryParameters.named({
            'ids': ids,
            'idle': sessionIdleLimit.inSeconds,
            'absolute': sessionAbsoluteLimit.inSeconds,
          }),
          timeoutInSeconds: 2,
        );
        verdicts = {
          for (final row in rows)
            row[0]! as int: (row[1]! as bool, row[2]! as String),
        };
      } finally {
        await session.close();
      }
    } on Object {
      verdicts = null;
    }
    for (final stream in streams) {
      if (stream._ended) continue;
      if (verdicts == null) {
        if (_clock.elapsed - stream._allowedAt >= staleAfter) {
          _end(
            stream,
            AccessUnavailable(reason: AccessUnavailableReason.busy),
          );
        }
        continue;
      }
      final reason = _verdict(stream, verdicts[stream.sessionId]);
      if (reason == null) {
        stream._allowedAt = started;
      } else {
        _end(stream, AccessRefused(reason: reason));
      }
    }
  }

  AccessRefusedReason? _verdict(
    WatchedStream stream,
    (bool live, String role)? row,
  ) {
    if (row == null || !row.$1) return AccessRefusedReason.signedOut;
    final role = PersonRole.parse(row.$2);
    final rule = rules(stream.method);
    if (role == null || rule == null) return AccessRefusedReason.forbidden;
    final caller = PersonCaller(
      personId: stream.personId,
      sessionId: stream.sessionId,
      handle: base64UrlNoPad(Uint8List(0)),
      role: role,
    );
    return switch (const RuleAccessCheck().decide(
      caller,
      AccessAction(stream.method, rule),
      const AccessResource.method(),
    )) {
      Allowed() => null,
      Refused() => AccessRefusedReason.forbidden,
    };
  }

  void _end(WatchedStream stream, SerializableException reason) {
    _streams.remove(stream);
    stream._finish(reason);
  }
}
