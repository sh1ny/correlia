import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:correlia_server/src/access/access_pool.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/pg_places.dart';
import 'package:correlia_server/src/access/serverpod_sql.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/ingest/icinga2/stream/database.dart';
import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import 'person_access.dart' show derivedAccessKey, testServiceSecret;

/// The console origin of every bench process.
const benchOrigin = 'http://localhost:8082';

/// The start of every bench's database clock.
final benchStart = DateTime.utc(2026, 12, 19, 9);

/// The keys of a bench process on the test service secret.
final benchKeys = AccessKeys.fromSecret(testServiceSecret, benchOrigin);

/// The digest a sign-in code is stored as, derived as the design says:
/// HMAC-SHA256 under the derived key over `sign-in`, the person id, the
/// challenge and the code, joined by colons. Hex, so records compare it.
String expectedDigest(int personId, int challenge, String code) => _hex(
  Hmac(
    sha256,
    derivedAccessKey(),
  ).convert(utf8.encode('sign-in:$personId:$challenge:$code')).bytes,
);

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// One mail handed to the [FakeMailQueue].
typedef QueuedMail = ({String address, String code});

/// A mail queue with [capacity] slots that records what it is handed.
final class FakeMailQueue implements MailQueue {
  /// A queue of [capacity] free slots.
  FakeMailQueue({this.capacity = 100});

  /// Free slots.
  int capacity;

  /// Mails handed over, in order.
  final mails = <QueuedMail>[];

  /// Slots given back unused.
  var released = 0;

  @override
  MailSlot? reserve() {
    if (capacity == 0) return null;
    capacity--;
    return _Slot(this);
  }
}

final class _Slot implements MailSlot {
  _Slot(this.queue);

  final FakeMailQueue queue;

  @override
  void send(String address, String code) {
    queue.mails.add((address: address, code: code));
    queue.capacity++;
  }

  @override
  void release() {
    queue.released++;
    queue.capacity++;
  }
}

/// Codes from a script, then from a counter; records every draw.
final class ScriptedCodes implements CodeSource {
  /// A source that returns [script] first.
  ScriptedCodes([Iterable<String> script = const []]) : _script = [...script];

  final List<String> _script;
  var _next = 100000;

  /// Every code drawn, in order.
  final drawn = <String>[];

  /// Queues [codes] to be drawn next.
  void then(Iterable<String> codes) => _script.addAll(codes);

  @override
  String draw() {
    final code = _script.isNotEmpty
        ? _script.removeAt(0)
        : '${_next++}'.padLeft(6, '0');
    drawn.add(code);
    return code;
  }
}

/// Fresh access tables, a settable database clock and the key-check row on
/// the shared test database. Transactions commit for real.
final class SignInBench {
  SignInBench._(this.session);

  /// The test's session.
  final Session session;

  /// The database clock.
  DateTime now = benchStart;

  /// Log lines of every service the bench made.
  final lines = <String>[];

  /// Opens a bench: clears the access tables and installs the clock.
  static Future<SignInBench> open(Session session) async {
    final bench = SignInBench._(session);
    await bench.clear();
    await session.db.unsafeSimpleExecute('''
      CREATE TABLE IF NOT EXISTS sign_in_bench_clock (instant timestamptz NOT NULL);
      DELETE FROM sign_in_bench_clock;
      INSERT INTO sign_in_bench_clock VALUES ('${benchStart.toIso8601String()}');
      CREATE OR REPLACE FUNCTION correlia_now() RETURNS timestamptz
        LANGUAGE sql VOLATILE AS 'SELECT instant FROM sign_in_bench_clock';
    ''');
    addTearDown(() async {
      await session.db.unsafeSimpleExecute('''
        CREATE OR REPLACE FUNCTION correlia_now() RETURNS timestamptz
          LANGUAGE sql VOLATILE RETURN pg_catalog.clock_timestamp();
        DROP TABLE IF EXISTS sign_in_bench_clock;
      ''');
      await bench.clear();
    });
    await bench.createRows(benchKeys);
    return bench;
  }

  /// Empties every access table.
  Future<void> clear() => session.db.unsafeSimpleExecute('''
    TRUNCATE person_session, sign_in_code, access_budget, access_event,
      person, access_key_check, first_admin
  ''');

  /// Creates the key-check and first-admin rows with [keys].
  Future<void> createRows(AccessKeys keys) async {
    final result = await transact()<void>((tx) => createAccessRows(tx, keys));
    expect(result, isA<TxCommitted<void>>());
  }

