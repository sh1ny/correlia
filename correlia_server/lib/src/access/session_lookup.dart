/// The database session lookup (D3, D10, D20).
library;

import 'dart:typed_data';

import 'access_pipeline.dart';
import 'key_watch.dart';
import 'session_secret.dart';
import 'session_store.dart';

export 'session_store.dart'
    show sessionAbsoluteLimit, sessionIdleLimit, sessionTouchInterval;

/// Reads the cookie's session and its person from the database, on the
/// database clock, and records a found expiry and the call's use.
final class DatabaseSessionLookup implements SessionLookup {
  /// A lookup whose statements run through [transact] and that accepts a
  /// session only while the installation's recorded console origin is
  /// [origin] (D29). [log] hears failed writes by class only.
  DatabaseSessionLookup({
    required this.transact,
    required this.log,
    this.origin,
    this.onOriginMismatch,
    this.probe,
  });

  /// Runs one transaction.
  final Transact transact;

  /// Writes one log line.
  final void Function(String line) log;

  /// This process's console origin, compared in the lookup's own statement.
  final String? origin;

  /// Told the recorded origin (null for no key-check row) when it differs.
  final void Function(String? recorded)? onOriginMismatch;

  /// The test hook of the session writes.
  final SessionProbe? probe;

  /// What the lookup read, for the test hook: `none`, `session` or
  /// `session+person`.
  String read = 'none';

  @override
  Future<SessionLookupResult> find(String cookieSecret) async {
    final bytes = parseSessionSecret(cookieSecret);
    if (bytes == null) return const NoSession('malformed');
    read = 'session';
    final digest = sessionDigest(bytes);
    final first = await _read(digest);
    if (first is! _Row) return first as SessionLookupResult;
    if (!first.expired) return first.found;
    // Upkeep, not the call's change: the found expiry is recorded.
    final expiry = await transact<ExpiryResult>(
      (tx) => expireSession(tx, first.found.sessionId, probe: probe),
    );
    switch (expiry) {
      case TxCommitted(value: ExpiryResult.ended || ExpiryResult.alreadyEnded):
        return const NoSession('expired');
      case TxCommitted(value: ExpiryResult.live):
        // A touch refreshed the session before the write got its lock.
        final again = await _read(digest);
        return switch (again) {
          _Row(expired: false, :final found) => found,
          _Row() => const LookupFailed('expiry_raced'),
          final SessionLookupResult result => result,
          _ => const LookupFailed('expiry_raced'),
        };
      case TxRolledBack(:final error):
        log('Session expiry not recorded: ${error.runtimeType}');
        return const LookupFailed('expiry_failed');
      case TxUnknown(:final error):
        log('Session expiry outcome unknown: ${error.runtimeType}');
        return const LookupFailed('expiry_unknown');
    }
  }

  /// One lock-free read at one clock sample: the session, its person and
  /// the recorded origin; a [_Row] or the answer that ends the lookup.
  Future<Object> _read(Uint8List digest) async {
    final result = await transact<List<List<Object?>>>(
      (tx) => tx.query(
        '''
        WITH $clockSampleSql
        SELECT s.id, s."personId", s.handle, s."endedAt" IS NOT NULL,
          $sessionDeadlineSql <= t.now,
          s."lastUsedAt" <= t.now - make_interval(secs => @touch),
          p."role", p."state", k."consoleOrigin"
        FROM t
        LEFT JOIN access_key_check k ON k.slot = 1
        LEFT JOIN person_session s ON s."tokenDigest" = @digest
        LEFT JOIN person p ON p.id = s."personId"
        ''',
        {'digest': digest, 'touch': sessionTouchInterval.inSeconds},
      ),
    );
    final rows = switch (result) {
      TxCommitted(:final value) => value,
      TxRolledBack(:final error) || TxUnknown(:final error) => throw StateError(
        'session read failed: ${error.runtimeType}',
      ),
    };
    final row = rows.single;
    if (origin case final expected? when row[8] != expected) {
      onOriginMismatch?.call(row[8] as String?);
      return const LookupFailed('origin_mismatch');
    }
    if (row[0] == null) return const NoSession('unknown');
    read = 'session+person';
    if (row[3]! as bool) return const NoSession('signed_out');
    if (row[7] != 'active') return const NoSession('signed_out');
    return _Row(
      FoundSession(
        personId: row[1]! as int,
        sessionId: row[0]! as int,
        handle: base64UrlNoPad(row[2]! as Uint8List),
        storedRole: row[6]! as String,
        touchDue: row[5]! as bool,
      ),
      expired: row[4]! as bool,
    );
  }

  @override
  Future<void> touch(FoundSession found) async {
    final result = await transact<bool>(
      (tx) => touchSession(tx, found.sessionId, probe: probe),
    );
    switch (result) {
      case TxCommitted(value: true):
        break;
      case TxCommitted(value: false):
        log('Session use not recorded: row_locked');
      case TxRolledBack(:final error):
        log('Session use not recorded: ${error.runtimeType}');
      case TxUnknown(:final error):
        log('Session use outcome unknown: ${error.runtimeType}');
    }
  }
}

final class _Row {
  const _Row(this.found, {required this.expired});

  final FoundSession found;
  final bool expired;
}
