/// Sign-in codes: requests, entries, their limits and the guessing budget
/// (D4, D5, D16, D18, D22).
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'first_admin_setup.dart';
import 'key_check.dart';
import 'pg_places.dart';
import 'key_watch.dart';
import 'session_secret.dart';
import 'session_store.dart';
import 'sign_in_address.dart';

/// How long a code works after it is made.
const codeLifetime = Duration(minutes: 10);

/// How many wrong entries end a code.
const codeTries = 5;

/// The least time between two accepted requests of one person.
const requestSpacing = Duration(minutes: 1);

/// How many requests of one person are accepted in an hour window.
const requestsPerHour = 5;

/// The length of a person's request window.
const requestWindow = Duration(hours: 1);

/// How many failed entries the server charges in one guessing window.
const guessBudget = 100;

/// The length of a guessing window.
const guessWindow = Duration(minutes: 10);

/// The length of the server's mail window.
const mailWindow = Duration(hours: 1);

/// The server's code mails per hour window when the setting names none.
const defaultMailPerHour = 2000;

/// The most live sessions one person may have.
const sessionsPerPerson = 20;

/// The budget row of the server's code mails.
const mailBudgetName = 'sign_in_mail';

/// The budget row that sign-in and claim entries share.
const guessBudgetName = 'guess';

/// The answer to an ordinary code request or entry, and the call's deadline,
/// when no other is given (D28).
const signInDeadline = Duration(seconds: 5);

/// The kind of a code: an ordinary sign-in code or a first-admin claim.
enum CodeKind {
  /// A person's sign-in code.
  signIn('sign-in'),

  /// The first-admin claim's code.
  claim('claim');

  const CodeKind(this.label);

  /// The kind's label in the digest.
  final String label;
}

/// The stored digest of [code]: HMAC-SHA256 under [codeKey], the key
/// derived from the service secret, over the kind, the person or claim id,
/// the challenge number and the code, joined by `:` (D22).
Uint8List codeDigest(
  List<int> codeKey, {
  required CodeKind kind,
  required int owner,
  required int challenge,
  required String code,
}) => Uint8List.fromList(
  Hmac(
    sha256,
    codeKey,
  ).convert(utf8.encode('${kind.label}:$owner:$challenge:$code')).bytes,
);

/// Draws six-digit codes.
// ignore: one_member_abstracts
abstract interface class CodeSource {
  /// One code of six digits, uniformly drawn.
  String draw();
}

/// Codes from [Random.secure].
final class SecureCodeSource implements CodeSource {
  /// A source over a secure generator.
  SecureCodeSource() : _random = Random.secure();

  final Random _random;

  @override
  String draw() => _random.nextInt(1000000).toString().padLeft(6, '0');
}

/// The process's mail queue, as a code request sees it (D16).
// ignore: one_member_abstracts
abstract interface class MailQueue {
  /// Reserves one slot, or null when the queue is full.
  MailSlot? reserve();
}

/// One reserved place in the mail queue.
abstract interface class MailSlot {
  /// Hands the slot the mail of [code] to [address].
  void send(String address, String code);

  /// Gives the slot back unused.
  void release();
}

/// Where an ordinary request or entry has got to, for the test hook.
enum SignInStep {
  /// Before the first, lock-free key read.
  keyRead,

  /// Before the address lookup, which locks a known person.
  addressLookup,

  /// Before the locked key read.
  keyLock,

  /// Before the budget lock.
  budgetLock,

  /// Before a first-admin call locks the guard row.
  guardLock,
}

/// A test hook that runs before each [SignInStep] inside the transaction.
typedef SignInProbe = Future<void> Function(SignInStep step, SqlTx tx);

/// The answer to a code request.
sealed class RequestAnswer {
  const RequestAnswer();
}

/// The ordinary answer, the same for every address and every failure after
/// address-dependent work began (D5).
final class RequestAnswered extends RequestAnswer {
  /// The ordinary answer.
  const RequestAnswered();
}

/// The address is not an address: `invalid_input`, before any database
/// work.
final class RequestInvalid extends RequestAnswer {
  /// An out-of-shape address.
  const RequestInvalid();
}

/// No sign-in mail setting exists: `mail_not_configured`.
final class RequestMailNotConfigured extends RequestAnswer {
  /// No mail setting.
  const RequestMailNotConfigured();
}

/// The first key read did not match or failed: HTTP 503.
final class RequestUnavailable extends RequestAnswer {
  /// Unavailable.
  const RequestUnavailable();
}

/// A first-admin token that is wrong, replaced or ended: `token_refused`
/// (D17, D22). Ordinary requests never give it.
final class RequestTokenRefused extends RequestAnswer {
  /// Refused token.
  const RequestTokenRefused();
}

/// The answer to a code entry.
sealed class EntryAnswer {
  const EntryAnswer();
}

