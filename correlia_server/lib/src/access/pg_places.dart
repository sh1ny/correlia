/// Places on connections Correlia owns (D28): each transaction runs its
/// batches with their limits installed in the same simple-protocol batch,
/// and a connection whose transaction has not settled by the call's
/// deadline is closed and never used again.
library;

import 'dart:async';

import 'package:postgres/postgres.dart' as pg;

import 'access_pool.dart';
import 'key_check.dart';
import 'key_watch.dart';

/// Access admission refused the call at once: every place is taken and the
/// waiting limit is full (D28). The caller answers busy.
final class AccessBusy implements Exception {
  /// The refusal.
  const AccessBusy();

  @override
  String toString() => 'AccessBusy';
}

/// The call's deadline passed before its work settled, or the remainder
/// could not give a batch its limits (D28).
final class DeadlineReached implements Exception {
  /// The deadline error, naming the stage it ended.
  const DeadlineReached(this.stage);

  /// `place`, `connect`, `limits`, `statement`, `work`, `rollback` or
  /// `commit`.
  final String stage;

  @override
  String toString() => 'DeadlineReached($stage)';
}

/// Whether [error] ended a transaction before it was admitted: the place
/// was busy, or the deadline passed before a place or its connection was
/// ready, so no statement was sent.
bool notAdmitted(Object error) => switch (error) {
  AccessBusy() => true,
  DeadlineReached(stage: 'place' || 'connect') => true,
  _ => false,
};

/// Opens one connection for a place.
typedef ConnectionOpener = Future<pg.Connection> Function();

/// Opens place connections to [endpoint]: every connection checks its
/// client every 100 ms, so a server-side statement ends soon after the
/// connection's discard (D28).
ConnectionOpener placeOpener(
  pg.Endpoint endpoint,
  pg.SslMode sslMode, {
  String applicationName = 'correlia-access',
}) => () async {
  final connection = await pg.Connection.open(
    endpoint,
    settings: pg.ConnectionSettings(
      connectTimeout: const Duration(seconds: 5),
      // The place's own deadline race ends every wait; the driver's limit
      // only stops a lost connection from waiting for ever.
      queryTimeout: const Duration(minutes: 1),
      timeZone: 'UTC',
      sslMode: sslMode,
      applicationName: applicationName,
    ),
  );
  try {
    await connection.execute(
      "SET client_connection_check_interval = '100ms'; "
      'SET standard_conforming_strings = on',
      queryMode: pg.QueryMode.simple,
    );
    return connection;
  } on Object {
    await connection.close(force: true);
    rethrow;
  }
};

/// Something that happened to one backend of a [PgPlaces]: `open`,
/// `checkout`, `discard`, `return` or `batch <limits>`; or to a call that
/// got no place: `busy` or `late`, with backend 0.
typedef PlaceEvent = void Function(String what, int backendPid);

/// One connection of a place and its backend's process id.
final class _Slot {
  _Slot(this.connection, this.pid);

  final pg.Connection connection;
  final int pid;
}

/// A fixed set of places, each with at most one connection, opened by
/// [open] when first needed.
final class PgPlaces {
  /// [size] places of the kind [name].
  PgPlaces(
    this.name,
    int size,
    this._open, {
    int maxWaiting = 64,
    PlaceTimerFactory? timer,
    this.onEvent,
    this.holdForTest,
    this.holdCheckedOutForTest,
    this.holdCloseForTest,
  }) : queue = PlaceQueue(size, maxWaiting: maxWaiting, timer: timer),
       _slots = List.filled(size, null);

  /// The kind of place, for logs.
  final String name;
  final ConnectionOpener _open;

  /// The places and their waiting calls.
  final PlaceQueue queue;

  /// Told what happens to each backend (test hook).
  final PlaceEvent? onEvent;

  /// Test hook: a wait each acquisition makes before it gets its
  /// connection, or null for none. A wait still running at the deadline
  /// keeps its place until it ends, as a late connect does.
  final Future<void>? Function()? holdForTest;

  /// Test hook: a wait each acquisition makes once it holds its
  /// connection, before its transaction starts, or null for none.
  final Future<void>? Function()? holdCheckedOutForTest;

  /// Test hook: a wait before a discarded connection is closed, or null
  /// for none. The place is free at once; only the close waits.
  final Future<void>? Function()? holdCloseForTest;
  final List<_Slot?> _slots;

  /// Connections closed because their transaction had not settled.
  int discards = 0;

  /// A [Transact] whose transactions end by [deadline]; [lockAllowance]
  /// caps every lock limit (first-admin setup's shared allowance, D17).
  Transact transact(
    CallDeadline deadline, {
    Duration Function()? lockAllowance,
  }) =>
      <T>(Future<T> Function(SqlTx tx) body) =>
          run(deadline, body, lockAllowance: lockAllowance);

