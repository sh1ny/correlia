import 'dart:async';
import 'dart:typed_data';

import 'package:correlia_server/src/access/access_check.dart';
import 'package:correlia_server/src/access/access_pipeline.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/session_lookup.dart';
import 'package:correlia_server/src/access/session_manager.dart';
import 'package:correlia_server/src/access/session_secret.dart';
import 'package:correlia_server/src/access/session_store.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/access/sign_out.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import 'sign_in_bench.dart';

/// The method every test call makes: a viewer's read.
const testCallMethod = 'alertConsole.snapshot';

final class _NoMachines implements MachineCredentials {
  const _NoMachines();

  @override
  MachineCaller? resolve(String bearer) => null;
}

/// One signed-in browser of the bench.
typedef BenchSession = ({int personId, int sessionId, String secret});

/// Session helpers over a [SignInBench].
extension SessionBench on SignInBench {
  /// Signs [email] (person [personId]) in at the bench clock and returns
  /// its session.
  Future<BenchSession> signIn(
    int personId,
    String email, {
    SignInService? through,
  }) async {
    await seedCode(personId, '424242');
    final answer = await (through ?? service()).enterCode(email, '424242');
    final secret = switch (answer) {
      EntrySignedIn(:final secret) => secret,
      _ => fail('sign-in refused: $answer'),
    };
    final rows = await session.db.unsafeQuery(
      'SELECT max(id) FROM person_session WHERE "personId" = @id',
      parameters: QueryParameters.named({'id': personId}),
    );
    return (
      personId: personId,
      sessionId: rows.single[0]! as int,
      secret: secret,
    );
  }

  /// A database lookup of the bench, logging to [lines].
  DatabaseSessionLookup lookup({Transact? transact, SessionProbe? probe}) =>
      DatabaseSessionLookup(
        transact: transact ?? this.transact(),
        log: lines.add,
        origin: benchOrigin,
        probe: probe,
      );

  /// One viewer call carrying [secret] as its cookie, judged in full: the
  /// lookup, the rule and the use.
  Future<AccessOutcome> call(
    SessionLookup lookup,
    String? secret, {
    String method = testCallMethod,
    String? sessionHeader,
  }) => judgeCall(
    CallFacts(
      method: method,
      role: ProcessRole.api,
      ready: true,
      authorization: const NoAuthorization(),
      cookieSecret: secret,
      sessionHeader: sessionHeader,
      localAllowed: false,
    ),
    lookup: lookup,
    machines: const _NoMachines(),
    check: const RuleAccessCheck(),
  );

  /// The stored state of [sessionId].
  Future<
    ({DateTime created, DateTime lastUsed, DateTime? ended, String? reason})
  >
  sessionRow(int sessionId) async {
    final rows = await session.db.unsafeQuery(
      'SELECT "createdAt", "lastUsedAt", "endedAt", "endReason" '
      'FROM person_session WHERE id = @id',
      parameters: QueryParameters.named({'id': sessionId}),
    );
    final [created, lastUsed, ended, reason] = rows.single.toList();
    return (
      created: created! as DateTime,
      lastUsed: lastUsed! as DateTime,
      ended: ended as DateTime?,
      reason: reason as String?,
    );
  }

  /// The access events of [sessionId]: kind, actor, detail and time.
  Future<List<({String kind, String actor, String? detail, DateTime at})>>
  events(int sessionId) async {
    final rows = await session.db.unsafeQuery(
      'SELECT kind, "actorRef", detail, "occurredAt" FROM access_event '
      'WHERE "subjectSessionId" = @id ORDER BY id',
      parameters: QueryParameters.named({'id': sessionId}),
    );
    return [
      for (final [kind, actor, detail, at] in rows.map((r) => r.toList()))
        (
          kind: kind! as String,
          actor: actor! as String,
          detail: detail as String?,
          at: at! as DateTime,
        ),
    ];
  }