/// The code signed the person in; [secret] goes in the reply's cookie.
final class EntrySignedIn extends EntryAnswer {
  /// A new session.
  const EntrySignedIn({
    required this.personId,
    required this.email,
    required this.role,
    required this.handle,
    required this.installationId,
    required this.secret,
    this.endedOthers = false,
  });

  /// The person.
  final int personId;

  /// Their stored address.
  final String email;

  /// Their stored role.
  final String role;

  /// The new session's public handle.
  final String handle;

  /// The installation's id.
  final String installationId;

  /// The new session's secret, for the cookie only.
  final String secret;

  /// Whether the sign-in ended the person's least recently used sessions
  /// to stay within [sessionsPerPerson], so their streams need a recheck.
  final bool endedOthers;
}

/// `code_refused`, for every failure after the first key read (D5, D22).
final class EntryRefused extends EntryAnswer {
  /// Refused.
  const EntryRefused();
}

/// The address is not an address: `invalid_input`, uncharged.
final class EntryInvalid extends EntryAnswer {
  /// An out-of-shape address.
  const EntryInvalid();
}

/// The first key read did not match or failed: HTTP 503.
final class EntryUnavailable extends EntryAnswer {
  /// Unavailable.
  const EntryUnavailable();
}

/// A first-admin token that is wrong, replaced or ended: `token_refused`
/// (D17, D22). Ordinary entries never give it.
final class EntryTokenRefused extends EntryAnswer {
  /// Refused token.
  const EntryTokenRefused();
}

/// Why a transaction is rolled back on purpose.
final class _Rollback implements Exception {
  const _Rollback(this.reason);

  final String reason;

  @override
  String toString() => reason;
}

final _digits = RegExp(r'^[0-9]{6}$');

/// Ordinary sign-in: code requests and code entries.
final class SignInService {
  /// The service of a process holding [keys], with codes keyed by
  /// [codeKey] (the key derived from the service secret).
  ///
  /// [mail] is null when no sign-in mail setting exists. [onMismatch] hears
  /// every key or origin mismatch a transaction finds (D29). [clock] is the
  /// process clock the [deadline] is measured on.
  SignInService({
    required this.keys,
    required List<int> codeKey,
    required this.transact,
    required this.mail,
    required this.log,
    this.maxPerHour = defaultMailPerHour,
    CodeSource? codes,
    this.onMismatch,
    this.deadline = signInDeadline,
    Duration Function()? clock,
    this.probe,
  }) : _codeKey = List.unmodifiable(codeKey),
       codes = codes ?? SecureCodeSource(),
       _clock = clock ?? (Stopwatch()..start()).elapsedFunction;

  /// This process's key-check HMAC and console origin.
  final AccessKeys keys;
  final List<int> _codeKey;

  /// Runs one transaction on a write place.
  final Transact transact;

  /// The mail queue, or null without a mail setting.
  final MailQueue? mail;

  /// Writes one log line; never given an address or a code.
  final void Function(String line) log;

  /// The server's code mails per hour window.
  final int maxPerHour;

  /// Where codes come from.
  final CodeSource codes;

  /// Hears a key (`origin: false`) or origin mismatch.
  final void Function({required bool origin, String? recorded})? onMismatch;

  /// Each call's deadline.
  final Duration deadline;
  final Duration Function() _clock;

  /// The test hook, run before each step.
  final SignInProbe? probe;

  DateTime? _spentLogged;

  /// Asks for a code for [rawAddress].
  Future<RequestAnswer> requestCode(String rawAddress) async {
    final address = parseAddress(rawAddress);
    if (address == null) return const RequestInvalid();
    final queue = mail;
    if (queue == null) return const RequestMailNotConfigured();
    final started = _clock();
    MailSlot? slot;
    String? code;
    var keyChecked = false;
    final result = await transact<void>((tx) async {
      await _firstKeyRead(tx, started);
      keyChecked = true;
      slot = queue.reserve();
      if (slot == null) throw const _Rollback('mail_queue_full');
      code = await _request(tx, address, started);
    });
    switch (result) {
      case TxCommitted() when code != null:
        slot!.send(address, code!);
        return const RequestAnswered();
      case TxCommitted():
        slot?.release();
        return const RequestAnswered();
      // Until the first key read has passed, every failure (admission, a
      // refused connection, the read itself) is 503 (D5).
      case TxRolledBack(:final error) || TxUnknown(:final error)
          when !keyChecked || notAdmitted(error):
        slot?.release();
        log('Sign-in code request refused: ${_class(error)}');
        return const RequestUnavailable();
      case TxRolledBack(error: _Rollback(reason: 'mail_queue_full')):
        log('Sign-in code request not taken: the mail queue is full');
        return const RequestAnswered();
      case TxRolledBack(error: _Rollback(reason: 'mail_limit')):
        slot?.release();
        log(
          'Sign-in mail limit reached: code requests send no mail until the '
          "server's hour window ends",
        );
        return const RequestAnswered();
      case TxRolledBack(error: _Rollback(reason: 'person_limit')):
        slot?.release();
        return const RequestAnswered();
      case TxRolledBack(:final error):
        slot?.release();
        log('Sign-in code request rolled back: ${_class(error)}');
        return const RequestAnswered();
      case TxUnknown(:final error):
        slot?.release();
        log('Sign-in code request outcome unknown: ${_class(error)}');
        return const RequestAnswered();
    }
  }