  /// Runs [body] in one transaction on a place of this kind by [deadline].
  Future<TxResult<T>> run<T>(
    CallDeadline deadline,
    Future<T> Function(SqlTx tx) body, {
    Duration Function()? lockAllowance,
  }) async {
    final Place place;
    switch (await queue.take(deadline)) {
      case PlaceGranted(place: final granted):
        place = granted;
      case PlaceBusy():
        onEvent?.call('busy', 0);
        return const TxRolledBack(AccessBusy());
      case PlaceLate():
        onEvent?.call('late', 0);
        return const TxRolledBack(DeadlineReached('place'));
    }
    // A connection still opening at the deadline keeps its place until the
    // open settles, so late opens cannot pile up (D28).
    Future<void>? settling;
    try {
      final _Slot slot;
      try {
        slot = await _connect(place.index, deadline, (open) => settling = open);
      } on Object catch (error) {
        return TxRolledBack(error);
      }
      onEvent?.call('checkout', slot.pid);
      if (holdCheckedOutForTest?.call() case final hold?) await hold;
      return await _transaction(
        place.index,
        slot,
        deadline,
        body,
        lockAllowance,
      );
    } finally {
      switch (settling) {
        case final open?:
          unawaited(open.whenComplete(place.release));
        case null:
          place.release();
      }
    }
  }

  Future<_Slot> _connect(
    int index,
    CallDeadline deadline,
    void Function(Future<void> open) late,
  ) async {
    if (holdForTest?.call() case final hold?) {
      await _within(
        hold,
        deadline,
        onLate: () => late(hold),
        stage: 'connect',
      );
    }
    final existing = _slots[index];
    if (existing != null && existing.connection.isOpen) return existing;
    _slots[index] = null;
    final opening = () async {
      final connection = await _open();
      try {
        final pid =
            (await connection.execute('SELECT pg_backend_pid()')).single[0]!
                as int;
        return _Slot(connection, pid);
      } on Object {
        await connection.close(force: true);
        rethrow;
      }
    }();
    final slot = await _within(
      opening,
      deadline,
      onLate: () => late(
        opening.then(
          (unused) => unused.connection.close(force: true),
          onError: (Object _) {},
        ),
      ),
      stage: 'connect',
    );
    onEvent?.call('open', slot.pid);
    return _slots[index] = slot;
  }

  /// Closes every connection; a later call opens new ones.
  Future<void> close() async {
    for (var i = 0; i < _slots.length; i++) {
      final slot = _slots[i];
      _slots[i] = null;
      await slot?.connection.close(force: true);
    }
  }

  Future<TxResult<T>> _transaction<T>(
    int index,
    _Slot slot,
    CallDeadline deadline,
    Future<T> Function(SqlTx tx) body,
    Duration Function()? lockAllowance,
  ) async {
    final tx = _PgTx(this, index, slot, deadline, lockAllowance);
    final T value;
    try {
      // Work stalled between statements ends at the deadline too; the late
      // body can send nothing more on the discarded connection.
      value = await _within(
        body(tx),
        deadline,
        onLate: () {
          if (tx._discarded) return;
          tx._discarded = true;
          tx._lateInStatement = tx._inStatement;
          _discard(index, slot);
        },
        stage: 'work',
      );
    } on DeadlineReached catch (error) {
      if (!tx._discarded) await tx._abandon();
      // A statement on the server when the deadline passed names its stage.
      return TxRolledBack(
        tx._lateInStatement ? const DeadlineReached('statement') : error,
      );
    } on Object catch (error) {
      await tx._abandon();
      return TxRolledBack(error);
    }
    if (tx._failure case final failure?) {
      // A statement failed and the body went on: the transaction is
      // aborted on the server, so it rolls back whatever the body returned.
      await tx._abandon();
      return TxRolledBack(failure);
    }
    if (!tx._begun) {
      _returned(index, slot);
      return TxCommitted(value);
    }
    if (tx._discarded) return const TxRolledBack(DeadlineReached('statement'));
    if (deadline.passed) {
      // Nothing was committed: the transaction ends with its connection.
      _discard(index, slot);
      return const TxRolledBack(DeadlineReached('commit'));
    }
    try {
      await _within(
        slot.connection.execute('COMMIT', queryMode: pg.QueryMode.simple),
        deadline,
        onLate: () => _discard(index, slot),
        stage: 'commit',
      );
    } on pg.ServerException catch (error) {
      // The server answered: the transaction rolled back.
      _returned(index, slot);
      return TxRolledBack(error);
    } on Object catch (error) {
      // COMMIT was sent; the outcome is unknown (D28's commit rule).
      _discard(index, slot);
      return TxUnknown(error);
    }
    _returned(index, slot);
    return TxCommitted(value);
  }

  void _returned(int index, _Slot slot) {
    if (!slot.connection.isOpen) {
      _discard(index, slot);
      return;
    }
    onEvent?.call('return', slot.pid);
  }

