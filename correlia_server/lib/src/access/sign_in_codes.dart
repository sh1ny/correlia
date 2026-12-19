/// Sign-in codes: requests, entries, their limits and the guessing budget
/// (D4, D5, D16, D18, D22).
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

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

/// Why a transaction is rolled back on purpose.
final class _Rollback implements Exception {
  const _Rollback(this.reason, {this.firstRead = false});

  final String reason;

  /// Whether the first, lock-free key read decided it.
  final bool firstRead;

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
    final result = await transact<void>((tx) async {
      await _firstKeyRead(tx, started);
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
      case TxRolledBack(error: _Rollback(firstRead: true, :final reason)):
        slot?.release();
        log('Sign-in code request refused: $reason');
        return const RequestUnavailable();
      case TxRolledBack(:final error) when notAdmitted(error):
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
    final result = await transact<EntryAnswer>((tx) async {
      await _firstKeyRead(tx, started);
      return _entry(tx, address, code, userAgent, started);
    });
    switch (result) {
      case TxCommitted(:final value):
        return value;
      case TxRolledBack(error: _Rollback(firstRead: true, :final reason)):
        log('Sign-in code entry refused: $reason');
        return const EntryUnavailable();
      case TxRolledBack(:final error) when notAdmitted(error):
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
      _compare(row, firstRead: true);
    } on _Rollback {
      rethrow;
    } on Object catch (error) {
      throw _Rollback(
        'key_read_failed: ${accessErrorClass(error)}',
        firstRead: true,
      );
    }
  }

  /// The key check under its `FOR SHARE` lock (D18).
  Future<KeyCheckRow> _lockedKeyRead(SqlTx tx, Duration started) async {
    await _step(SignInStep.keyLock, tx, started);
    return _compare(
      await readKeyCheck(tx, lock: 'FOR SHARE'),
      firstRead: false,
    );
  }

  KeyCheckRow _compare(KeyCheckRow? row, {required bool firstRead}) {
    if (row == null || row.keyDiffers(keys)) {
      onMismatch?.call(origin: false);
      throw _Rollback('key_mismatch', firstRead: firstRead);
    }
    if (row.originDiffers(keys)) {
      onMismatch?.call(origin: true, recorded: row.origin);
      throw _Rollback('origin_mismatch', firstRead: firstRead);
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
    var live = 0;
    if (personId != null) {
      live = (await tx.query(
        '''
        SELECT id FROM person_session
        WHERE "personId" = @id AND "endedAt" IS NULL
        ORDER BY id FOR UPDATE
        ''',
        {'id': personId},
      )).length;
    }
    final row = await _lockedKeyRead(tx, started);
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
    if (spent) {
      if (_spentLogged != windowStart) {
        _spentLogged = windowStart;
        log(
          'Sign-in entries refused: the guessing budget is spent until its '
          'window ends',
        );
      }
      throw const _Rollback('budget_spent');
    }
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
    if (live >= sessionsPerPerson) {
      await tx.query(
        '''
        WITH ended AS (
          UPDATE person_session
          SET "endedAt" = (@now::timestamptz AT TIME ZONE 'UTC'),
            "endReason" = 'limit'
          WHERE id IN (
            SELECT id FROM person_session
            WHERE "personId" = @id AND "endedAt" IS NULL
            ORDER BY "lastUsedAt", id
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
    return EntrySignedIn(
      personId: personId,
      email: people.single[1]! as String,
      role: people.single[2]! as String,
      handle: base64UrlNoPad(handle),
      installationId: row.installationId,
      secret: '$sessionSecretPrefix${base64UrlNoPad(secret)}',
    );
  }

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
    _ when agent.contains('Edg/') => 'Edge',
    _ when agent.contains('Firefox/') => 'Firefox',
    _ when agent.contains('Chrome/') => 'Chrome',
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