  /// Exchanges [rawCode] for a session of [rawAddress]; [userAgent] gives
  /// the session's browser label.
  Future<EntryAnswer> enterCode(
    String rawAddress,
    String rawCode, {
    String? userAgent,
  }) async {
    final address = parseAddress(rawAddress);
    if (address == null) return const EntryInvalid();
    final code = rawCode.trim();
    final started = _clock();
    var keyChecked = false;
    final result = await transact<EntryAnswer>((tx) async {
      await _firstKeyRead(tx, started);
      keyChecked = true;
      return _entry(tx, address, code, userAgent, started);
    });
    switch (result) {
      case TxCommitted(:final value):
        return value;
      // Until the first key read has passed, every failure is 503 (D5).
      case TxRolledBack(:final error) || TxUnknown(:final error)
          when !keyChecked || notAdmitted(error):
        log('Sign-in code entry refused: ${_class(error)}');
        return const EntryUnavailable();
      case TxRolledBack(error: _Rollback(reason: 'budget_spent')):
        return const EntryRefused();
      case TxRolledBack(:final error):
        log('Sign-in code entry rolled back: ${_class(error)}');
        return const EntryRefused();
      case TxUnknown(:final error):
        log('Sign-in code entry outcome unknown: ${_class(error)}');
        return const EntryRefused();
    }
  }

  /// Asks for a first-admin claim code for [rawAddress] with the setup
  /// token [rawToken] (D17).
  ///
  /// A wrong, replaced or ended token answers `token_refused`; an accepted
  /// request replaces the claim and its code; a request over the claims'
  /// shared limit gets the ordinary answer and changes nothing.
  Future<RequestAnswer> requestClaim(String rawToken, String rawAddress) async {
    final token = parseFirstAdminToken(rawToken);
    final address = parseAddress(rawAddress);
    if (token == null || address == null) return const RequestInvalid();
    final queue = mail;
    if (queue == null) return const RequestMailNotConfigured();
    final digest = sha256.convert(token).bytes;
    final started = _clock();
    MailSlot? slot;
    String? code;
    final result = await transact<void>((tx) async {
      await _firstKeyRead(tx, started);
      await _lockClaim(tx, digest, started);
      slot = queue.reserve();
      if (slot == null) throw const _Rollback('mail_queue_full');
      code = await _claimRequest(tx, address, started);
    });
    switch (result) {
      case TxCommitted() when code != null:
        slot!.send(address, code!);
        return const RequestAnswered();
      case TxCommitted():
        slot?.release();
        return const RequestAnswered();
      case TxRolledBack(error: _Rollback(reason: 'token_refused')):
        return const RequestTokenRefused();
      case TxRolledBack(error: _Rollback(reason: 'mail_queue_full')):
        log('First-admin code request not taken: the mail queue is full');
        return const RequestAnswered();
      case TxRolledBack(error: _Rollback(reason: 'mail_limit')):
        slot?.release();
        log(
          'Sign-in mail limit reached: code requests send no mail until the '
          "server's hour window ends",
        );
        return const RequestAnswered();
      case TxRolledBack(error: _Rollback(reason: 'claim_limit')):
        slot?.release();
        return const RequestAnswered();
      case TxRolledBack(:final error):
        // A key or origin mismatch under the guard, a lock or deadline
        // failure: HTTP 503, nothing changed (D22).
        slot?.release();
        log('First-admin code request refused: ${_class(error)}');
        return const RequestUnavailable();
      case TxUnknown(:final error):
        slot?.release();
        log('First-admin code request outcome unknown: ${_class(error)}');
        return const RequestUnavailable();
    }
  }

  /// Exchanges the claim's [rawCode] for the first admin's session, with
  /// [rawToken] and [rawAddress] (D17, D22).
  ///
  /// Success makes the claim's stored address an active admin, starts their
  /// session and ends the token, in one transaction.
  Future<EntryAnswer> enterClaim(
    String rawToken,
    String rawAddress,
    String rawCode, {
    String? userAgent,
  }) async {
    final token = parseFirstAdminToken(rawToken);
    final address = parseAddress(rawAddress);
    if (token == null || address == null) return const EntryInvalid();
    final digest = sha256.convert(token).bytes;
    final code = rawCode.trim();
    final started = _clock();
    final result = await transact<EntryAnswer>((tx) async {
      await _firstKeyRead(tx, started);
      return _claimEntry(tx, digest, address, code, userAgent, started);
    });
    switch (result) {
      case TxCommitted(:final value):
        return value;
      case TxRolledBack(error: _Rollback(reason: 'budget_spent')):
        return const EntryRefused();
      case TxRolledBack(:final error):
        log('First-admin code entry refused: ${_class(error)}');
        return const EntryUnavailable();
      case TxUnknown(:final error):
        log('First-admin code entry outcome unknown: ${_class(error)}');
        return const EntryUnavailable();
    }
  }