  void _discard(int index, _Slot slot) {
    if (identical(_slots[index], slot)) _slots[index] = null;
    discards++;
    onEvent?.call('discard', slot.pid);
    Future<void> close() =>
        slot.connection.close(force: true).catchError((Object _) {});
    switch (holdCloseForTest?.call()) {
      case final hold?:
        unawaited(hold.then((_) => close()));
      case null:
        unawaited(close());
    }
  }

  /// [work], or [DeadlineReached] at [deadline] after running [onLate].
  Future<R> _within<R>(
    Future<R> work,
    CallDeadline deadline, {
    required void Function() onLate,
    required String stage,
  }) {
    final done = Completer<R>();
    final timer = queue.timerFactory(deadline.remaining, () {
      if (done.isCompleted) return;
      onLate();
      done.completeError(DeadlineReached(stage));
    });
    work.then(
      (value) {
        timer.cancel();
        if (!done.isCompleted) done.complete(value);
      },
      onError: (Object error, StackTrace trace) {
        timer.cancel();
        if (!done.isCompleted) done.completeError(error, trace);
      },
    );
    return done.future;
  }
}

/// The SQLSTATEs of the limits each batch sets: `query_canceled`
/// (statement), `lock_not_available` (lock) and
/// `idle_in_transaction_session_timeout` (idle).
const _limitCodes = {'57014', '55P03', '25P03'};

/// One transaction's statements on a [PgPlaces] connection.
final class _PgTx implements SqlTx {
  _PgTx(this._places, this._index, this._slot, this._deadline, this._lock);

  final PgPlaces _places;
  final int _index;
  final _Slot _slot;
  final CallDeadline _deadline;
  final Duration Function()? _lock;
  var _begun = false;
  var _failed = false;

  /// The error of the statement that failed, once one has.
  Object? _failure;

  /// Whether a database limit (statement, lock or idle) ended the
  /// transaction; its connection never returns to a pool (D28).
  var _limitEnded = false;
  var _discarded = false;
  var _inStatement = false;
  var _lateInStatement = false;
  var _idle = Duration.zero;

  @override
  Future<List<List<Object?>>> query(
    String sql, [
    Map<String, Object?> parameters = const {},
  ]) async {
    if (_failed || _discarded) {
      throw StateError('the transaction already failed');
    }
    final limits = batchLimits(
      _deadline.remaining,
      idleInForce: _idle,
      lockAllowance: switch ((_lock?.call(), currentLockCap)) {
        (final a?, final b?) => a < b ? a : b,
        (final a, final b) => a ?? b,
      },
    );
    if (limits == null) {
      // Nothing of this batch is sent (D28).
      _failed = true;
      _failure = const DeadlineReached('limits');
      throw const DeadlineReached('limits');
    }
    final batch =
        '${_begun ? '' : 'BEGIN; '}${limitStatements(limits)}'
        '${inlineSql(sql, parameters)}';
    _begun = true;
    _idle = limits.idle;
    _places.onEvent?.call(
      'batch statement=${limits.statement.inMilliseconds}ms '
      'lock=${limits.lock.inMilliseconds}ms '
      'idle=${limits.idle.inMilliseconds}ms',
      _slot.pid,
    );
    final pg.Result result;
    _inStatement = true;
    try {
      result = await _places._within(
        _slot.connection.execute(batch, queryMode: pg.QueryMode.simple),
        _deadline,
        onLate: () {
          if (_discarded) return;
          _discarded = true;
          _lateInStatement = true;
          _places._discard(_index, _slot);
        },
        stage: 'statement',
      );
    } on Object catch (error) {
      _failed = true;
      _failure = error;
      if (error case pg.ServerException(
        :final code,
      ) when _limitCodes.contains(code)) {
        _limitEnded = true;
      }
      rethrow;
    } finally {
      _inStatement = false;
    }
    final names = [
      for (final column in result.schema.columns) column.columnName ?? '?',
    ];
    return [
      for (final row in result)
        SqlRow([
          for (final value in row)
            if (value case pg.UndecodedBytes(:final typeOid, :final bytes))
              decodeText(typeOid, bytes)
            else
              value,
        ], names),
    ];
  }

  /// Ends a transaction whose body failed: a rollback within the deadline,
  /// or the connection's discard.
  Future<void> _abandon() async {
    if (_discarded) return;
    if (!_begun) {
      _places._returned(_index, _slot);
      return;
    }
    if (_limitEnded || _deadline.passed || !_slot.connection.isOpen) {
      _places._discard(_index, _slot);
      return;
    }
    try {
      await _places._within(
        _slot.connection.execute('ROLLBACK', queryMode: pg.QueryMode.simple),
        _deadline,
        onLate: () => _places._discard(_index, _slot),
        stage: 'rollback',
      );
      _places._returned(_index, _slot);
    } on Object {
      _places._discard(_index, _slot);
    }
  }
}
