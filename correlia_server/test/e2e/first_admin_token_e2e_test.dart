// Processes here run in process, each with its own key watch, keys, setup
// memory, injected clock and output sink, against the shared embedded
// Postgres: the design asks tests that check which process printed a token
// to run setup in process with a sink the test reads, never to turn token
// printing on for a child server.
import 'dart:async';

import 'package:correlia_server/src/access/access_command.dart';
import 'package:correlia_server/src/access/first_admin_setup.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/person_access.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

const _jonas = 'jonas@example.org';

/// A second service secret, of process B.
const _otherSecret = 'correlia-other-service-secret-0123456789abcdef';

/// A third, for the key L of AC15j.
const _thirdSecret = 'correlia-third-service-secret-0123456789abcdef';

final _tokenPattern = RegExp(r'fa1\.[A-Za-z0-9_-]{43}');

const _tick = Duration(seconds: 10);

/// One api process run in process.
final class _Proc {
  _Proc(
    this.bench,
    this.secret, {
    required FakeMailQueue queue,
    Transact? setupTransact,
    this.afterSetupLocks,
  }) : keys = AccessKeys.fromSecret(secret, benchOrigin) {
    store = _Store(
      SqlKeyStore(
        keys,
        bench.transact(),
        setupTransact: setupTransact,
        afterSetupLocks: (tx) async => afterSetupLocks?.call(tx),
      ),
    );
    watch = KeyWatch(
      keys: keys,
      store: store,
      clock: () => clock,
      log: logged.add,
      periodic: false,
      onTokenWrite: (token, write) => writes.add((token, write)),
      announce: (token) => announceFirstAdmin(
        token,
        printToken: true,
        origin: benchOrigin,
        printLine: printed.add,
        log: logged.add,
      ),
    );
    store.clock = () => clock;
    service = SignInService(
      keys: keys,
      codeKey: derivedAccessKey(secret),
      transact: bench.transact(),
      mail: queue,
      log: logged.add,
    );
  }

  final SignInBench bench;
  final String secret;
  final AccessKeys keys;
  late final _Store store;
  late final KeyWatch watch;
  late final SignInService service;

  /// Runs inside setup once it holds both locks (a test hook).
  Future<void> Function(SqlTx tx)? afterSetupLocks;

  /// The process clock between ticks: each [step] moves it by its interval
  /// and then by the wall-clock time the tick's work took.
  Duration now = Duration.zero;

  /// Times the running tick's work, so the process clock moves during it.
  Stopwatch? _working;

  /// The process clock now, the running tick's work included.
  Duration get clock => now + (_working?.elapsed ?? Duration.zero);

  /// Standard error, the log and the committed token writes.
  final printed = <String>[];
  final logged = <String>[];
  final writes = <(FirstAdminToken, TokenWrite)>[];

  /// Every token printed, in order.
  List<String> get tokens => [
    for (final line in printed)
      for (final match in _tokenPattern.allMatches(line)) match[0]!,
  ];

  /// Whether a setup announced that another writer's token exists.
  bool get guided =>
      logged.any((line) => line.contains('Run `access first-admin-token`'));

  Future<void> start() => watch.start();

  /// Moves the clock one interval on and reads; the clock also moves by
  /// the time the read and any setup after it take.
  Future<void> step([Duration by = _tick]) async {
    now += by;
    final work = Stopwatch()..start();
    _working = work;
    try {
      await watch.tick();
    } finally {
      _working = null;
      now += work.elapsed;
    }
  }

  /// A claim request through this process: null (HTTP 503) while it is not
  /// ready, as the access steps answer before the method runs.
  Future<RequestAnswer?> ask(String token, [String address = _jonas]) async =>
      watch.ready ? service.requestClaim(token, address) : null;

  Future<EntryAnswer?> enter(String token, String code) async =>
      watch.ready ? service.enterClaim(token, _jonas, code) : null;
}

/// A key store whose reads fail while [failReads] and whose setup first
/// waits for [beforeSetup].
final class _Store implements KeyStore {
  _Store(this.inner);

  final KeyStore inner;
  var failReads = false;

  /// The owning process's clock.
  Duration Function() clock = () => Duration.zero;

  /// The process clock when each key read returned.
  final readsDoneAt = <Duration>[];
  Future<void>? beforeSetup;

  /// How long each setup took on the wall clock.
  final setupTimes = <Duration>[];