  static String _class(Object error) =>
      error is _Rollback ? error.reason : accessErrorClass(error);

  Future<void> _step(SignInStep step, SqlTx tx, Duration started) async {
    await probe?.call(step, tx);
    final left = deadline - (_clock() - started);
    if (left < const Duration(milliseconds: 2)) {
      throw const _Rollback('deadline');
    }
    final ms = left.inMilliseconds;
    await tx.query(
      "SELECT set_config('statement_timeout', @s, true), "
      "set_config('lock_timeout', @l, true)",
      {'s': '$ms', 'l': '${ms - 1}'},
    );
  }

  /// The one key decision before the address matters (D5).
  Future<void> _firstKeyRead(SqlTx tx, Duration started) async {
    try {
      await _step(SignInStep.keyRead, tx, started);
      final row = await readKeyCheck(tx);
      _compare(row);
    } on _Rollback {
      rethrow;
    } on Object catch (error) {
      throw _Rollback('key_read_failed: ${accessErrorClass(error)}');
    }
  }

  /// The key check under its `FOR SHARE` lock (D18).
  Future<KeyCheckRow> _lockedKeyRead(SqlTx tx, Duration started) async {
    await _step(SignInStep.keyLock, tx, started);
    return _compare(await readKeyCheck(tx, lock: 'FOR SHARE'));
  }

  KeyCheckRow _compare(KeyCheckRow? row) {
    if (row == null || row.keyDiffers(keys)) {
      onMismatch?.call(origin: false);
      throw const _Rollback('key_mismatch');
    }
    if (row.originDiffers(keys)) {
      onMismatch?.call(origin: true, recorded: row.origin);
      throw const _Rollback('origin_mismatch');
    }
    return row;
  }

  Future<void> _lockBudget(SqlTx tx, String name, Duration started) async {
    await _step(SignInStep.budgetLock, tx, started);
    await tx.query(
      '''
      INSERT INTO access_budget (name, "windowStart", used)
      VALUES (@name, correlia_now() AT TIME ZONE 'UTC', 0)
      ON CONFLICT (name) DO NOTHING
      ''',
      {'name': name},
    );
    await tx.query(
      'SELECT used FROM access_budget WHERE name = @name FOR UPDATE',
      {'name': name},
    );
  }

  /// Charges one unit to budget [name] whose window is [window], at [now].
  static Future<void> _charge(
    SqlTx tx,
    String name,
    Duration window,
    DateTime now,
  ) => tx.query(
    '''
    UPDATE access_budget SET
      "windowStart" = CASE WHEN used = 0
        OR "windowStart" + make_interval(secs => @window) <= (@now::timestamptz AT TIME ZONE 'UTC')
        THEN (@now::timestamptz AT TIME ZONE 'UTC') ELSE "windowStart" END,
      used = CASE WHEN used = 0
        OR "windowStart" + make_interval(secs => @window) <= (@now::timestamptz AT TIME ZONE 'UTC')
        THEN 1 ELSE used + 1 END
    WHERE name = @name
    ''',
    {'name': name, 'window': window.inSeconds, 'now': now},
  );

  /// Locks the guard, reads the key check under it, and says whether the
  /// token is the live one while no admin exists (D17, D18, D22); a request
  /// refuses any other token with `token_refused` when [throwRefused].
  Future<bool> _lockClaim(
    SqlTx tx,
    List<int> digest,
    Duration started, {
    bool throwRefused = true,
  }) async {
    await _step(SignInStep.guardLock, tx, started);
    final guard = await tx.query(
      'SELECT "tokenDigest" FROM first_admin WHERE slot = 1 FOR UPDATE',
    );
    await _lockedKeyRead(tx, started);
    final admin = await tx.query(
      "SELECT EXISTS (SELECT 1 FROM person WHERE role = 'admin' "
      "AND state = 'active')",
    );
    final live = switch (guard) {
      [[final Object stored]] => _same(_bytes(stored), digest),
      _ => false,
    };
    final ok = live && !(admin.single[0]! as bool);
    if (!ok && throwRefused) throw const _Rollback('token_refused');
    return ok;
  }