  /// Sets the database clock to [instant].
  Future<void> setClock(DateTime instant) async {
    now = instant;
    await session.db.unsafeExecute(
      'UPDATE sign_in_bench_clock SET instant = @t',
      parameters: QueryParameters.named({'t': instant}),
    );
  }

  /// Moves the database clock on by [step].
  Future<void> advance(Duration step) => setClock(now.add(step));

  /// Transactions on fresh sessions, each on its own pool connection.
  Transact transact() => serverpodTransact(
    () async => session.serverpod.createSession(enableLogging: false),
  );

  /// [size] places Correlia owns (D28) on the test database, closed when
  /// the test ends.
  Future<PgPlaces> ownPlaces({int size = 2}) async {
    final target = await StreamDatabaseEndpoint.resolve(session.serverpod);
    final places = PgPlaces(
      'bench',
      size,
      placeOpener(target.endpoint, target.sslMode),
    );
    addTearDown(places.close);
    return places;
  }

  /// Transactions on [places], each ending [length] after it starts by
  /// the process clock, as a call's would.
  Transact transactOn(
    PgPlaces places, {
    Duration length = const Duration(seconds: 2),
  }) {
    final clock = Stopwatch()..start();
    return <T>(Future<T> Function(SqlTx tx) body) =>
        places.run(CallDeadline(() => clock.elapsed, length), body);
  }

  /// Transactions on two places of their own, as [transactOn] gives them.
  Future<Transact> placesTransact({
    Duration length = const Duration(seconds: 2),
  }) async => transactOn(await ownPlaces(), length: length);

  /// A service of one process, with [queue] (null for no mail setting).
  SignInService service({
    MailQueue? queue,
    bool noMail = false,
    CodeSource? codes,
    int maxPerHour = defaultMailPerHour,
    Transact? transact,
    SignInProbe? probe,
    Duration deadline = signInDeadline,
    AccessKeys? keys,
    void Function({required bool origin, String? recorded})? onMismatch,
  }) => SignInService(
    keys: keys ?? benchKeys,
    codeKey: derivedAccessKey(),
    transact: transact ?? this.transact(),
    mail: noMail ? null : (queue ?? FakeMailQueue()),
    log: lines.add,
    maxPerHour: maxPerHour,
    codes: codes,
    probe: probe,
    deadline: deadline,
    onMismatch: onMismatch,
  );

  /// Inserts a person with [email] in [state] and no session.
  Future<int> person(
    String email, {
    String state = 'invited',
    String role = 'viewer',
  }) async {
    final rows = await session.db.unsafeQuery(
      '''
      INSERT INTO person ("email","emailKey","emailSort","displayName",
        "nameSort","role","state","invitedAt","codeChallenge","codeHourCount")
      VALUES (@email, @key, @sort, NULL, '\\x'::bytea, @role, @state,
        correlia_now(), 0, 0)
      RETURNING id
      ''',
      parameters: QueryParameters.named({
        'email': email,
        'key': state == 'removed' ? null : email,
        'sort': Uint8List.fromList(utf8.encode(email)),
        'role': role,
        'state': state,
      }),
    );
    return rows.single[0]! as int;
  }

  /// Marks [personId] removed, keeping whatever code row it holds.
  Future<void> remove(int personId) => session.db.unsafeExecute(
    '''UPDATE person SET state = 'removed', "emailKey" = NULL WHERE id = @id''',
    parameters: QueryParameters.named({'id': personId}),
  );

  /// Gives [personId] the live [code] under challenge [challenge], made at
  /// the bench clock, as a request would have stored it.
  Future<void> seedCode(int personId, String code, {int challenge = 1}) async {
    await session.db.unsafeExecute(
      'UPDATE person SET "codeChallenge" = @c WHERE id = @id',
      parameters: QueryParameters.named({'id': personId, 'c': challenge}),
    );
    await session.db.unsafeExecute(
      '''
      INSERT INTO sign_in_code ("personId", challenge, "codeHmac", "expiresAt",
        "wrongTries")
      VALUES (@id, @c, decode(@digest, 'hex'),
        (correlia_now() AT TIME ZONE 'UTC') + interval '10 minutes', 0)
      ''',
      parameters: QueryParameters.named({
        'id': personId,
        'c': challenge,
        'digest': expectedDigest(personId, challenge, code),
      }),
    );
  }

