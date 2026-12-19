/// First-admin setup and the token it writes (D17, D18, D24).
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'access_pool.dart';
import 'key_check.dart';
import 'session_secret.dart';

/// The prefix of every first-admin token.
const firstAdminTokenPrefix = 'fa1.';

/// The total time one setup attempt may wait for the bootstrap lock and the
/// guard together (D18).
const setupLockAllowance = Duration(seconds: 2);

/// The limit of one setup attempt (D17).
const setupLimit = Duration(seconds: 5);

/// A new first-admin token: its printed form and stored digest.
final class FirstAdminToken {
  FirstAdminToken._(this.text, this.digest);

  /// A token from 32 secure random bytes.
  factory FirstAdminToken.generate([Random? random]) {
    final source = random ?? Random.secure();
    final bytes = Uint8List.fromList([
      for (var i = 0; i < 32; i++) source.nextInt(256),
    ]);
    return FirstAdminToken._(
      '$firstAdminTokenPrefix${base64UrlNoPad(bytes)}',
      Uint8List.fromList(sha256.convert(bytes).bytes),
    );
  }

  /// `fa1.` and the 32 bytes in unpadded base64url; printed, never logged.
  final String text;

  /// The unkeyed SHA-256 of the 32 bytes.
  final Uint8List digest;
}

/// The 32 token bytes of a well-formed first-admin token, or null.
///
/// Only `fa1.` followed by exactly 43 unpadded base64url characters that
/// decode to 32 bytes and encode back the same way are accepted, so `=`
/// padding, other characters and non-zero unused bits are refused.
Uint8List? parseFirstAdminToken(String value) {
  if (value.length != firstAdminTokenPrefix.length + 43 ||
      !value.startsWith(firstAdminTokenPrefix)) {
    return null;
  }
  final encoded = value.substring(firstAdminTokenPrefix.length);
  try {
    final bytes = base64Url.decode('$encoded=');
    if (bytes.length != 32 || base64UrlNoPad(bytes) != encoded) return null;
    return bytes;
  } on FormatException {
    return null;
  }
}

/// Whether a process whose config file reads as [config] prints the
/// first-admin token at start; only `firstAdmin.printTokenAtStart: false`
/// turns it off (D17).
bool printsTokenAtStart(Object? config) => switch (config) {
  {'firstAdmin': {'printTokenAtStart': false}} => false,
  _ => true,
};

/// Announces what a setup did while no admin exists (D17): with [token]
/// and [printToken], one line on [printLine] (standard error) with the
/// first-admin page and the token; otherwise one log line naming the token
/// command. The token never reaches [log].
void announceFirstAdmin(
  FirstAdminToken? token, {
  required bool printToken,
  required String origin,
  required void Function(String line) printLine,
  required void Function(String line) log,
}) {
  final page = '$origin/first-admin';
  if (token != null && printToken) {
    printLine(
      '[correlia] No admin exists yet. Open $page and enter the '
      'one-time first-admin token ${token.text}',
    );
  } else {
    log(
      'No admin exists yet. Run `access first-admin-token` to get the '
      'one-time token for $page',
    );
  }
}

/// One token write this process made.
typedef TokenWrite = ({int generation, Uint8List writerId});

/// A process's setup state, in D17's precedence.
sealed class SetupState {
  const SetupState();
}

/// State 1: no setup completed since this start.
final class SetupNotDone extends SetupState {
  /// Initial setup not completed.
  const SetupNotDone();
}

/// State 2: a setup whose commit outcome is unknown.
final class SetupUnknown extends SetupState {
  /// A setup whose `COMMIT` reply was lost.
  const SetupUnknown();
}

/// State 3: setup completed for [rotation].
final class SetupDone extends SetupState {
  /// Setup completed and seen for [rotation].
  const SetupDone(this.rotation);

  /// The rotation the last completed setup recorded.
  final int rotation;
}

/// What a process remembers of its setups (D17).
final class SetupMemory {
  /// The current state.
  SetupState state = const SetupNotDone();

  /// The token this start found at its first guarded read, which the start
  /// must replace; null when none existed or this is a rerun.
  TokenWrite? predecessor;

  var _predecessorRead = false;

  /// Writes whose commit this process did not see.
  final attempts = <TokenWrite>[];

  /// Whether this start still has to replace its predecessor; met only by a
  /// setup commit the process saw.
  bool startObligation = true;