  /// The claim part of a first-admin request, under the guard: the claims'
  /// shared limit, the server's mail window, then a new claim and code.
  Future<String> _claimRequest(
    SqlTx tx,
    String address,
    Duration started,
  ) async {
    await _lockBudget(tx, mailBudgetName, started);
    final limits = await tx.query(
      '''
      WITH t AS (SELECT correlia_now() AT TIME ZONE 'UTC' AS now)
      SELECT
        (f."claimLastAt" IS NULL
          OR f."claimLastAt" + make_interval(secs => @spacing) <= t.now)
        AND (f."claimHourStart" IS NULL
          OR f."claimHourStart" + make_interval(secs => @hour) <= t.now
          OR f."claimHourCount" < @perHour),
        b.used = 0 OR b."windowStart" + make_interval(secs => @mail) <= t.now
          OR b.used < @max,
        t.now, f."claimId", f."claimChallenge", f."claimHmac"
      FROM first_admin f, access_budget b, t
      WHERE f.slot = 1 AND b.name = @budget
      ''',
      {
        'budget': mailBudgetName,
        'spacing': requestSpacing.inSeconds,
        'hour': requestWindow.inSeconds,
        'perHour': requestsPerHour,
        'mail': mailWindow.inSeconds,
        'max': maxPerHour,
      },
    );
    final [
      claimOk as bool,
      serverOk as bool,
      now as DateTime,
      oldId as int?,
      oldChallenge as int,
      oldDigest,
    ] = limits.single;
    if (!claimOk) throw const _Rollback('claim_limit');
    if (!serverOk) throw const _Rollback('mail_limit');
    var code = codes.draw();
    if ((oldId, oldDigest) case (final int id, final Object digest)) {
      final stored = _bytes(digest);
      while (_same(_claimDigest(id, oldChallenge, code), stored)) {
        code = codes.draw();
      }
    }
    // The challenge only grows; each accepted request is a new claim, so
    // its id is the new challenge number.
    final next = oldChallenge + 1;
    await tx.query(
      '''
      UPDATE first_admin SET "claimId" = @next, "claimChallenge" = @next,
        "claimEmail" = @address, "claimHmac" = @digest,
        "claimExpiresAt" = (@now::timestamptz AT TIME ZONE 'UTC') + make_interval(secs => @life),
        "claimWrongTries" = 0,
        "claimLastAt" = (@now::timestamptz AT TIME ZONE 'UTC'),
        "claimHourStart" = CASE WHEN "claimHourStart" IS NULL
          OR "claimHourStart" + make_interval(secs => @hour) <= (@now::timestamptz AT TIME ZONE 'UTC')
          THEN (@now::timestamptz AT TIME ZONE 'UTC') ELSE "claimHourStart" END,
        "claimHourCount" = CASE WHEN "claimHourStart" IS NULL
          OR "claimHourStart" + make_interval(secs => @hour) <= (@now::timestamptz AT TIME ZONE 'UTC')
          THEN 1 ELSE "claimHourCount" + 1 END
      WHERE slot = 1
      ''',
      {
        'next': next,
        'address': address,
        'digest': _claimDigest(next, next, code),
        'now': now,
        'life': codeLifetime.inSeconds,
        'hour': requestWindow.inSeconds,
      },
    );
    await _charge(tx, mailBudgetName, mailWindow, now);
    return code;
  }

  /// A first-admin entry under the guard, in D22's order: the key check,
  /// the token, the budget, then the claim.
  Future<EntryAnswer> _claimEntry(
    SqlTx tx,
    List<int> digest,
    String address,
    String code,
    String? userAgent,
    Duration started,
  ) async {
    final tokenOk = await _lockClaim(
      tx,
      digest,
      started,
      throwRefused: false,
    );
    final (:spent, :now) = await _guessBudget(tx, started);
    if (!tokenOk) {
      // A 256-bit token is not guessable: the page must learn to go back,
      // whether or not the budget has room.
      if (!spent) await _charge(tx, guessBudgetName, guessWindow, now);
      return const EntryTokenRefused();
    }
    if (spent) throw const _Rollback('budget_spent');
    final stored = await tx.query(
      '''
      SELECT "claimId", "claimChallenge", "claimEmail", "claimHmac"
      FROM first_admin
      WHERE slot = 1 AND "claimId" IS NOT NULL
        AND "claimExpiresAt" > (@now::timestamptz AT TIME ZONE 'UTC')
        AND "claimWrongTries" < @tries
      ''',
      {'now': now, 'tries': codeTries},
    );
    final claim = switch (stored) {
      [
        [
          final int id,
          final int challenge,
          final String email,
          final Object stored,
        ],
      ] =>
        (id: id, challenge: challenge, email: email, digest: _bytes(stored)),
      _ => null,
    };
    if (claim == null) {
      await _charge(tx, guessBudgetName, guessWindow, now);
      return const EntryRefused();
    }
    final matches =
        claim.email == address &&
        _digits.hasMatch(code) &&
        _same(_claimDigest(claim.id, claim.challenge, code), claim.digest);
    if (!matches) {
      // Another address is a failed proof against this claim too (D22).
      await _charge(tx, guessBudgetName, guessWindow, now);
      await tx.query(
        'UPDATE first_admin SET "claimWrongTries" = "claimWrongTries" + 1 '
        'WHERE slot = 1',
      );
      return const EntryRefused();
    }
    final made = await tx.query(
      '''
      WITH made AS (
        INSERT INTO person ("email", "emailKey", "emailSort", "displayName",
          "nameSort", "role", "state", "invitedAt", "lastSignInAt",
          "codeChallenge", "codeHourCount")
        VALUES (@address, @address, @sort, NULL, @nameSort, 'admin',
          'active', (@now::timestamptz AT TIME ZONE 'UTC'),
          (@now::timestamptz AT TIME ZONE 'UTC'), 0, 0)
        RETURNING id, "invitedAt"),
      events AS (
        INSERT INTO access_event ("occurredAt", kind, "actorRef",
          "subjectPersonId", "subjectSessionId", "eventCount", detail)
        SELECT "invitedAt", '$firstAdminCreatedEventKind',
          'person:' || id, id, NULL, 1, NULL
        FROM made)
      SELECT id FROM made
      ''',
      {
        'address': claim.email,
        'sort': Uint8List.fromList(utf8.encode(claim.email.toLowerCase())),
        'nameSort': Uint8List(0),
        'now': now,
      },
    );
    final personId = made.single[0]! as int;
    await tx.query('''
      UPDATE first_admin SET "tokenDigest" = NULL, "claimId" = NULL,
        "claimEmail" = NULL, "claimHmac" = NULL, "claimExpiresAt" = NULL,
        "claimWrongTries" = 0
      WHERE slot = 1
      ''');
    final row = await readKeyCheck(tx);
    final (:handle, :secret) = await _startSession(
      tx,
      personId: personId,
      now: now,
      userAgent: userAgent,
      actor: 'person:$personId',
    );
    return EntrySignedIn(
      personId: personId,
      email: claim.email,
      role: 'admin',
      handle: handle,
      installationId: row!.installationId,
      secret: secret,
    );
  }