  @override
  Future<TxResult<KeyRead>> read(Duration limit) async {
    final result = failReads
        ? TxRolledBack<KeyRead>(StateError('test key read failure'))
        : await inner.read(limit);
    readsDoneAt.add(clock());
    return result;
  }

  @override
  Future<(TxResult<GuardedSetup>, TokenWrite?)> setup(
    SetupMemory memory,
    Duration Function() elapsed,
  ) async {
    await beforeSetup;
    final clock = Stopwatch()..start();
    try {
      return await inner.setup(memory, elapsed);
    } finally {
      setupTimes.add(clock.elapsed);
    }
  }
}

/// Transactions over [inner] whose next one, once [arm]ed, loses its
/// commit reply as the armed fault says.
final class _Faults {
  _Faults(this.inner);

  final Transact inner;
  CommitFault? _next;

  /// How many transactions a fault hit.
  var hits = 0;

  /// Faults the next transaction's commit with [fault].
  void arm(CommitFault fault) => _next = fault;

  Transact get transact => <T>(Future<T> Function(SqlTx tx) body) async {
    final fault = _next;
    _next = null;
    if (fault == null) return inner<T>(body);
    final armed = ArmedTransact(inner, fault)..arm();
    final result = await armed.transact<T>(body);
    hits += armed.hits;
    return result;
  };
}

