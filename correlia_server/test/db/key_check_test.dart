import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:correlia_server/src/access/access_check.dart';
import 'package:correlia_server/src/access/access_command.dart';
import 'package:correlia_server/src/access/access_pipeline.dart';
import 'package:correlia_server/src/access/access_rules.dart';
import 'package:correlia_server/src/access/first_admin_setup.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/serverpod_sql.dart';
import 'package:correlia_server/src/access/session_lookup.dart';
import 'package:correlia_server/src/access/session_watch.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';
import '../support/stream_watch_bench.dart';

const _origin = 'http://localhost:8082';
const _secretK = 'db-test-service-secret-K-0123456789abcdef';
const _secretL = 'db-test-service-secret-L-0123456789abcdef';
final _keysK = AccessKeys.fromSecret(_secretK, _origin);
final _keysL = AccessKeys.fromSecret(_secretL, _origin);

/// Transactions on the test's own session; withServerpod rolls the whole
/// test back afterwards, so these run as savepoints.
Transact _transact(Session session) =>
    <T>(Future<T> Function(SqlTx tx) body) async {
      try {
        late T value;
        await session.db.transaction<void>((transaction) async {
          value = await body(ServerpodSqlTx(session, transaction));
        });
        return TxCommitted<T>(value);
      } on Object catch (error) {
        return TxRolledBack<T>(error);
      }
    };

final class _NoMachines implements MachineCredentials {
  const _NoMachines();

  @override
  MachineCaller? resolve(String bearer) => null;
}

/// A store whose reads fail while [failing] is set; setup still works.
final class _FlakyStore implements KeyStore {
  _FlakyStore(this.inner);

  final KeyStore inner;
  var failing = false;

  @override
  Future<TxResult<KeyRead>> read(Duration limit) async => failing
      ? TxRolledBack(StateError('key-check read failed'))
      : inner.read(limit);

  @override
  Future<(TxResult<GuardedSetup>, TokenWrite?)> setup(
    SetupMemory memory,
    Duration Function() elapsed,
  ) => inner.setup(memory, elapsed);
}

final class _Process {
  _Process(Session session, AccessKeys keys, {KeyStore? store}) {
    this.store = store ?? SqlKeyStore(keys, _transact(session));
    watch = KeyWatch(
      keys: keys,
      store: this.store,
      log: lines.add,
      announce: tokens.add,
      clock: () => now,
    );
  }

  late final KeyStore store;
  late final KeyWatch watch;
  final lines = <String>[];
  final tokens = <FirstAdminToken?>[];
  var now = Duration.zero;

  Future<void> tickAt(int seconds) {
    now = Duration(seconds: seconds);
    return watch.tick();
  }
}

Future<int> _count(Session session, String sql) async =>
    (await session.db.unsafeQuery(sql)).single[0]! as int;

Future<KeyCheckRow?> _row(Session session) async =>
    (await _transact(session)(readKeyCheck) as TxCommitted<KeyCheckRow?>).value;

Future<void> _seedAdmin(Session session) => session.db.unsafeExecute('''
  INSERT INTO person ("email","emailKey","emailSort","displayName","nameSort",
    "role","state","invitedAt","codeChallenge","codeHourCount")
  VALUES ('admin@example.test','admin@example.test','\\x'::bytea,NULL,
    '\\x'::bytea,'admin','active',now(),0,0)
  ''');

Future<String> _seedSession(Session session) async {
  final random = Random.secure();
  final secret = List<int>.generate(32, (_) => random.nextInt(256));
  final handle = List<int>.generate(16, (_) => random.nextInt(256));
  final person = await session.db.unsafeQuery('''
    INSERT INTO person ("email","emailKey","emailSort","displayName","nameSort",
      "role","state","invitedAt","codeChallenge","codeHourCount")
    VALUES ('viewer@example.test','viewer@example.test','\\x'::bytea,NULL,
      '\\x'::bytea,'viewer','active',now(),0,0)
    RETURNING id
  ''');
  await session.db.unsafeExecute(
    '''
    INSERT INTO person_session ("personId","tokenDigest","handle","browser",
      "createdAt","lastUsedAt")
    VALUES (@person, @digest, @handle, 'Other on Other', now(), now())
  ''',
    parameters: QueryParameters.named({
      'person': person.single[0],
      'digest': sha256.convert(secret).bytes,
      'handle': base64Url.encode(handle).replaceAll('=', ''),
    }),
  );
  return 'cs1.${base64Url.encode(secret).replaceAll('=', '')}';
}

