/// The access pool and the console pool of D28, and each call's deadline.
library;

import 'dart:async';

import 'package:postgres/postgres.dart' as pg;
import 'package:serverpod/serverpod.dart';

import '../ingest/icinga2/stream/database.dart';
import 'access_pool.dart';
import 'key_check.dart';
import 'key_watch.dart';
import 'pg_places.dart';

/// The kinds of place, their sizes and how many calls may wait for one
/// (D28 and the owner's console-pool decision of 2026-12-19).
enum PlaceKind {
  /// Session lookups and their due last-use writes.
  lookup(3),

  /// Stream-check batches and their touches.
  streamCheck(1),

  /// The periodic key check and first-admin setup.
  keyCheck(1),

  /// Sign-in, first-admin claims, sign-out, session ends, admin writes and
  /// the sweep.
  write(2),

  /// Incident reads, behind their own two-slot admission.
  incidentRead(2),

  /// The bodies of `people.list`, `sessions.listMine` and `me.whoAmI`: two
  /// slots and no queue.
  accountRead(2, maxWaiting: 0),

  /// Operator actions.
  operator(4);

  const PlaceKind(this.size, {this.maxWaiting = 64});

  /// How many places, and so connections, the kind has.
  final int size;

  /// How many calls may wait; one more is refused at once.
  final int maxWaiting;
}

/// The process clock every call deadline is counted on.
final _processClock = Stopwatch()..start();

/// The process clock's reading now.
Duration processNow() => _processClock.elapsed + AccessTestHooks.clockOffset;

/// Test hooks of the access places and deadlines; set only by a test-mode
/// process with test hooks enabled.
final class AccessTestHooks {
  AccessTestHooks._();

  /// Added to the process clock: a test moves every deadline forward.
  static Duration clockOffset = Duration.zero;

  /// How far each session lookup moves the process clock, in turn; a
  /// lookup past the end of the list moves it by nothing.
  static List<Duration> lookupAdvances = const [];
  static var _lookups = 0;

  /// Extra server-side work in the operator notes query.
  static Duration? notesStall;

  /// Extra server-side work in an incident read.
  static Duration? consoleReadStall;

  /// Where the hooks report what they saw.
  static void Function(String line)? trace;

  /// Moves the process clock as the next lookup's entry in
  /// [lookupAdvances] says.
  static void afterLookup() {
    if (_lookups >= lookupAdvances.length) return;
    final advance = lookupAdvances[_lookups++];
    clockOffset += advance;
    trace?.call('lookup advanced the clock ${advance.inMilliseconds}ms');
  }
}

const _deadlineKey = #correliaCallDeadline;

/// One call's deadline, from the start of its authentication handler (D28).
final class CallDeadlines {
  CallDeadlines._();

  static final _bySession = Expando<CallDeadline>('correlia call deadline');

  /// The deadline of the call [body] runs for, or null outside a call.
  static CallDeadline? get current =>
      Zone.current[_deadlineKey] as CallDeadline?;

  /// The deadline recorded for [session]'s call.
  static CallDeadline? of(Session session) => _bySession[session];

  /// Starts [session]'s deadline of [length] now.
  static CallDeadline start(Session session, Duration length) =>
      _bySession[session] = CallDeadline(processNow, length);

  /// Runs [body] with [deadline] as the current call's deadline.
  static R run<R>(CallDeadline deadline, R Function() body) =>
      runZoned(body, zoneValues: {_deadlineKey: deadline});

  /// The deadline length for [method] (D28): incident reads 2 seconds,
  /// operator actions 10, every other method 5.
  static Duration lengthFor(String method) {
    if (method.startsWith('incidentConsole.')) {
      return const Duration(seconds: 2);
    }
    if (method.startsWith('incidentOperator.')) {
      return const Duration(seconds: 10);
    }
    return const Duration(seconds: 5);
  }
}

/// Correlia's own connections: the access pool and the console pool.
final class AccessPools {
  /// Pools whose connections [open] makes.
  AccessPools(
    ConnectionOpener open, {
    PlaceEvent? onEvent,
    Map<PlaceKind, Future<void>? Function()> holdsForTest = const {},
    Map<PlaceKind, Future<void>? Function()> holdsCheckedOutForTest = const {},
  }) : _places = {
         for (final kind in PlaceKind.values)
           kind: PgPlaces(
             kind.name,
             kind.size,
             open,
             maxWaiting: kind.maxWaiting,
             onEvent: onEvent == null
                 ? null
                 : (what, pid) => onEvent('${kind.name} $what', pid),
             holdForTest: holdsForTest[kind],
             holdCheckedOutForTest: holdsCheckedOutForTest[kind],
           ),
       };

  /// Pools on [pod]'s database, with the credentials Serverpod uses; the
  /// endpoint is resolved when the first connection opens. A test hook may
  /// send every connection through [proxySocket] instead.
  factory AccessPools.forPod(
    Serverpod pod, {
    String? proxySocket,
    PlaceEvent? onEvent,
    Map<PlaceKind, Future<void>? Function()> holdsForTest = const {},
    Map<PlaceKind, Future<void>? Function()> holdsCheckedOutForTest = const {},
  }) {
    Future<ConnectionOpener>? resolved;
    Future<ConnectionOpener> opener() => resolved ??= () async {
      final endpoint = await StreamDatabaseEndpoint.resolve(pod);
      final target = switch (proxySocket) {
        final path? => pg.Endpoint(
          host: path,
          database: endpoint.endpoint.database,
          username: endpoint.endpoint.username,
          password: endpoint.endpoint.password,
          isUnixSocket: true,
        ),
        null => endpoint.endpoint,
      };
      return placeOpener(target, endpoint.sslMode);
    }();
    return AccessPools(
      () async {
        try {
          return await (await opener())();
        } on Object {
          resolved = null;
          rethrow;
        }
      },
      onEvent: onEvent,
      holdsForTest: holdsForTest,
      holdsCheckedOutForTest: holdsCheckedOutForTest,
    );
  }

  final Map<PlaceKind, PgPlaces> _places;

  /// The places of [kind].
  PgPlaces places(PlaceKind kind) => _places[kind]!;

  /// Transactions on [kind]'s places, each ending by the current call's
  /// deadline, or, outside a call, by a deadline of [otherwise] from when
  /// the transaction starts.
  Transact transact(
    PlaceKind kind, {
    Duration otherwise = const Duration(seconds: 5),
    Duration Function()? lockAllowance,
  }) {
    final places = _places[kind]!;
    return <T>(Future<T> Function(SqlTx tx) body) => places.run(
      CallDeadlines.current ?? CallDeadline(processNow, otherwise),
      body,
      lockAllowance: lockAllowance,
    );
  }

  /// Closes every connection.
  Future<void> close() async {
    for (final places in _places.values) {
      await places.close();
    }
  }
}