/// The surviving token on the guard row, read on an independent connection.
typedef _Row = ({int generation, String? writer, int? rotation, bool live});

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  withServerpod(
    'first admin tokens across processes',
    (builder, endpoints) {
      late SignInBench bench;
      late FakeMailQueue queue;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        queue = FakeMailQueue();
      });

      _Proc proc(
        String secret, {
        Transact? setupTransact,
        Future<void> Function(SqlTx tx)? afterSetupLocks,
      }) {
        final p = _Proc(
          bench,
          secret,
          queue: queue,
          setupTransact: setupTransact,
          afterSetupLocks: afterSetupLocks,
        );
        addTearDown(p.watch.stop);
        return p;
      }

      Future<_Row> row() async {
        final rows = await bench.session.db.unsafeQuery('''
          SELECT generation, encode("tokenWriterId", 'hex'), "tokenRotation",
            "tokenDigest" IS NOT NULL
          FROM first_admin WHERE slot = 1
        ''');
        final [generation, writer, rotation, live] = rows.single.toList();
        return (
          generation: generation! as int,
          writer: writer as String?,
          rotation: rotation as int?,
          live: live! as bool,
        );
      }

      Future<({String hmac, int rotation})> keyCheck() async {
        final rows = await bench.session.db.unsafeQuery(
          "SELECT encode(\"checkHmac\", 'hex'), rotation FROM access_key_check",
        );
        final [hmac, rotation] = rows.single.toList();
        return (hmac: hmac! as String, rotation: rotation! as int);
      }

      Future<CommandOutcome> command(AccessCommand command, AccessKeys keys) =>
          runAccessCommand(command, keys, bench.transact());

      Future<String> tokenCommand([AccessKeys? keys]) async {
        final outcome = await command(
          const FirstAdminTokenCommand(),
          keys ?? benchKeys,
        );
        expect(outcome.exitCode, 0, reason: outcome.message);
        return _tokenPattern.firstMatch(outcome.message)![0]!;
      }

      Future<void> reset(
        AccessKeys keys, {
        bool secret = false,
        bool origin = false,
      }) async {
        final outcome = await command(
          EndAllSessionsCommand(
            ResetFlags(newServiceSecret: secret, newConsoleOrigin: origin),
          ),
          keys,
        );
        expect(outcome.exitCode, 0, reason: outcome.message);
      }

      /// Asks for a claim with [token] through [p] and returns the code.
      Future<String> claim(_Proc p, String token) async {
        expect(await p.ask(token), same(const RequestAnswered()));
        return queue.mails.last.code;
      }

      Future<bool> adminExists() async =>
          (await bench.session.db.unsafeQuery(
                "SELECT EXISTS (SELECT 1 FROM person WHERE role = 'admin' "
                "AND state = 'active')",
              )).single[0]!
              as bool;

      Matcher writtenBy(TokenWrite write) => isA<_Row>()
          .having((r) => r.generation, 'generation', write.generation)
          .having((r) => r.writer, 'writer', _hex(write.writerId));

      test('AC15e a process with the wrong key', () async {
        final a = proc(testServiceSecret);
        await a.start();
        final [token] = a.tokens;
        final code = await claim(a, token);
        final before = await row();
        final b = proc(_otherSecret);
        await b.start();
        expect(b.printed, isEmpty);
        expect(b.writes, isEmpty);
        expect(b.watch.ready, isFalse);
        expect(b.watch.unmetCheck, AccessCheckName.accessKey);
        expect(await row(), before);
        expect(await a.enter(token, code), isA<EntrySignedIn>());
        expect(await adminExists(), isTrue);
      });

      test('AC15g a waiting process recovers while no admin exists', () async {
        final a = proc(testServiceSecret);
        await a.start();
        final [earlier] = a.tokens;
        final b = proc(_otherSecret);
        await b.start();
        expect(b.watch.ready, isFalse);
        await reset(b.keys, secret: true);
        final resetAt = b.now;
        await b.step();
        expect(b.watch.ready, isTrue);
        expect(b.now - resetAt, lessThanOrEqualTo(const Duration(seconds: 17)));
        final [token] = b.tokens;
        expect(await b.ask(earlier), same(const RequestTokenRefused()));
        final code = await claim(b, token);
        await a.step();
        expect(a.watch.ready, isFalse);
        expect(await a.ask(token), isNull);
        expect(await b.enter(token, code), isA<EntrySignedIn>());
      });

      group('AC15j a key that returns to an earlier value', () {
        for (final failing in [false, true]) {
          test(
            failing
                ? 'its reads fail across both resets'
                : 'its reads '
                      'succeed',
            () async {
              final a = proc(testServiceSecret);
              await a.start();
              final [t] = a.tokens;
              final start = await keyCheck();
              if (failing) a.store.failReads = true;
              await reset(
                AccessKeys.fromSecret(_thirdSecret, benchOrigin),
                secret: true,
              );
              if (failing) {
                await a.step();
                // The verdict lapses 20 s after its read started.
                await a.step();
              }
              // The reset ended the token: no claim from here on.
              final mails = queue.mails.length;
              expect(await a.ask(t), isNot(same(const RequestAnswered())));
              await reset(a.keys, secret: true);
              final now = await keyCheck();
              expect(now.hmac, start.hmac);
              expect(now.rotation, start.rotation + 2);
              expect(await a.ask(t), isNot(same(const RequestAnswered())));
              expect(queue.mails, hasLength(mails));
              a.store.failReads = false;
              await a.step();
              expect(a.watch.ready, isTrue);
              expect(a.tokens, hasLength(2));
              final fresh = a.tokens.last;
              expect(fresh, isNot(t));
              expect(await a.ask(t), same(const RequestTokenRefused()));
              expect(await a.ask(fresh), same(const RequestAnswered()));
            },
          );
        }
      });

      test('AC15k a flagged reset with the matching key', () async {
        final a = proc(testServiceSecret);
        await a.start();
        final [t] = a.tokens;
        final before = await keyCheck();
        await reset(a.keys, secret: true);
        final after = await keyCheck();
        expect(after.hmac, before.hmac);
        expect(after.rotation, before.rotation + 1);
        await a.step();
        expect(a.watch.ready, isTrue);
        expect(await a.ask(t), same(const RequestTokenRefused()));
        final fresh = a.tokens.last;
        expect(fresh, isNot(t));
        expect(await a.ask(fresh), same(const RequestAnswered()));
      });

      test('AC15l a plain reset keeps the token', () async {
        final a = proc(testServiceSecret);
        final b = proc(testServiceSecret);
        await a.start();
        await b.start();
        final t = b.tokens.single;
        final before = await keyCheck();
        await reset(a.keys);
        expect((await keyCheck()).rotation, before.rotation + 1);
        final printed = [a.printed.length, b.printed.length];
        final written = [a.writes.length, b.writes.length];
        await a.step();
        await b.step();
        expect([a.printed.length, b.printed.length], printed);
        expect([a.writes.length, b.writes.length], written);
        expect(a.watch.ready && b.watch.ready, isTrue);
        expect(await a.ask(t), same(const RequestAnswered()));
      });

      group('AC15m two processes after a flagged reset', () {
        for (final aFirst in [true, false]) {
          test(
            aFirst ? 'A takes the guard first' : 'B takes the guard first',
            () async {
              final a = proc(testServiceSecret);
              final b = proc(testServiceSecret);
              await a.start();
              await b.start();
              await reset(a.keys, secret: true);
              final (first, second) = aFirst ? (a, b) : (b, a);
              final holding = Completer<void>();
              final release = Completer<void>();
              first.afterSetupLocks = (tx) async {
                holding.complete();
                await release.future;
              };
              second.store.beforeSetup = holding.future;
              final writes = [first.writes.length, second.writes.length];
              final one = first.step();
              final two = second.step();
              await holding.future;
              await bench.waitForLockWaiter('pg_advisory_xact_lock');
              release.complete();
              await Future.wait([one, two]);
              expect(first.writes, hasLength(writes[0] + 1));
              expect(second.writes, hasLength(writes[1]));
              expect(second.guided, isTrue);
              expect(await row(), writtenBy(first.writes.last.$2));
              final token = first.tokens.last;
              expect(await second.ask(token), same(const RequestAnswered()));
              for (final stale in second.tokens) {
                expect(
                  await second.ask(stale),
                  same(const RequestTokenRefused()),
                );
              }
            },
          );
        }
      });

      group('AC15n a lost setup reply', () {
        /// A and B completed setup, then a flagged reset with their key.
        Future<(_Proc, _Proc, _Faults)> afterReset() async {
          final armed = _Faults(bench.transact());
          final a = proc(testServiceSecret, setupTransact: armed.transact);
          final b = proc(testServiceSecret);
          await a.start();
          await b.start();
          await reset(a.keys, secret: true);
          return (a, b, armed);
        }

        test('(1) A writes T1 and loses the reply', () async {
          final (a, _, armed) = await afterReset();
          final printed = a.tokens.length;
          armed.arm(CommitFault.applied);
          await a.step();
          expect(armed.hits, 1);
          expect(a.watch.ready, isFalse);
          final t1 = await row();
          expect(a.tokens, hasLength(printed));
          await a.step();
          expect(a.watch.ready, isTrue);
          expect(a.tokens, hasLength(printed + 1));
          final t4 = await row();
          expect(t4.generation, t1.generation + 1);
          expect(t4, writtenBy(a.writes.last.$2));
          expect(await a.ask(a.tokens.last), same(const RequestAnswered()));
        });

        test('(2) B prints T2, A finds it and loses that reply', () async {
          final (a, b, armed) = await afterReset();
          // Both read the new rotation with no live token; B takes the guard
          // first, and A's setup then finds T2 under it.
          final holding = Completer<void>();
          final release = Completer<void>();
          b.afterSetupLocks = (tx) async {
            holding.complete();
            await release.future;
          };
          a.store.beforeSetup = holding.future;
          armed.arm(CommitFault.applied);
          final written = a.writes.length;
          final bStep = b.step();
          final aStep = a.step();
          await holding.future;
          await bench.waitForLockWaiter('pg_advisory_xact_lock');
          release.complete();
          await Future.wait([bStep, aStep]);
          b.afterSetupLocks = null;
          a.store.beforeSetup = null;
          final t2 = b.tokens.last;
          final surviving = await row();
          expect(surviving, writtenBy(b.writes.last.$2));
          expect(armed.hits, 1);
          expect(a.writes, hasLength(written));
          expect(a.watch.ready, isFalse);
          final code = await claim(b, t2);
          await a.step();
          expect(a.writes, hasLength(written));
          expect(await row(), surviving);
          expect(await a.enter(t2, code), isA<EntrySignedIn>());
        });

        test('(3) the token command prints T3 before A reads', () async {
          final (a, _, armed) = await afterReset();
          armed.arm(CommitFault.applied);
          await a.step();
          final t3 = await tokenCommand();
          final surviving = await row();
          final printed = a.tokens.length;
          await a.step();
          expect(a.tokens, hasLength(printed));
          expect(await row(), surviving);
          expect(a.watch.ready, isTrue);
          expect(await a.ask(t3), same(const RequestAnswered()));
        });

        test('(4) a plain reset commits before A reads', () async {
          final (a, _, armed) = await afterReset();
          final printed = a.tokens.length;
          armed.arm(CommitFault.applied);
          await a.step();
          final t1 = await row();
          await reset(a.keys);
          await a.step();
          expect(a.tokens, hasLength(printed + 1));
          final now = await row();
          expect(now.generation, t1.generation + 1);
          expect(now, writtenBy(a.writes.last.$2));
          expect(await a.ask(a.tokens.last), same(const RequestAnswered()));
        });
      });

      group('AC15o a restart whose replacement does not commit', () {
        /// Asks for a claim with [token] through a ready process of the test
        /// key, and returns the code.
        Future<String> claimWith(String token) async {
          expect(
            await bench.service(queue: queue).requestClaim(token, _jonas),
            same(const RequestAnswered()),
          );
          return queue.mails.last.code;
        }

        /// T0 live with a pending claim; A then starts and its first setup's
        /// commit goes wrong as [fault] says.
        Future<(_Proc, _Faults, String, String)> restart(
          CommitFault fault,
        ) async {
          final t0 = await tokenCommand();
          final code = await claimWith(t0);
          final faults = _Faults(bench.transact());
          final a = proc(testServiceSecret, setupTransact: faults.transact);
          faults.arm(fault);
          await a.start();
          expect(faults.hits, 1);
          expect(a.watch.ready, isFalse);
          expect(a.tokens, isEmpty);
          return (a, faults, t0, code);
        }

        test('(1) T1 does not commit', () async {
          final (a, _, t0, code) = await restart(CommitFault.notApplied);
          await a.step();
          expect(a.watch.ready, isTrue);
          final [fresh] = a.tokens;
          expect(await row(), writtenBy(a.writes.single.$2));
          expect(await a.enter(t0, code), isA<EntryTokenRefused>());
          await bench.advance(const Duration(minutes: 1));
          expect(await a.ask(t0), same(const RequestTokenRefused()));
          expect(await a.ask(fresh), same(const RequestAnswered()));
        });

        test('(2) T2 also has an unknown outcome and commits', () async {
          final (a, faults, t0, _) = await restart(CommitFault.notApplied);
          faults.arm(CommitFault.applied);
          await a.step();
          expect(faults.hits, 2);
          expect(a.watch.ready, isFalse);
          final t2 = await row();
          await a.step();
          expect(a.watch.ready, isTrue);
          final [fresh] = a.tokens;
          final now = await row();
          expect(now.generation, t2.generation + 1);
          expect(now, writtenBy(a.writes.single.$2));
          await bench.advance(const Duration(minutes: 1));
          expect(await a.ask(t0), same(const RequestTokenRefused()));
          expect(await a.ask(fresh), same(const RequestAnswered()));
        });

        test('(3) a plain reset commits before A reads', () async {
          final (a, _, t0, code) = await restart(CommitFault.notApplied);
          final t0Row = await row();
          await reset(a.keys);
          final carried = await row();
          expect(carried.generation, t0Row.generation);
          expect(carried.rotation, t0Row.rotation! + 1);
          await a.step();
          expect(a.watch.ready, isTrue);
          final [fresh] = a.tokens;
          expect(await row(), writtenBy(a.writes.single.$2));
          expect(await a.enter(t0, code), isA<EntryTokenRefused>());
          await bench.advance(const Duration(minutes: 1));
          expect(await a.ask(fresh), same(const RequestAnswered()));
        });

        test('(4) the token command prints T3 before A reads', () async {
          final (a, _, _, _) = await restart(CommitFault.notApplied);
          final t3 = await tokenCommand();
          final surviving = await row();
          await a.step();
          expect(a.watch.ready, isTrue);
          expect(a.tokens, isEmpty);
          expect(await row(), surviving);
          await bench.advance(const Duration(minutes: 1));
          expect(await a.ask(t3), same(const RequestAnswered()));
        });

        test('(5) T1 commits unseen and T2 does not commit', () async {
          final (a, faults, t0, _) = await restart(CommitFault.applied);
          // T1 was never printed; its row is the proof it is A's.
          final t1 = await row();
          faults.arm(CommitFault.notApplied);
          await a.step();
          expect(faults.hits, 2);
          expect(a.watch.ready, isFalse);
          expect(await row(), t1);
          await a.step();
          expect(a.watch.ready, isTrue);
          final [fresh] = a.tokens;
          final now = await row();
          expect(now.generation, greaterThan(t1.generation));
          expect(now.writer, isNot(t1.writer));
          expect(now, writtenBy(a.writes.single.$2));
          await bench.advance(const Duration(minutes: 1));
          expect(await a.ask(t0), same(const RequestTokenRefused()));
          expect(await a.ask(fresh), same(const RequestAnswered()));
        });

        for (final claimed in [false, true]) {
          test(
            claimed
                ? '(7) the holder of T3 claims before A recovers'
                : '(6) an origin-only reset carries T3 to a new rotation',
            () async {
              final (a, _, _, _) = await restart(CommitFault.notApplied);
              final t3 = await tokenCommand();
              await reset(a.keys, origin: true);
              String? code;
              if (claimed) {
                await bench.advance(const Duration(minutes: 1));
                code = await claimWith(t3);
              }
              final surviving = await row();
              await a.step();
              expect(a.watch.ready, isTrue);
              expect(a.tokens, isEmpty);
              expect(a.guided, isTrue);
              expect(await row(), surviving);
              if (code != null) {
                expect(await a.enter(t3, code), isA<EntrySignedIn>());
              } else {
                await bench.advance(const Duration(minutes: 1));
                expect(await a.ask(t3), same(const RequestAnswered()));
              }
            },
          );
        }
      });

      test(
        'AC15h a waiting process recovers after the first admin exists',
        () async {
          final a = proc(testServiceSecret);
          await a.start();
          final b = proc(_otherSecret);
          await b.start();
          expect(b.watch.ready, isFalse);
          final code = await claim(a, a.tokens.single);
          expect(await a.enter(a.tokens.single, code), isA<EntrySignedIn>());
          await reset(b.keys, secret: true);
          final resetAt = b.now;
          await b.step();
          expect(b.watch.ready, isTrue);
          expect(
            b.now - resetAt,
            lessThanOrEqualTo(const Duration(seconds: 17)),
          );
          expect(b.printed, isEmpty);
          expect(b.writes, isEmpty);
        },
      );

      group('AC15i setup waits while another holds the guard', () {
        test('a hook holds the guard for 25 s', () async {
          final a = proc(testServiceSecret);
          await a.start();
          final b = proc(_otherSecret);
          await b.start();
          await reset(b.keys, secret: true);
          final resetAt = b.now;
          final release = await bench.hold((session, tx) async {
            await session.db.unsafeQuery(
              'SELECT 1 FROM first_admin WHERE slot = 1 FOR UPDATE',
              transaction: tx,
            );
          });
          // Ticks at 10 and 20 s meet the held guard. The key verdict,
          // not the setup that waits for the guard, comes within 12 s.
          await b.step();
          expect(
            b.store.readsDoneAt.last - resetAt,
            lessThanOrEqualTo(const Duration(seconds: 12)),
          );
          expect(b.watch.unmetCheck, AccessCheckName.firstAdminSetup);
          await b.step();
          expect(b.watch.unmetCheck, AccessCheckName.firstAdminSetup);
          for (final took in b.store.setupTimes) {
            expect(took, greaterThanOrEqualTo(const Duration(seconds: 2)));
            expect(took, lessThan(const Duration(seconds: 4)));
          }
          expect(b.store.setupTimes, hasLength(2));
          expect(
            b.logged.where(
              (l) => l.startsWith('First-admin setup rolled back'),
            ),
            hasLength(2),
          );
          // The hook releases at 25 s; the attempt at 30 s commits.
          await release();
          await b.step();
          expect(b.watch.ready, isTrue);
          expect(b.tokens, hasLength(1));
        });

        test(
          'two never-ready processes read a matching key in one tick',
          () async {
            final a = proc(testServiceSecret);
            await a.start();
            final c = proc(_otherSecret);
            final d = proc(_otherSecret);
            await c.start();
            await d.start();
            await reset(c.keys, secret: true);
            await Future.wait([c.step(), d.step()]);
            expect(c.watch.ready && d.watch.ready, isTrue);
            final writes = [...c.writes, ...d.writes]
              ..sort((x, y) => x.$2.generation.compareTo(y.$2.generation));
            expect(await row(), writtenBy(writes.last.$2));
            final last = writes.last.$1.text;
            for (final (token, _) in writes) {
              expect(
                await c.ask(token.text),
                token.text == last
                    ? same(const RequestAnswered())
                    : same(const RequestTokenRefused()),
              );
            }
          },
        );
      });

      test('AC15f two first starts with different secrets', () async {
        await bench.clear();
        final a = proc(testServiceSecret);
        final b = proc(_otherSecret);
        await Future.wait([a.start(), b.start()]);
        final rows = await bench.session.db.unsafeQuery(
          'SELECT count(*) FROM access_key_check',
        );
        expect(rows.single[0], 1);
        final holder = (await keyCheck()).hmac == _hex(a.keys.hmac) ? a : b;
        final other = identical(holder, a) ? b : a;
        expect(other.printed, isEmpty);
        expect(other.writes, isEmpty);
        final [token] = holder.tokens;
        expect(await holder.ask(token), same(const RequestAnswered()));
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['e2e'],
  );
}