/// A viewer with [count] live sessions; returns the person and the
/// session ids in order.
Future<(int, List<int>)> _seedSessions(Session session, int count) async {
  final person = await session.db.unsafeQuery('''
    INSERT INTO person ("email","emailKey","emailSort","displayName","nameSort",
      "role","state","invitedAt","codeChallenge","codeHourCount")
    VALUES ('many@example.test','many@example.test','\\x'::bytea,NULL,
      '\\x'::bytea,'viewer','active',now(),0,0)
    RETURNING id
  ''');
  final personId = person.single[0]! as int;
  final rows = await session.db.unsafeQuery(
    '''
    INSERT INTO person_session ("personId","tokenDigest","handle","browser",
      "createdAt","lastUsedAt")
    SELECT @person, sha256(convert_to('many-token-' || g, 'UTF8')),
      sha256(convert_to('many-handle-' || g, 'UTF8')), 'Other on Other',
      now(), now()
    FROM generate_series(1, @count) g
    RETURNING id
    ''',
    parameters: QueryParameters.named({'person': personId, 'count': count}),
  );
  return (personId, [for (final row in rows) row[0]! as int]..sort());
}

Future<List<String>> _columns(Session session, String table) async => [
  for (final r in await session.db.unsafeQuery(
    '''
    SELECT column_name, data_type, is_nullable
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = @table
    ORDER BY column_name
    ''',
    parameters: QueryParameters.named({'table': table}),
  ))
    '${r[0]} ${r[1]}${r[2] == 'YES' ? ' nullable' : ''}',
];