  /// Locks the guessing budget and reads whether it is spent, with the
  /// entry's one clock sample.
  Future<({bool spent, DateTime now})> _guessBudget(
    SqlTx tx,
    Duration started,
  ) async {
    await _lockBudget(tx, guessBudgetName, started);
    final budget = await tx.query(
      '''
      WITH t AS (SELECT correlia_now() AT TIME ZONE 'UTC' AS now)
      SELECT b.used > 0
          AND b."windowStart" + make_interval(secs => @window) > t.now
          AND b.used >= @budget,
        b."windowStart", t.now
      FROM access_budget b, t WHERE b.name = @name
      ''',
      {
        'name': guessBudgetName,
        'window': guessWindow.inSeconds,
        'budget': guessBudget,
      },
    );
    final [spent as bool, windowStart as DateTime, now as DateTime] =
        budget.single;
    if (spent && _spentLogged != windowStart) {
      _spentLogged = windowStart;
      log(
        'Sign-in entries refused: the guessing budget is spent until its '
        'window ends',
      );
    }
    return (spent: spent, now: now);
  }

  /// The address-dependent part of a request; the new code when one was
  /// made.
  Future<String?> _request(SqlTx tx, String address, Duration started) async {
    await _step(SignInStep.addressLookup, tx, started);
    final people = await tx.query(
      '''
      SELECT id, "codeChallenge" FROM person
      WHERE "emailKey" = @address AND state IN ('invited', 'active')
      FOR UPDATE
      ''',
      {'address': address},
    );
    await _lockedKeyRead(tx, started);
    await _lockBudget(tx, mailBudgetName, started);
    if (people.isEmpty) return null;
    final personId = people.single[0]! as int;
    final challenge = people.single[1]! as int;
    final limits = await tx.query(
      '''
      WITH t AS (SELECT correlia_now() AT TIME ZONE 'UTC' AS now)
      SELECT
        (p."codeLastAt" IS NULL
          OR p."codeLastAt" + make_interval(secs => @spacing) <= t.now)
        AND (p."codeHourStart" IS NULL
          OR p."codeHourStart" + make_interval(secs => @hour) <= t.now
          OR p."codeHourCount" < @perHour),
        b.used = 0 OR b."windowStart" + make_interval(secs => @mail) <= t.now
          OR b.used < @max,
        t.now
      FROM person p, access_budget b, t
      WHERE p.id = @id AND b.name = @budget
      ''',
      {
        'id': personId,
        'budget': mailBudgetName,
        'spacing': requestSpacing.inSeconds,
        'hour': requestWindow.inSeconds,
        'perHour': requestsPerHour,
        'mail': mailWindow.inSeconds,
        'max': maxPerHour,
      },
    );
    final [personOk as bool, serverOk as bool, now as DateTime] = limits.single;
    if (!personOk) throw const _Rollback('person_limit');
    if (!serverOk) throw const _Rollback('mail_limit');
    final previous = await tx.query(
      'SELECT challenge, "codeHmac" FROM sign_in_code WHERE "personId" = @id',
      {'id': personId},
    );
    var code = codes.draw();
    if (previous case [[final int old, final Object digest]]) {
      final stored = _bytes(digest);
      while (_same(_digest(personId, old, code), stored)) {
        code = codes.draw();
      }
    }
    final next = challenge + 1;
    await tx.query(
      '''
      UPDATE person SET "codeChallenge" = @next, "codeLastAt" = (@now::timestamptz AT TIME ZONE 'UTC'),
        "codeHourStart" = CASE WHEN "codeHourStart" IS NULL
          OR "codeHourStart" + make_interval(secs => @hour) <= (@now::timestamptz AT TIME ZONE 'UTC')
          THEN (@now::timestamptz AT TIME ZONE 'UTC') ELSE "codeHourStart" END,
        "codeHourCount" = CASE WHEN "codeHourStart" IS NULL
          OR "codeHourStart" + make_interval(secs => @hour) <= (@now::timestamptz AT TIME ZONE 'UTC')
          THEN 1 ELSE "codeHourCount" + 1 END
      WHERE id = @id
      ''',
      {
        'id': personId,
        'next': next,
        'now': now,
        'hour': requestWindow.inSeconds,
      },
    );
    await tx.query(
      '''
      INSERT INTO sign_in_code ("personId", challenge, "codeHmac", "expiresAt",
        "wrongTries")
      VALUES (@id, @next, @digest, (@now::timestamptz AT TIME ZONE 'UTC') + make_interval(secs => @life), 0)
      ON CONFLICT ("personId") DO UPDATE SET challenge = EXCLUDED.challenge,
        "codeHmac" = EXCLUDED."codeHmac", "expiresAt" = EXCLUDED."expiresAt",
        "wrongTries" = 0
      ''',
      {
        'id': personId,
        'next': next,
        'digest': _digest(personId, next, code),
        'now': now,
        'life': codeLifetime.inSeconds,
      },
    );
    await _charge(tx, mailBudgetName, mailWindow, now);
    return code;
  }