  /// The public handle of [sessionId].
  Future<String> handleOf(int sessionId) async {
    final rows = await session.db.unsafeQuery(
      'SELECT handle FROM person_session WHERE id = @id',
      parameters: QueryParameters.named({'id': sessionId}),
    );
    return base64UrlNoPad(switch (rows.single[0]) {
      final List<int> bytes => bytes,
      final ByteData data => data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      ),
      final other => throw StateError('expected bytes, got $other'),
    });
  }

  /// The installation id of the bench's key-check row.
  Future<String> installationId() async =>
      (await session.db.unsafeQuery(
            'SELECT "installationId" FROM access_key_check WHERE slot = 1',
          )).single[0]!
          as String;

  /// A sign-out service of the bench on [keys] (the bench's by default).
  SignOutService signOuts({
    Transact? transact,
    AccessKeys? keys,
    Future<void> Function(SignOutStep step)? probe,
    void Function({required bool origin, String? recorded})? onMismatch,
  }) => SignOutService(
    transact: transact ?? this.transact(),
    keys: keys ?? benchKeys,
    log: lines.add,
    probe: probe,
    onMismatch: onMismatch,
  );

  /// Every access event, as kind and detail, in order.
  Future<List<(String, String?)>> allEvents() async => [
    for (final row in await session.db.unsafeQuery(
      'SELECT kind, detail FROM access_event ORDER BY id',
    ))
      (row[0]! as String, row[1] as String?),
  ];

  /// Sets the last use of [sessionId] to [instant].
  Future<void> setLastUse(int sessionId, DateTime instant) =>
      session.db.unsafeExecute(
        'UPDATE person_session SET "lastUsedAt" = '
        "@t::timestamptz AT TIME ZONE 'UTC' WHERE id = @id",
        parameters: QueryParameters.named({'id': sessionId, 't': instant}),
      );

  /// Holds [sessionId]'s row lock on another connection until the returned
  /// function is called.
  Future<Future<void> Function()> holdSession(int sessionId) =>
      hold((other, tx) async {
        await other.db.unsafeQuery(
          'SELECT 1 FROM person_session WHERE id = $sessionId FOR UPDATE',
          transaction: tx,
        );
      });

  /// A session manager of the bench.
  SessionManager sessions({Transact? transact, SessionChangeProbe? probe}) =>
      SessionManager(
        transact: transact ?? this.transact(),
        log: lines.add,
        probe: probe,
      );

  /// Waits, by polling the activity view without sleeping, until a backend
  /// running a statement that contains [fragment] waits on a lock.
  Future<void> waitForLockWaiter(String fragment) async {
    for (var i = 0; i < 20000; i++) {
      final rows = await session.db.unsafeQuery(
        '''
        SELECT 1 FROM pg_stat_activity
        WHERE datname = current_database() AND wait_event_type = 'Lock'
          AND position(@fragment in query) > 0
        ''',
        parameters: QueryParameters.named({'fragment': fragment}),
      );
      if (rows.isNotEmpty) return;
    }
    fail('no backend waited on a lock at "$fragment"');
  }
}

/// How an armed transaction's `COMMIT` goes wrong.
enum CommitFault {
  /// The commit applies and its acknowledgement is lost.
  applied,

  /// `COMMIT` is sent, the connection drops and the work rolls back.
  notApplied,
}

/// A [Transact] whose one transaction during which [arm] is called loses
/// its commit reply as [fault] says; every other transaction runs as is.
final class ArmedTransact {
  /// Faults [fault] around [inner].
  ArmedTransact(this.inner, this.fault);

  /// The transactions.
  final Transact inner;

  /// What the armed transaction's commit does.
  final CommitFault fault;

  var _armed = false;

  /// How many transactions the fault hit.
  var hits = 0;

  /// Marks the running transaction for the fault.
  void arm() => _armed = true;

  /// The faulted [Transact].
  Transact get transact => <T>(Future<T> Function(SqlTx tx) body) async {
    var faulted = false;
    final result = await inner<T>((tx) async {
      final value = await body(tx);
      if (_armed) {
        _armed = false;
        faulted = true;
        hits++;
        if (fault == CommitFault.notApplied) {
          throw StateError('connection lost after COMMIT was sent');
        }
      }
      return value;
    });
    if (!faulted) return result;
    return switch (result) {
      TxCommitted() => TxUnknown<T>(StateError('acknowledgement lost')),
      TxRolledBack(:final error) || TxUnknown(:final error) => TxUnknown<T>(
        error,
      ),
    };
  };
}