  /// Sets [personId]'s hour window to [count] accepted requests, the window
  /// opened at [start] and the last request at [last].
  Future<void> seedHour(
    int personId, {
    required int count,
    required DateTime start,
    required DateTime last,
  }) => session.db.unsafeExecute(
    '''
    UPDATE person SET "codeHourCount" = @n,
      "codeHourStart" = @start::timestamptz AT TIME ZONE 'UTC',
      "codeLastAt" = @last::timestamptz AT TIME ZONE 'UTC'
    WHERE id = @id
    ''',
    parameters: QueryParameters.named({
      'id': personId,
      'n': count,
      'start': start,
      'last': last,
    }),
  );

  /// The code row of [personId]: challenge, digest (hex) and wrong tries.
  Future<({int challenge, String digest, int tries})?> code(
    int personId,
  ) async {
    final rows = await session.db.unsafeQuery(
      'SELECT challenge, "codeHmac", "wrongTries" FROM sign_in_code '
      'WHERE "personId" = @id',
      parameters: QueryParameters.named({'id': personId}),
    );
    if (rows.isEmpty) return null;
    final [challenge as int, digest, tries as int] = rows.single.toList();
    return (
      challenge: challenge,
      digest: switch (digest) {
        final ByteData data => _hex(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        ),
        final List<int> bytes => _hex(bytes),
        _ => throw StateError('expected bytes'),
      },
      tries: tries,
    );
  }

  /// The used units of budget [name], or null when it has no row.
  Future<int?> budget(String name) async {
    final rows = await session.db.unsafeQuery(
      'SELECT used FROM access_budget WHERE name = @name',
      parameters: QueryParameters.named({'name': name}),
    );
    return rows.isEmpty ? null : rows.single[0]! as int;
  }

  /// The hour counter of [personId].
  Future<int> hourCount(int personId) async =>
      (await session.db.unsafeQuery(
            'SELECT "codeHourCount" FROM person WHERE id = @id',
            parameters: QueryParameters.named({'id': personId}),
          )).single[0]!
          as int;

  /// The number of live sessions of [personId], or of everyone.
  Future<int> liveSessions([int? personId]) async =>
      (await session.db.unsafeQuery(
            'SELECT count(*) FROM person_session WHERE "endedAt" IS NULL '
            'AND (@id::bigint IS NULL OR "personId" = @id)',
            parameters: QueryParameters.named({'id': personId}),
          )).single[0]!
          as int;

  /// The state of [personId].
  Future<String> state(int personId) async =>
      (await session.db.unsafeQuery(
            'SELECT state FROM person WHERE id = @id',
            parameters: QueryParameters.named({'id': personId}),
          )).single[0]!
          as String;

  /// Runs [body] in a transaction on its own connection and keeps it open
  /// until the returned function is called; [held] completes once [body]
  /// has run.
  Future<Future<void> Function()> hold(
    Future<void> Function(Session session, Transaction tx) body,
  ) async {
    final held = Completer<void>();
    final release = Completer<void>();
    final other = await session.serverpod.createSession(enableLogging: false);
    final done = other.db
        .transaction<void>((tx) async {
          await body(other, tx);
          held.complete();
          await release.future;
        })
        .whenComplete(other.close);
    await held.future;
    return () async {
      release.complete();
      await done;
    };
  }

  /// Asserts that no log line holds [secrets].
  void expectNoSecretsLogged(Iterable<String> secrets) {
    for (final line in lines) {
      for (final secret in secrets) {
        expect(line, isNot(contains(secret)), reason: 'log line: $line');
      }
    }
  }
}

/// A [Transact] whose commits are seen to succeed but are reported lost.
Transact lostAcknowledgement(Transact inner) =>
    <T>(Future<T> Function(SqlTx tx) body) async => switch (await inner<T>(
      body,
    )) {
      TxCommitted() => TxUnknown<T>(StateError('acknowledgement lost')),
      final other => other,
    };

/// A [Transact] whose body runs and whose commit then fails after `COMMIT`
/// is sent: the work rolls back, and the caller cannot know it.
Transact failAfterCommitSent(Transact inner) =>
    <T>(Future<T> Function(SqlTx tx) body) async {
      final result = await inner<T>((tx) async {
        await body(tx);
        throw StateError('connection lost after COMMIT was sent');
      });
      return switch (result) {
        TxRolledBack(:final error) || TxUnknown(:final error) => TxUnknown<T>(
          error,
        ),
        TxCommitted() => throw StateError('the commit should have failed'),
      };
    };