  /// The address-dependent part of an entry.
  Future<EntryAnswer> _entry(
    SqlTx tx,
    String address,
    String code,
    String? userAgent,
    Duration started,
  ) async {
    await _step(SignInStep.addressLookup, tx, started);
    final people = await tx.query(
      '''
      SELECT id, email, role FROM person
      WHERE "emailKey" = @address AND state IN ('invited', 'active')
      FOR UPDATE
      ''',
      {'address': address},
    );
    final personId = people.isEmpty ? null : people.single[0]! as int;
    if (personId != null) {
      // Locks the person's open sessions; which of them still count is
      // judged at the entry's clock sample, below.
      await tx.query(
        '''
        SELECT id FROM person_session
        WHERE "personId" = @id AND "endedAt" IS NULL
        ORDER BY id FOR UPDATE
        ''',
        {'id': personId},
      );
    }
    final row = await _lockedKeyRead(tx, started);
    final (:spent, :now) = await _guessBudget(tx, started);
    if (spent) throw const _Rollback('budget_spent');
    if (personId == null) {
      await _charge(tx, guessBudgetName, guessWindow, now);
      return const EntryRefused();
    }
    final stored = await tx.query(
      '''
      SELECT challenge, "codeHmac", "expiresAt" > (@now::timestamptz AT TIME ZONE 'UTC') AND "wrongTries" < @tries
      FROM sign_in_code WHERE "personId" = @id
      ''',
      {'id': personId, 'now': now, 'tries': codeTries},
    );
    final liveCode = switch (stored) {
      [[final int challenge, final Object digest, true]] => (
        challenge: challenge,
        digest: _bytes(digest),
      ),
      _ => null,
    };
    final matches =
        liveCode != null &&
        _digits.hasMatch(code) &&
        _same(_digest(personId, liveCode.challenge, code), liveCode.digest);
    if (!matches) {
      await _charge(tx, guessBudgetName, guessWindow, now);
      if (liveCode != null) {
        await tx.query(
          'UPDATE sign_in_code SET "wrongTries" = "wrongTries" + 1 '
          'WHERE "personId" = @id',
          {'id': personId},
        );
      }
      return const EntryRefused();
    }
    await tx.query('DELETE FROM sign_in_code WHERE "personId" = @id', {
      'id': personId,
    });
    await tx.query(
      '''
      UPDATE person SET state = 'active', "lastSignInAt" = (@now::timestamptz AT TIME ZONE 'UTC')
      WHERE id = @id
      ''',
      {'id': personId, 'now': now},
    );
    final actor = 'person:$personId';
    // A session past its deadline is not live, whether or not a lookup or
    // the sweep has recorded that yet.
    final live =
        (await tx.query(
              '''
              SELECT count(*) FROM person_session s
              WHERE s."personId" = @id AND s."endedAt" IS NULL
                AND $sessionDeadlineSql > (@now::timestamptz AT TIME ZONE 'UTC')
              ''',
              {'id': personId, 'now': now},
            )).single[0]!
            as int;
    final endsOthers = live >= sessionsPerPerson;
    if (endsOthers) {
      await tx.query(
        '''
        WITH ended AS (
          UPDATE person_session
          SET "endedAt" = (@now::timestamptz AT TIME ZONE 'UTC'),
            "endReason" = 'limit'
          WHERE id IN (
            SELECT s.id FROM person_session s
            WHERE s."personId" = @id AND s."endedAt" IS NULL
              AND $sessionDeadlineSql > (@now::timestamptz AT TIME ZONE 'UTC')
            ORDER BY s."lastUsedAt", s.id
            LIMIT @over)
          RETURNING id, "endedAt")
        INSERT INTO access_event ("occurredAt", kind, "actorRef",
          "subjectPersonId", "subjectSessionId", "eventCount", detail)
        SELECT "endedAt", '$sessionEndedEventKind', @actor, @id, id, 1,
          'limit'
        FROM ended
        ''',
        {
          'id': personId,
          'now': now,
          'over': live - sessionsPerPerson + 1,
          'actor': actor,
        },
      );
    }
    final (:handle, :secret) = await _startSession(
      tx,
      personId: personId,
      now: now,
      userAgent: userAgent,
      actor: actor,
    );
    return EntrySignedIn(
      personId: personId,
      email: people.single[1]! as String,
      role: people.single[2]! as String,
      handle: handle,
      installationId: row.installationId,
      secret: secret,
      endedOthers: endsOthers,
    );
  }