  /// Records what one attempt did (D17): a seen commit completes setup for
  /// its rotation; a known rollback changes nothing; an unknown outcome keeps
  /// the attempt's write as possibly its own.
  void record(SetupOutcome outcome, {TokenWrite? write}) {
    switch (outcome) {
      case SetupCommitted(:final rotation):
        state = SetupDone(rotation);
        attempts.clear();
        startObligation = false;
        predecessor = null;
      case SetupOutcomeUnknown():
        if (write != null) attempts.add(write);
        state = const SetupUnknown();
      case SetupMismatch() || SetupRolledBack():
        break;
    }
  }

  /// Whether a matching read of [read] needs a guarded setup now; records
  /// the rotation as set up when state 3 needs nothing (D17, D24).
  bool needsSetup(KeyRead read) {
    final rotation = read.row!.rotation;
    switch (state) {
      case SetupNotDone() || SetupUnknown():
        return true;
      case SetupDone(rotation: final done) when done == rotation:
        return false;
      case SetupDone():
        if (read.adminExists || read.liveTokenRotation == rotation) {
          state = SetupDone(rotation);
          return false;
        }
        return true;
    }
  }

  /// Whether setup holds for the rotation of the last matching read.
  bool satisfiedFor(int rotation) => switch (state) {
    SetupDone(rotation: final done) => done == rotation,
    _ => false,
  };
}

/// What one setup attempt did.
sealed class SetupOutcome {
  const SetupOutcome();
}

/// Setup committed and the process saw the commit.
final class SetupCommitted extends SetupOutcome {
  /// A seen commit for [rotation].
  const SetupCommitted({
    required this.rotation,
    required this.token,
    required this.adminExists,
  });

  /// The rotation read under the guard.
  final int rotation;

  /// The token written, or null when none was.
  final FirstAdminToken? token;

  /// Whether an admin exists.
  final bool adminExists;
}

/// The key check read under the guard did not match; nothing changed.
final class SetupMismatch extends SetupOutcome {
  /// A mismatch under the guard.
  const SetupMismatch({required this.origin});

  /// Whether the origin, rather than the key, differs.
  final bool origin;
}

/// The attempt failed before `COMMIT`; it rolled back.
final class SetupRolledBack extends SetupOutcome {
  /// A known rollback, for [reason].
  const SetupRolledBack(this.reason);

  /// The failure class, for the log.
  final String reason;
}

/// The `COMMIT` was sent and its reply lost; the outcome is unknown.
final class SetupOutcomeUnknown extends SetupOutcome {
  /// An unknown outcome, for [reason].
  const SetupOutcomeUnknown(this.reason);

  /// The failure class, for the log.
  final String reason;
}

/// What the guarded part of setup decided, before its commit.
sealed class GuardedSetup {
  const GuardedSetup();
}

/// Write nothing; [adminExists] says why.
final class SetupNoWrite extends GuardedSetup {
  /// No write for [rotation].
  const SetupNoWrite({required this.rotation, required this.adminExists});

  /// The rotation read under the guard.
  final int rotation;

  /// Whether an admin exists.
  final bool adminExists;
}

/// [token] was written as [write] under [rotation].
final class SetupWrote extends GuardedSetup {
  /// A token write.
  const SetupWrote({
    required this.rotation,
    required this.token,
    required this.write,
  });

  /// The rotation read under the guard.
  final int rotation;

  /// The token written.
  final FirstAdminToken token;

  /// Its generation and writer id.
  final TokenWrite write;
}

/// The key check differed under the guard.
final class SetupKeyDiffers extends GuardedSetup {
  /// A mismatch of the key or the [origin].
  const SetupKeyDiffers({required this.origin});

  /// Whether the origin, rather than the key, differs.
  final bool origin;
}

/// Writes a new token, bumps the generation and clears the claim; keeps the
/// rate counters.
Future<TokenWrite> writeFirstAdminToken(
  SqlTx tx,
  FirstAdminToken token,
  int rotation, [
  Random? random,
]) async {
  final source = random ?? Random.secure();
  final writerId = Uint8List.fromList([
    for (var i = 0; i < 16; i++) source.nextInt(256),
  ]);
  final rows = await tx.query(
    '''
    UPDATE first_admin SET "tokenDigest" = @digest,
      generation = generation + 1, "tokenRotation" = @rotation,
      "tokenWriterId" = @writer, "claimId" = NULL, "claimEmail" = NULL,
      "claimHmac" = NULL, "claimExpiresAt" = NULL, "claimWrongTries" = 0
    WHERE slot = 1
    RETURNING generation
    ''',
    {'digest': token.digest, 'rotation': rotation, 'writer': writerId},
  );
  return (generation: rows.single[0]! as int, writerId: writerId);
}

