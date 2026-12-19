/// The service key check, its row and the bootstrap lock (D18, D29).
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'session_secret.dart';

/// The key of the one transaction-scoped advisory lock that row creation,
/// setup, both reset forms and the token command take first (D18).
const bootstrapLockKey = 0x436f72726c426f6f;

/// The passwords key of the service secret.
const serviceSecretKey = 'serviceSecret';

/// The fewest characters a service secret may have (D29).
const serviceSecretMinLength = 32;

/// Why [secret] cannot be used, naming the key and never the value, or null
/// when it can.
String? serviceSecretProblem(String? secret) {
  if (secret == null || secret.isEmpty) {
    return 'the service secret `$serviceSecretKey` is not set; set it in '
        'config/passwords.yaml or SERVERPOD_SERVICE_SECRET';
  }
  if (secret.length < serviceSecretMinLength) {
    return 'the service secret `$serviceSecretKey` has fewer than '
        '$serviceSecretMinLength characters';
  }
  return null;
}

/// The key-check HMAC of [secret]: a fixed label under the derived key.
Uint8List keyCheckHmac(String secret) => Uint8List.fromList(
  Hmac(
    sha256,
    derivedAccessKey(secret),
  ).convert(utf8.encode('correlia key check v1')).bytes,
);

/// A fresh installation id: 128 secure random bits as 32 lowercase hex
/// digits. Not a secret.
String newInstallationId([Random? random]) {
  final source = random ?? Random.secure();
  return [
    for (var i = 0; i < 16; i++)
      source.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// Runs statements inside one database transaction.
abstract interface class SqlTx {
  /// Runs [sql] with named [parameters] (`@name`) and returns its rows.
  Future<List<List<Object?>>> query(
    String sql, [
    Map<String, Object?> parameters,
  ]);
}

/// What this process or command holds: its key-check HMAC and, for an api
/// or all process and every command, its configured console origin.
final class AccessKeys {
  /// Keys from [secret] and [origin].
  AccessKeys.fromSecret(String secret, this.origin)
    : hmac = keyCheckHmac(secret);

  /// Keys with a given [hmac].
  const AccessKeys(this.hmac, this.origin);

  /// The key-check HMAC of the service secret.
  final Uint8List hmac;

  /// The configured console origin.
  final String origin;
}

/// The one key-check row.
final class KeyCheckRow {
  /// A row as read.
  const KeyCheckRow({
    required this.hmac,
    required this.rotation,
    required this.origin,
    required this.installationId,
  });

  /// The recorded key-check HMAC.
  final Uint8List hmac;

  /// The rotation number, raised by every reset.
  final int rotation;

  /// The installation's console origin.
  final String origin;

  /// The installation id.
  final String installationId;

  /// Whether [keys] differ from this row in their key.
  bool keyDiffers(AccessKeys keys) => !_sameBytes(hmac, keys.hmac);

  /// Whether [keys] differ from this row in their origin.
  bool originDiffers(AccessKeys keys) => origin != keys.origin;
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

const _rowColumns = '"checkHmac", rotation, "consoleOrigin", "installationId"';

KeyCheckRow _row(List<Object?> row) => KeyCheckRow(
  hmac: _bytes(row[0]),
  rotation: row[1]! as int,
  origin: row[2]! as String,
  installationId: row[3]! as String,
);

Uint8List _bytes(Object? value) => switch (value) {
  final Uint8List bytes => bytes,
  final ByteData data => data.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  ),
  final List<int> list => Uint8List.fromList(list),
  _ => throw StateError('expected bytes, got ${value.runtimeType}'),
};

/// Reads the key-check row, locking it with [lock] (`FOR SHARE` or
/// `FOR UPDATE`) when given. Null when no api process has created it.
Future<KeyCheckRow?> readKeyCheck(SqlTx tx, {String lock = ''}) async {
  final rows = await tx.query(
    'SELECT $_rowColumns FROM access_key_check WHERE slot = 1 $lock',
  );
  return rows.isEmpty ? null : _row(rows.single);
}

/// Takes the bootstrap lock for the rest of the transaction (D18).
Future<void> takeBootstrapLock(SqlTx tx) => tx.query(
  'SELECT pg_advisory_xact_lock(@key)',
  {'key': bootstrapLockKey},
);

/// Creates the key-check and first-admin rows when they do not exist, under
/// the bootstrap lock, and returns the key-check row now in force: this
/// process's when its insert won, else the winner's (D18, D29).
Future<KeyCheckRow> createAccessRows(SqlTx tx, AccessKeys keys) async {
  await takeBootstrapLock(tx);
  await tx.query(
    '''
    INSERT INTO access_key_check (slot, $_rowColumns)
    VALUES (1, @hmac, 1, @origin, @installation)
    ON CONFLICT (slot) DO NOTHING
    ''',
    {
      'hmac': keys.hmac,
      'origin': keys.origin,
      'installation': newInstallationId(),
    },
  );
  await tx.query('''
    INSERT INTO first_admin (slot, generation, "tokenRotation",
      "claimChallenge", "claimWrongTries", "claimHourCount")
    VALUES (1, 0, 0, 0, 0, 0)
    ON CONFLICT (slot) DO NOTHING
    ''');
  return (await readKeyCheck(tx))!;
}

/// One periodic key read: the row, and the facts setup needs without a
/// lock (D17).
final class KeyRead {
  /// What one read found.
  const KeyRead({
    required this.row,
    required this.adminExists,
    required this.liveTokenRotation,
  });

  /// The key-check row, or null when none exists yet.
  final KeyCheckRow? row;

  /// Whether an active admin exists.
  final bool adminExists;

  /// The rotation of the live first-admin token, or null when none is live.
  final int? liveTokenRotation;
}

/// Reads the key check, whether an admin exists and the live token's
/// rotation, in one statement and without locks.
Future<KeyRead> readKeyState(SqlTx tx) async {
  final rows = await tx.query('''
    SELECT k."checkHmac", k.rotation, k."consoleOrigin", k."installationId",
      EXISTS (SELECT 1 FROM person WHERE role = 'admin' AND state = 'active'),
      (SELECT "tokenRotation" FROM first_admin
        WHERE slot = 1 AND "tokenDigest" IS NOT NULL)
    FROM (SELECT 1) one
    LEFT JOIN access_key_check k ON k.slot = 1
    ''');
  final row = rows.single;
  return KeyRead(
    row: row[0] == null ? null : _row(row),
    adminExists: row[4]! as bool,
    liveTokenRotation: row[5] as int?,
  );
}

/// What a reset may replace (D29's table).
final class ResetFlags {
  /// The flags given.
  const ResetFlags({
    this.newServiceSecret = false,
    this.newConsoleOrigin = false,
  });

  /// `--accept-new-service-secret`.
  final bool newServiceSecret;

  /// `--accept-new-console-origin`.
  final bool newConsoleOrigin;
}

/// What a reset did.
sealed class ResetOutcome {
  const ResetOutcome();
}

/// The reset committed its changes.
final class ResetDone extends ResetOutcome {
  /// A reset that ended [endedSessions] sessions.
  const ResetDone({required this.endedSessions, required this.rotation});

  /// How many live sessions it ended.
  final int endedSessions;

  /// The rotation it recorded, or null when no key-check row exists.
  final int? rotation;
}

/// The reset found a mismatch its flags do not accept and changed nothing.
final class ResetRefused extends ResetOutcome {
  /// A refusal for a differing key and/or origin.
  const ResetRefused({required this.keyDiffers, required this.originDiffers});

  /// Whether the key differs and the flag was not given.
  final bool keyDiffers;

  /// Whether the origin differs and the flag was not given.
  final bool originDiffers;

  /// What differs, without a value of the secret, naming the recorded
  /// origin when it differs. A [reset] names its flags;
  /// another command names the setting to align.
  String describe(KeyCheckRow row, AccessKeys keys, {bool reset = true}) => [
    if (keyDiffers)
      'the service secret does not match the key check '
          '${reset ? '(run with --accept-new-service-secret to record it)' : '(use the serviceSecret the api processes use)'}',
    if (originDiffers)
      "the console origin ${keys.origin} differs from the installation's "
          '${row.origin} '
          '${reset ? '(run with --accept-new-console-origin to record it)' : '(use the allowedOrigins entry the api processes use)'}',
  ].join('; ');
}

/// `access end-all-sessions`: ends every live session, voids every code and
/// the claim, raises the rotation and records one event, in the lock order
/// of D18; refuses a mismatch its [flags] do not accept, changing nothing.
///
/// The caller rolls the transaction back on [ResetRefused].
Future<(ResetOutcome, KeyCheckRow?)> resetAccess(
  SqlTx tx,
  AccessKeys keys,
  ResetFlags flags,
) async {
  await takeBootstrapLock(tx);
  final guard = await tx.query(
    'SELECT generation FROM first_admin WHERE slot = 1 FOR UPDATE',
  );
  await tx.query('''
    SELECT id FROM person WHERE state IN ('invited', 'active')
    ORDER BY id FOR UPDATE
    ''');
  await tx.query('''
    SELECT s.id FROM person_session s
    JOIN person p ON p.id = s."personId"
    WHERE s."endedAt" IS NULL AND p.state IN ('invited', 'active')
    ORDER BY s.id FOR UPDATE OF s
    ''');
  final row = await readKeyCheck(tx, lock: 'FOR UPDATE');
  if (row != null) {
    final keyDiffers = row.keyDiffers(keys) && !flags.newServiceSecret;
    final originDiffers = row.originDiffers(keys) && !flags.newConsoleOrigin;
    if (keyDiffers || originDiffers) {
      return (
        ResetRefused(keyDiffers: keyDiffers, originDiffers: originDiffers),
        row,
      );
    }
  }
  final ended = await tx.query('''
    UPDATE person_session SET "endedAt" = correlia_now(), "endReason" = 'reset'
    WHERE "endedAt" IS NULL
    RETURNING id
    ''');
  await tx.query('DELETE FROM sign_in_code');
  final rotation = row == null ? null : row.rotation + 1;
  if (guard.isNotEmpty) {
    await tx.query(
      '''
      UPDATE first_admin SET "claimId" = NULL, "claimEmail" = NULL,
        "claimHmac" = NULL, "claimExpiresAt" = NULL, "claimWrongTries" = 0,
        "tokenDigest" = CASE WHEN @voidToken THEN NULL ELSE "tokenDigest" END,
        "tokenWriterId" = CASE WHEN @voidToken THEN NULL ELSE "tokenWriterId" END,
        "tokenRotation" = CASE
          WHEN @voidToken OR @rotation::int IS NULL THEN "tokenRotation"
          ELSE @rotation::int END
      WHERE slot = 1
      ''',
      {'voidToken': flags.newServiceSecret, 'rotation': rotation},
    );
  }
  if (row != null) {
    await tx.query(
      '''
      UPDATE access_key_check SET rotation = rotation + 1,
        "checkHmac" = CASE WHEN @newKey THEN @hmac ELSE "checkHmac" END,
        "consoleOrigin" = CASE WHEN @newOrigin THEN @origin
          ELSE "consoleOrigin" END
      WHERE slot = 1
      ''',
      {
        'newKey': flags.newServiceSecret,
        'hmac': keys.hmac,
        'newOrigin': flags.newConsoleOrigin,
        'origin': keys.origin,
      },
    );
  }
  await tx.query(
    '''
    INSERT INTO access_event ("occurredAt", kind, "actorRef", "eventCount",
      detail)
    VALUES (correlia_now(), 'reset', 'command', @count, @detail)
    ''',
    {
      'count': ended.length,
      'detail': [
        if (flags.newServiceSecret) 'new_service_secret',
        if (flags.newConsoleOrigin) 'new_console_origin',
      ].join(','),
    },
  );
  return (
    ResetDone(endedSessions: ended.length, rotation: rotation),
    row == null ? null : await readKeyCheck(tx),
  );
}

/// What a command finds when it compares its keys with the key check
/// (D29's table).
sealed class KeyGate {
  const KeyGate();
}

/// The key check matches the command's key and origin.
final class KeyGateOpen extends KeyGate {
  /// A match with [row].
  const KeyGateOpen(this.row);

  /// The key-check row in force.
  final KeyCheckRow row;
}

/// No api process has created the key check yet.
final class KeyGateNoRow extends KeyGate {
  /// No row.
  const KeyGateNoRow();
}

/// The key check differs from the command's key, origin or both.
final class KeyGateDiffers extends KeyGate {
  /// A mismatch with [row].
  const KeyGateDiffers(this.row, this.refusal);

  /// The key-check row in force.
  final KeyCheckRow row;

  /// Which parts differ.
  final ResetRefused refusal;
}

/// Compares [keys] with the key check, holding it `FOR SHARE` for the rest
/// of the transaction, so no reset can change it before the command commits.
Future<KeyGate> checkKeyGate(SqlTx tx, AccessKeys keys) async {
  final row = await readKeyCheck(tx, lock: 'FOR SHARE');
  if (row == null) return const KeyGateNoRow();
  if (row.keyDiffers(keys) || row.originDiffers(keys)) {
    return KeyGateDiffers(
      row,
      ResetRefused(
        keyDiffers: row.keyDiffers(keys),
        originDiffers: row.originDiffers(keys),
      ),
    );
  }
  return KeyGateOpen(row);
}