  /// Starts a session of [personId] at [now] and records its sign-in by
  /// [actor]; returns its public handle and its secret.
  Future<({String handle, String secret})> _startSession(
    SqlTx tx, {
    required int personId,
    required DateTime now,
    required String? userAgent,
    required String actor,
  }) async {
    final random = Random.secure();
    final secret = Uint8List.fromList(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    final handle = Uint8List.fromList(
      List<int>.generate(16, (_) => random.nextInt(256)),
    );
    await tx.query(
      '''
      WITH created AS (
        INSERT INTO person_session ("personId", "tokenDigest", handle,
          "createdAt", "lastUsedAt", browser)
        VALUES (@id, @digest, @handle,
          (@now::timestamptz AT TIME ZONE 'UTC'),
          (@now::timestamptz AT TIME ZONE 'UTC'), @browser)
        RETURNING id, "createdAt")
      INSERT INTO access_event ("occurredAt", kind, "actorRef",
        "subjectPersonId", "subjectSessionId", "eventCount", detail)
      SELECT "createdAt", '$signInEventKind', @actor, @id, id, 1, NULL
      FROM created
      ''',
      {
        'id': personId,
        'digest': sessionDigest(secret),
        'handle': handle,
        'now': now,
        'browser': browserLabel(userAgent),
        'actor': actor,
      },
    );
    return (
      handle: base64UrlNoPad(handle),
      secret: '$sessionSecretPrefix${base64UrlNoPad(secret)}',
    );
  }

  Uint8List _claimDigest(int claimId, int challenge, String code) => codeDigest(
    _codeKey,
    kind: CodeKind.claim,
    owner: claimId,
    challenge: challenge,
    code: code,
  );

  Uint8List _digest(int personId, int challenge, String code) => codeDigest(
    _codeKey,
    kind: CodeKind.signIn,
    owner: personId,
    challenge: challenge,
    code: code,
  );
}

/// A session's browser label, `<browser> on <system>`, from a fixed list
/// (D3). Nothing else of [userAgent] is kept.
String browserLabel(String? userAgent) {
  final agent = userAgent ?? '';
  final browser = switch (agent) {
    // On iOS every browser names Safari; Chrome, Edge and Firefox add
    // their own token, as Edge does on Android.
    _ when RegExp('Edg/|EdgA/|EdgiOS/').hasMatch(agent) => 'Edge',
    _ when RegExp('Firefox/|FxiOS/').hasMatch(agent) => 'Firefox',
    _ when RegExp('Chrome/|CriOS/').hasMatch(agent) => 'Chrome',
    _ when agent.contains('Safari/') => 'Safari',
    _ => 'Other',
  };
  final system = switch (agent) {
    _ when agent.contains('Android') => 'Android',
    _ when RegExp('iPhone|iPad|iPod').hasMatch(agent) => 'iOS',
    _ when agent.contains('Windows') => 'Windows',
    _ when agent.contains('Mac OS X') => 'macOS',
    _ when agent.contains('Linux') => 'Linux',
    _ => 'Other',
  };
  return '$browser on $system';
}

Uint8List _bytes(Object value) => switch (value) {
  final Uint8List bytes => bytes,
  final ByteData data => data.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  ),
  final List<int> list => Uint8List.fromList(list),
  _ => throw StateError('expected bytes, got ${value.runtimeType}'),
};

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

extension on Stopwatch {
  Duration Function() get elapsedFunction =>
      () => elapsed;
}