void main() {
  withServerpod(
    'key-check and first-admin tables',
    (builder, _) {
      test('the key-check row holds its rotation counter, console origin '
          'and installation id, and only one row fits', () async {
        final session = builder.build();
        expect(
          await _columns(session, 'access_key_check'),
          [
            'checkHmac bytea',
            'consoleOrigin text',
            'id bigint',
            'installationId text',
            'rotation bigint',
            'slot bigint',
          ],
        );
        const row = '''
          INSERT INTO access_key_check ("slot", "checkHmac", "rotation",
            "consoleOrigin", "installationId")
          VALUES (1, '\\x00'::bytea, 0, 'http://localhost:8082',
            '0123456789abcdef0123456789abcdef')''';
        await session.db.unsafeExecute(row);
        await expectLater(
          session.db.unsafeExecute(row),
          throwsA(isA<DatabaseQueryException>()),
        );
      });

      test('the first-admin row holds its token generation, rotation and '
          'writer id, and only one row fits', () async {
        final session = builder.build();
        expect(
          await _columns(session, 'first_admin'),
          containsAll([
            'generation bigint',
            'slot bigint',
            'tokenDigest bytea nullable',
            'tokenRotation bigint',
            'tokenWriterId bytea nullable',
            'claimId bigint nullable',
            'claimChallenge bigint',
            'claimEmail text nullable',
            'claimHmac bytea nullable',
            'claimExpiresAt timestamp without time zone nullable',
            'claimWrongTries bigint',
            'claimLastAt timestamp without time zone nullable',
            'claimHourCount bigint',
            'claimHourStart timestamp without time zone nullable',
          ]),
        );
        const row = '''
          INSERT INTO first_admin ("slot", "generation", "tokenRotation",
            "claimChallenge", "claimWrongTries", "claimHourCount")
          VALUES (1, 0, 0, 0, 0, 0)''';
        await session.db.unsafeExecute(row);
        await expectLater(
          session.db.unsafeExecute(row),
          throwsA(isA<DatabaseQueryException>()),
        );
      });
    },
    testGroupTagsOverride: ['db'],
  );

  withServerpod(
    'the key check',
    (builder, _) {
      test('SI28j commands before the first start', () async {
        final session = builder.build();
        await initializeIngestSchema(session);
        final transact = _transact(session);
        for (final flags in const [
          ResetFlags(),
          ResetFlags(newServiceSecret: true, newConsoleOrigin: true),
        ]) {
          final reset = await runAccessCommand(
            EndAllSessionsCommand(flags),
            _keysK,
            transact,
          );
          expect(reset.exitCode, 0, reason: reset.message);
          expect(reset.message, contains('Ended 0 sessions'));
        }
        expect(await _row(session), isNull);
        expect(
          (await session.db.unsafeQuery('''
            SELECT kind, "actorRef", "eventCount" FROM access_event ORDER BY id
          ''')).map((r) => r.toList()),
          [
            ['reset', 'command', 0],
            ['reset', 'command', 0],
          ],
        );
        for (final command in [
          const InviteCommand((
            address: 'ana@example.org',
            role: PersonRole.viewer,
            displayName: null,
          )),
          const FirstAdminTokenCommand(),
        ]) {
          final outcome = await runAccessCommand(command, _keysK, transact);
          expect(outcome.exitCode, 1);
          expect(outcome.message, contains('No key check exists yet'));
        }
        expect(await _count(session, 'SELECT count(*) FROM access_event'), 2);
        expect(await _count(session, 'SELECT count(*) FROM first_admin'), 0);

        final process = _Process(session, _keysK);
        await process.tickAt(0);
        final row = (await _row(session))!;
        expect(row.keyDiffers(_keysK), isFalse);
        expect(row.rotation, 1);
        expect(row.installationId, matches(RegExp(r'^[0-9a-f]{32}$')));
        expect(process.watch.ready, isTrue);
      });

      test('SI28k only the flagged reset replaces the row', () async {
        final session = builder.build();
        await initializeIngestSchema(session);
        final transact = _transact(session);
        await transact((tx) => createAccessRows(tx, _keysK));
        final process = _Process(session, _keysL);
        await process.tickAt(0);
        expect(process.watch.unmetCheck, AccessCheckName.accessKey);
        expect((await _row(session))!.keyDiffers(_keysK), isFalse);

        final plain = await runAccessCommand(
          const EndAllSessionsCommand(ResetFlags()),
          _keysL,
          transact,
        );
        expect(plain.exitCode, 1);
        expect(plain.message, contains('--accept-new-service-secret'));
        expect(plain.message, isNot(contains(_secretL)));
        expect((await _row(session))!.rotation, 1);

        final flagged = await runAccessCommand(
          const EndAllSessionsCommand(ResetFlags(newServiceSecret: true)),
          _keysL,
          transact,
        );
        expect(flagged.exitCode, 0, reason: flagged.message);
        final row = (await _row(session))!;
        expect(row.keyDiffers(_keysL), isFalse);
        expect(row.rotation, 2);
        await process.tickAt(10);
        expect(process.watch.unmetCheck, isNull);
      });

      test('the bootstrap lock is taken first, and the rows are created '
          'once', () async {
        final session = builder.build();
        await initializeIngestSchema(session);
        final transact = _transact(session);
        final first = await transact((tx) async {
          final row = await createAccessRows(tx, _keysK);
          final locks = await tx.query(
            '''
            SELECT count(*) FROM pg_locks
            WHERE locktype = 'advisory' AND pid = pg_backend_pid()
              AND ((classid::bigint << 32) | objid::bigint) = @key
            ''',
            {'key': bootstrapLockKey},
          );
          return (row, locks.single[0]! as int);
        });
        final (row, locks) = (first as TxCommitted<(KeyCheckRow, int)>).value;
        expect(locks, 1);
        final again = await transact((tx) => createAccessRows(tx, _keysL));
        final second = (again as TxCommitted<KeyCheckRow>).value;
        expect(second.installationId, row.installationId);
        expect(second.keyDiffers(_keysK), isFalse);
        expect(
          await _count(session, 'SELECT count(*) FROM access_key_check'),
          1,
        );
        expect(await _count(session, 'SELECT count(*) FROM first_admin'), 1);
      });

      test('SI28g a quiet process across a rotation', () async {
        final session = builder.build();
        await initializeIngestSchema(session);
        await _seedAdmin(session);
        final old = _Process(session, _keysK);
        await old.tickAt(0);
        expect(old.watch.ready, isTrue);

        final reset = await runAccessCommand(
          const EndAllSessionsCommand(ResetFlags(newServiceSecret: true)),
          _keysL,
          _transact(session),
        );
        expect(reset.exitCode, 0, reason: reset.message);
        // The next read comes at most one interval later; a read lasts at
        // most its 2-second limit, so the verdict changes within 12 s.
        await old.tickAt(10);
        expect(old.watch.unmetCheck, AccessCheckName.accessKey);
        expect(old.now, lessThanOrEqualTo(const Duration(seconds: 12)));
        final invite = await runAccessCommand(
          const InviteCommand((
            address: 'ana@example.org',
            role: PersonRole.viewer,
            displayName: null,
          )),
          _keysK,
          _transact(session),
        );
        expect(invite.exitCode, 1);
        expect(invite.message, contains('service secret does not match'));

        final restarted = _Process(session, _keysL);
        final clock = Stopwatch()..start();
        await restarted.watch.tick();
        expect(restarted.watch.ready, isTrue);
        expect(clock.elapsed, lessThan(const Duration(seconds: 7)));
      });

      test('SI28h key-check reads fail', () async {
        final session = builder.build();
        await initializeIngestSchema(session);
        await _seedAdmin(session);
        final flaky = _FlakyStore(SqlKeyStore(_keysK, _transact(session)));
        final process = _Process(session, _keysK, store: flaky);
        await process.tickAt(0);
        expect(process.watch.ready, isTrue);
        process.now = const Duration(seconds: 1);
        await runAccessCommand(
          const EndAllSessionsCommand(ResetFlags(newServiceSecret: true)),
          _keysL,
          _transact(session),
        );
        flaky.failing = true;
        await process.tickAt(10);
        process.now = const Duration(seconds: 20);
        expect(process.watch.ready, isFalse);
        expect(process.watch.unmetCheck, AccessCheckName.accessKey);

        await runAccessCommand(
          const EndAllSessionsCommand(ResetFlags(newServiceSecret: true)),
          _keysK,
          _transact(session),
        );
        flaky.failing = false;
        final clock = Stopwatch()..start();
        await process.tickAt(30);
        expect(process.watch.ready, isTrue);
        expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
      });

      test('SI28i key checks while stream checks are busy', () async {
        final session = builder.build();
        await initializeIngestSchema(session);
        await _seedAdmin(session);
        final time = FakeWatchTime();
        final key = KeyWatch(
          keys: _keysK,
          store: SqlKeyStore(_keysK, _transact(session)),
          log: (_) {},
          announce: (_) {},
          clock: time.now,
          periodic: false,
        );
        await key.start();
        expect(key.ready, isTrue);
        final (viewer, ids) = await _seedSessions(session, 2000);
        final store = ScriptedCheckStore(
          SqlStreamCheckStore(_transact(session), origin: _origin),
          time,
        )..readTakes = ((_) => full(const Duration(seconds: 2)));
        Duration? committed;
        final keyReads = <(Duration, bool)>[];
        final w = SessionWatch(
          store: store,
          rules: tableRule,
          time: time,
          keyCheck: () async {
            await key.tickRead();
            keyReads.add((time.now(), key.ready));
            if (committed == null) {
              // A new key commits just after this tick's key read, while
              // its two batches still hold the stream-check place.
              await session.db.unsafeExecute(
                'UPDATE access_key_check SET "checkHmac" = @hmac',
                parameters: QueryParameters.named({'hmac': _keysL.hmac}),
              );
              committed = time.now();
            }
          },
          keyValidUntil: () => key.validUntil,
        );
        final opens = [for (final id in ids) openStream(w, viewer, id)];
        await w.tick();
        expect(store.reads, hasLength(2));

        time.advanceTo(secs(10));
        await w.tick();
        final (refusedAt, ready) = keyReads[1];
        expect(ready, isFalse);
        expect(refusedAt - committed!, lessThanOrEqualTo(secs(12)));
        // The key read ran before either batch of the tick.
        expect(refusedAt, lessThanOrEqualTo(store.reads[2].started));
        final call = await judgeCall(
          CallFacts(
            method: 'alertConsole.snapshot',
            role: ProcessRole.api,
            ready: key.ready,
            authorization: const NoAuthorization(),
            cookieSecret: null,
            sessionHeader: null,
            localAllowed: false,
          ),
          lookup: DatabaseSessionLookup(
            transact: sessionTransact(session),
            log: (_) {},
          ),
          machines: const _NoMachines(),
          check: const RuleAccessCheck(),
        );
        expect(
          call,
          isA<Refusal>().having(
            (r) => r.answer,
            'answer',
            AccessAnswer.unavailable,
          ),
        );
        expect(
          opens.every(
            (open) => open.unavailable(AccessUnavailableReason.starting),
          ),
          isTrue,
        );
      });

      test('the session lookup compares the recorded origin in the same '
          'statement', () async {
        final session = builder.build();
        await initializeIngestSchema(session);
        final cookie = await _seedSession(session);
        final seen = <String?>[];
        DatabaseSessionLookup lookup(String origin) => DatabaseSessionLookup(
          transact: sessionTransact(session),
          log: (_) {},
          origin: origin,
          onOriginMismatch: seen.add,
        );
        expect(
          await lookup(_origin).find(cookie),
          isA<LookupFailed>().having(
            (f) => f.reason,
            'reason',
            'origin_mismatch',
          ),
        );
        expect(seen, [null]);
        await _transact(session)((tx) => createAccessRows(tx, _keysK));
        expect(await lookup(_origin).find(cookie), isA<FoundSession>());
        expect(
          await lookup('http://localhost:9082').find(cookie),
          isA<LookupFailed>(),
        );
        expect(seen, [null, _origin]);
      });
    },
    testGroupTagsOverride: ['db'],
  );

  withServerpod(
    'a reset racing the first start',
    (builder, _) {
      late SignInBench bench;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        // A migrated database with no guard row.
        await bench.clear();
      });

      Future<List<List<Object?>>> rows(String sql) async => [
        for (final row in await bench.session.db.unsafeQuery(sql)) row.toList(),
      ];

      Future<int> advisoryWaiters() async =>
          (await rows('''
            SELECT count(*) FROM pg_locks l
            JOIN pg_stat_activity a ON a.pid = l.pid
            WHERE l.locktype = 'advisory' AND NOT l.granted
              AND a.datname = current_database()
          ''')).single[0]!
              as int;

      /// Transactions of [inner] that hold their locks, once the body has
      /// run, until [gate] completes; [reached] completes first.
      Transact held(
        Transact inner,
        Completer<void> reached,
        Future<void> gate,
      ) =>
          <T>(Future<T> Function(SqlTx tx) body) => inner<T>((tx) async {
            final value = await body(tx);
            reached.complete();
            await gate;
            return value;
          });

      /// Opens every gate a failed run left shut, so its held transactions
      /// end before the next run.
      void openGates(List<Completer<void>> gates) {
        for (final gate in gates) {
          if (!gate.isCompleted) gate.complete();
        }
      }

      KeyWatch startWatch(KeyStore store, List<FirstAdminToken?> tokens) {
        final watch = KeyWatch(
          keys: benchKeys,
          store: store,
          log: bench.lines.add,
          announce: tokens.add,
          periodic: false,
        );
        addTearDown(watch.stop);
        return watch;
      }

      /// Makes the first admin through [service] with [token]; returns
      /// whether a live session exists for them afterwards.
      Future<void> firstAdmin(
        SignInService service,
        FakeMailQueue queue,
        String token,
      ) async {
        expect(
          await service.requestClaim(token, 'jonas@example.org'),
          same(const RequestAnswered()),
        );
        final answer = await service.enterClaim(
          token,
          'jonas@example.org',
          queue.mails.last.code,
        );
        expect(answer, isA<EntrySignedIn>());
        expect(await bench.liveSessions((answer as EntrySignedIn).personId), 1);
      }

      const forms = {
        'plain': ResetFlags(),
        'flagged': ResetFlags(newServiceSecret: true),
        'origin only': ResetFlags(newConsoleOrigin: true),
      };

      for (final MapEntry(key: form, value: flags) in forms.entries) {
        group('SI28l a reset races the first start ($form)', () {
          test('the reset holds the bootstrap lock first', () async {
            final queue = FakeMailQueue();
            final service = bench.service(queue: queue);
            final reached = Completer<void>();
            final gate = Completer<void>();
            addTearDown(() => openGates([gate]));
            final reset = runAccessCommand(
              EndAllSessionsCommand(flags),
              benchKeys,
              held(bench.transact(), reached, gate.future),
            );
            await reached.future;
            final tokens = <FirstAdminToken?>[];
            final watch = startWatch(
              SqlKeyStore(benchKeys, bench.transact()),
              tokens,
            );
            final starting = watch.start();
            await bench.waitForLockWaiter('pg_advisory_xact_lock');
            expect(await advisoryWaiters(), greaterThan(0));
            // A claim while the start is blocked: the process is not ready,
            // and the key check does not exist yet.
            expect(watch.ready, isFalse);
            expect(
              await service.requestClaim(
                FirstAdminToken.generate().text,
                'jonas@example.org',
              ),
              same(const RequestUnavailable()),
            );
            gate.complete();
            final outcome = await reset;
            expect(outcome.exitCode, 0, reason: outcome.message);
            expect(outcome.message, contains('Ended 0 sessions'));
            expect(outcome.message, contains('No key check exists yet'));
            await starting;
            expect(watch.ready, isTrue);
            expect(
              await rows('SELECT rotation FROM access_key_check'),
              [
                [1],
              ],
            );
            expect(
              await rows(
                'SELECT kind, "actorRef", "eventCount" FROM access_event',
              ),
              [
                ['reset', 'command', 0],
              ],
            );
            final token = tokens.single!;
            expect(
              await rows('SELECT "tokenRotation" FROM first_admin'),
              [
                [1],
              ],
            );
            await firstAdmin(service, queue, token.text);
          });

          test('the start creates the rows first', () async {
            final queue = FakeMailQueue();
            final service = bench.service(queue: queue);
            final reached = Completer<void>();
            final gate = Completer<void>();
            final setupGate = Completer<void>();
            addTearDown(() => openGates([gate, setupGate]));
            var transactions = 0;
            // The start's second transaction creates the rows.
            Future<TxResult<T>> startTransact<T>(
              Future<T> Function(SqlTx tx) body,
            ) => ++transactions == 2
                ? held(bench.transact(), reached, gate.future)<T>(body)
                : bench.transact()<T>(body);
            final tokens = <FirstAdminToken?>[];
            final watch = startWatch(
              _GatedSetup(
                SqlKeyStore(benchKeys, startTransact),
                setupGate.future,
              ),
              tokens,
            );
            final starting = watch.start();
            await reached.future;
            final reset = runAccessCommand(
              EndAllSessionsCommand(flags),
              benchKeys,
              bench.transact(),
            );
            await bench.waitForLockWaiter('pg_advisory_xact_lock');
            expect(await advisoryWaiters(), greaterThan(0));
            gate.complete();
            final outcome = await reset;
            expect(outcome.exitCode, 0, reason: outcome.message);
            expect(outcome.message, contains('Ended 0 sessions'));
            expect(outcome.message, contains('rotation 2'));
            // The reset found no token, claim or session.
            expect(
              await rows(
                'SELECT "tokenDigest" IS NULL, "claimId" FROM first_admin',
              ),
              [
                [true, null],
              ],
            );
            expect(await bench.liveSessions(), 0);
            setupGate.complete();
            await starting;
            await watch.tick();
            expect(watch.ready, isTrue);
            expect(
              await rows(
                'SELECT k.rotation, f."tokenRotation" '
                'FROM access_key_check k, first_admin f',
              ),
              [
                [2, 2],
              ],
            );
            expect(
              await rows(
                'SELECT kind, "actorRef", "eventCount" FROM access_event',
              ),
              [
                ['reset', 'command', 0],
              ],
            );
            await firstAdmin(
              service,
              queue,
              tokens.whereType<FirstAdminToken>().single.text,
            );
          });
        });
      }
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}

/// A key store whose setup waits for [gate] first.
final class _GatedSetup implements KeyStore {
  _GatedSetup(this.inner, this.gate);

  final KeyStore inner;
  final Future<void> gate;

  @override
  Future<TxResult<KeyRead>> read(Duration limit) => inner.read(limit);

  @override
  Future<(TxResult<GuardedSetup>, TokenWrite?)> setup(
    SetupMemory memory,
    Duration Function() elapsed,
  ) async {
    await gate;
    return inner.setup(memory, elapsed);
  }
}