/// The guarded part of one setup attempt, inside its transaction: the
/// bootstrap lock and the guard within one [allowance], the key check again
/// under the guard, then the token rule of D17 for [memory]'s state.
///
/// [elapsed] reads the process clock, to share the allowance between the two
/// waits. [afterLocks] runs once both locks are held (a test hook).
Future<GuardedSetup> guardedSetup(
  SqlTx tx,
  AccessKeys keys,
  SetupMemory memory, {
  required Duration Function() elapsed,
  Duration allowance = setupLockAllowance,
  Future<void> Function(SqlTx tx)? afterLocks,
}) async {
  await tx.query(
    "SET LOCAL statement_timeout = '${setupLimit.inMilliseconds}'",
  );
  await tx.query("SET LOCAL lock_timeout = '${allowance.inMilliseconds}'");
  final start = elapsed();
  // On a place connection each batch installs its own limits; the cap keeps
  // the allowance's unspent part in force for the two waits (D28).
  await withLockCap(allowance, () => takeBootstrapLock(tx));
  final left = allowance - (elapsed() - start);
  final cap = Duration(milliseconds: max(1, left.inMilliseconds));
  await tx.query("SET LOCAL lock_timeout = '${cap.inMilliseconds}'");
  final guard = await withLockCap(
    cap,
    () => tx.query('''
    SELECT generation, "tokenDigest" IS NOT NULL, "tokenRotation",
      "tokenWriterId"
    FROM first_admin WHERE slot = 1 FOR UPDATE
    '''),
  );
  await afterLocks?.call(tx);
  final row = await readKeyCheck(tx, lock: 'FOR SHARE');
  if (row == null || guard.isEmpty) {
    throw StateError('the access rows do not exist');
  }
  if (row.keyDiffers(keys) || row.originDiffers(keys)) {
    return SetupKeyDiffers(origin: !row.keyDiffers(keys));
  }
  final admin = await tx.query('''
    SELECT EXISTS (SELECT 1 FROM person WHERE role = 'admin' AND state = 'active')
    ''');
  if (admin.single[0]! as bool) {
    return SetupNoWrite(rotation: row.rotation, adminExists: true);
  }
  final [generation, hasToken, tokenRotation, writer] = guard.single;
  final rowWrite = (hasToken! as bool) && writer != null
      ? (generation: generation! as int, writerId: _toBytes(writer))
      : null;
  if (memory.state is SetupNotDone && !memory._predecessorRead) {
    memory._predecessorRead = true;
    memory.predecessor = rowWrite;
  }
  // Only an attempt equal to the row can still become current.
  memory.attempts.removeWhere(
    (attempt) => rowWrite == null || !_same(attempt, rowWrite),
  );
  final live = (hasToken as bool) && tokenRotation == row.rotation;
  final write = switch (memory.state) {
    // (a) a start whose predecessor is still the row, (b) one of its own
    // unseen attempts, (c) otherwise only when no live token exists.
    SetupNotDone() || SetupUnknown() =>
      (memory.startObligation && _sameOrNone(memory.predecessor, rowWrite)) ||
          memory.attempts.isNotEmpty ||
          !live,
    SetupDone() => !live,
  };
  if (!write) return SetupNoWrite(rotation: row.rotation, adminExists: false);
  final token = FirstAdminToken.generate();
  final written = await writeFirstAdminToken(tx, token, row.rotation);
  return SetupWrote(rotation: row.rotation, token: token, write: written);
}

bool _same(TokenWrite a, TokenWrite b) =>
    a.generation == b.generation && _sameBytes(a.writerId, b.writerId);

bool _sameOrNone(TokenWrite? a, TokenWrite? b) => switch ((a, b)) {
  (null, null) => true,
  (final a?, final b?) => _same(a, b),
  _ => false,
};

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Uint8List _toBytes(Object value) => switch (value) {
  final Uint8List bytes => bytes,
  final ByteData data => data.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  ),
  final List<int> list => Uint8List.fromList(list),
  _ => throw StateError('expected bytes'),
};
