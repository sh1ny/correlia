@Timeout(Duration(minutes: 6))
@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/access/access_command.dart';
import 'package:correlia_server/src/access/access_rules.dart';
import 'package:correlia_server/src/access/command_database.dart';
import 'package:correlia_server/src/access/first_admin_setup.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/session_manager.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/ingest/icinga2/stream/database.dart';
import 'package:path/path.dart' as p;
import 'package:postgres/postgres.dart' as pg;
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/access_process.dart' show accessEnvironment, originOf;
import '../support/child_server.dart';
import '../support/person_access.dart' show testServiceSecret;
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

const _ana = 'ana@example.org';
const _jonas = 'jonas@example.org';
const _eve = 'eve@example.org';
const _olga = 'olga@example.org';

final _tokenPattern = RegExp(r'fa1\.[A-Za-z0-9_-]{43}');

/// Keys from another service secret, at the bench's origin.
final _otherKeys = AccessKeys.fromSecret(
  'correlia-other-service-secret-0123456789abcdef',
  benchOrigin,
);

/// The bench's secret at another console origin.
final _otherOrigin = AccessKeys.fromSecret(
  testServiceSecret,
  'http://localhost:8099',
);

const _plain = EndAllSessionsCommand(ResetFlags());
const _flagged = EndAllSessionsCommand(ResetFlags(newServiceSecret: true));
const _originOnly = EndAllSessionsCommand(ResetFlags(newConsoleOrigin: true));
const _bothFlags = EndAllSessionsCommand(
  ResetFlags(newServiceSecret: true, newConsoleOrigin: true),
);

InviteCommand _invite(String address) => InviteCommand((
  address: address,
  role: PersonRole.viewer,
  displayName: null,
));

void main() {
  group('AC21b no database', () {
    late Directory serverDir;
    late int closedPort;

    setUp(() async {
      serverDir = Directory.systemTemp.createTempSync('correlia-command-');
      addTearDown(() => serverDir.deleteSync(recursive: true));
      // A port that nothing listens on: bound, then given back.
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      closedPort = socket.port;
      await socket.close();
      Directory(p.join(serverDir.path, 'config')).createSync();
      final config = File('config/test.yaml')
          .readAsStringSync()
          .replaceFirst(RegExp(r'\n  dataPath: .*'), '')
          .replaceFirst('host: localhost\n', 'host: 127.0.0.1\n')
          .replaceFirst(
            RegExp(r'\n  port: 0\n  name:'),
            '\n  port: $closedPort\n  name:',
          );
      File(
        p.join(serverDir.path, 'config', 'test.yaml'),
      ).writeAsStringSync(config);
      File(
        p.join(serverDir.path, 'config', 'passwords.yaml'),
      ).writeAsStringSync(
        "test:\n  database: 'unused'\n  serviceSecret: '$testServiceSecret'\n",
      );
    });

    test('each command changes nothing, says the database is not reachable '
        'and exits 1 within 5 seconds', () async {
      for (final args in [
        ['invite', _ana, 'viewer'],
        ['first-admin-token'],
        ['end-all-sessions'],
        ['end-all-sessions', '--accept-new-service-secret'],
      ]) {
        final err = _Sink();
        final out = _Sink();
        final clock = Stopwatch()..start();
        final status = await runAccessCommandLine(
          ['access', ...args, '--mode', 'test'],
          environment: {'SERVERPOD_ALLOWED_ORIGINS': benchOrigin},
          out: out.sink,
          err: err.sink,
          serverDir: serverDir.path,
        );
        expect(clock.elapsed, lessThan(admissionLimit), reason: '$args');
        expect(status, 1, reason: '$args');
        expect(await out.text, isEmpty);
        final text = await err.text;
        expect(text, contains('the database is not reachable'));
        expect(text, contains('Nothing changed'));
        expect(text, isNot(contains(testServiceSecret)));
      }
    });
  });

  withServerpod(
    'people commands and the database',
    (builder, _) {
      late SignInBench bench;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
      });

      Future<List<List<Object?>>> rows(String sql) async => [
        for (final row in await bench.session.db.unsafeQuery(sql)) row.toList(),
      ];

      Future<int> count(String sql) async =>
          (await rows(sql)).single[0]! as int;

      Future<List<String>> admins() async => [
        for (final row in await rows('''
          SELECT email FROM person WHERE role = 'admin' AND state = 'active'
          ORDER BY id
        '''))
          row[0]! as String,
      ];

      Future<CommandOutcome> run(
        AccessCommand command, {
        AccessKeys? keys,
        Transact? transact,
        Future<void> Function()? beforeCommit,
        Duration Function()? elapsed,
      }) => runAccessCommand(
        command,
        keys ?? benchKeys,
        transact ?? bench.transact(),
        beforeCommit: beforeCommit,
        elapsed: elapsed,
      );

      /// Starts [command] and holds its transaction, with every lock it
      /// took, until the returned release is called; resolves once it
      /// holds them.
      Future<({Future<CommandOutcome> outcome, void Function() release})> held(
        AccessCommand command, {
        AccessKeys? keys,
      }) async {
        final reached = Completer<void>();
        final gate = Completer<void>();
        addTearDown(() {
          if (!gate.isCompleted) gate.complete();
        });
        final outcome = run(
          command,
          keys: keys,
          beforeCommit: () async {
            reached.complete();
            await gate.future;
          },
        );
        await reached.future;
        return (outcome: outcome, release: gate.complete);
      }

      Future<String> tokenCommand() async {
        final outcome = await run(const FirstAdminTokenCommand());
        expect(outcome.exitCode, 0, reason: outcome.message);
        return _tokenPattern.firstMatch(outcome.message)![0]!;
      }

      /// Asks for a claim code for [address] with [token] through
      /// [service], which must be accepted, and returns it.
      Future<String> claim(
        SignInService service,
        FakeMailQueue queue,
        String token,
        String address,
      ) async {
        // Claims share a limit of one a minute.
        await bench.advance(const Duration(minutes: 1));
        final before = queue.mails.length;
        expect(
          await service.requestClaim(token, address),
          same(const RequestAnswered()),
        );
        expect(queue.mails, hasLength(before + 1), reason: 'no claim mail');
        return queue.mails.last.code;
      }

      /// The first admin's token state: the token's rotation and whether a
      /// token and a claim exist.
      Future<({int? rotation, bool token, bool claim, int generation})>
      guard() async {
        final [rotation, token, claim, generation] = (await rows('''
          SELECT "tokenRotation", "tokenDigest" IS NOT NULL,
            "claimId" IS NOT NULL, generation
          FROM first_admin
        ''')).single;
        return (
          rotation: rotation as int?,
          token: token! as bool,
          claim: claim! as bool,
          generation: generation! as int,
        );
      }

      test('AC21e ending every session after a restore', () async {
        final admin = await bench.person(
          _jonas,
          state: 'active',
          role: 'admin',
        );
        final ana = await bench.person(_ana, state: 'active');
        final eve = await bench.person(_eve, state: 'active');
        final adminSession = await bench.signIn(admin, _jonas);
        final anaSession = await bench.signIn(ana, _ana);
        // Ana has a pending code; Eve's code was issued before the reset.
        await bench.seedCode(ana, '111111', challenge: 2);
        await bench.seedCode(eve, '222222', challenge: 2);
        final queue = FakeMailQueue();
        final service = bench.service(queue: queue);

        final reset = await held(_plain);
        final waiting = service.enterCode(_eve, '222222');
        await bench.waitForLockWaiter('"emailKey" =');
        reset.release();
        final outcome = await reset.outcome;
        expect(outcome.exitCode, 0, reason: outcome.message);
        expect(await waiting, isA<EntryRefused>());

        for (final s in [adminSession, anaSession]) {
          expect((await bench.sessionRow(s.sessionId)).reason, 'reset');
        }
        expect(await service.enterCode(_ana, '111111'), isA<EntryRefused>());
        expect(await service.requestCode(_eve), same(const RequestAnswered()));
        expect(
          await service.enterCode(_eve, queue.mails.last.code),
          isA<EntrySignedIn>(),
        );
        expect(
          await rows('''
            SELECT kind, "actorRef", "eventCount" FROM access_event
            WHERE kind = 'reset'
          '''),
          [
            ['reset', 'command', 2],
          ],
        );
      });

      test('AC21g a reset before the first admin', () async {
        final queue = FakeMailQueue();
        final service = bench.service(queue: queue);
        final token = await tokenCommand();
        final code = await claim(service, queue, token, _jonas);
        final outcome = await run(_plain);
        expect(outcome.exitCode, 0, reason: outcome.message);
        expect(
          await service.enterClaim(token, _jonas, code),
          isA<EntryRefused>(),
        );
        final next = await claim(service, queue, token, _jonas);
        expect(
          await service.enterClaim(token, _jonas, next),
          isA<EntrySignedIn>(),
        );
        expect(await admins(), [_jonas]);
      });

      test("AC21h an admin's change that commits before a reset", () async {
        // The person has a lower id than the admin.
        final olga = await bench.person(
          _olga,
          state: 'active',
          role: 'operator',
        );
        final admin = await bench.person(
          _jonas,
          state: 'active',
          role: 'admin',
        );
        expect(olga, lessThan(admin));
        final adminSession = await bench.signIn(admin, _jonas);
        final locked = Completer<void>();
        final gate = Completer<void>();
        addTearDown(() {
          if (!gate.isCompleted) gate.complete();
        });
        final manager = bench.sessions(
          probe: (step) async {
            if (step != SessionChangeStep.afterLocks) return;
            locked.complete();
            await gate.future;
          },
        );
        final lowering = manager.changeRole(
          adminId: admin,
          adminSessionId: adminSession.sessionId,
          targetId: olga,
          role: PersonRole.viewer,
        );
        await locked.future;
        final reset = run(_plain);
        await bench.waitForLockWaiter('FROM first_admin WHERE slot = 1');
        gate.complete();
        expect(await lowering, isA<SessionsEnded>());
        final outcome = await reset;
        expect(outcome.exitCode, 0, reason: outcome.message);
        expect(
          await rows("SELECT role FROM person WHERE id = $olga"),
          [
            ['viewer'],
          ],
        );
        expect(
          (await bench.sessionRow(adminSession.sessionId)).reason,
          'reset',
        );
      });

      group("AC21h2 an admin's change that waits behind a reset", () {
        late int olga;
        late int admin;
        late BenchSession adminSession;

        setUp(() async {
          olga = await bench.person(_olga, state: 'active', role: 'operator');
          admin = await bench.person(_jonas, state: 'active', role: 'admin');
          adminSession = await bench.signIn(admin, _jonas);
        });

        Future<SessionChange> lower(SessionManager manager) =>
            manager.changeRole(
              adminId: admin,
              adminSessionId: adminSession.sessionId,
              targetId: olga,
              role: PersonRole.viewer,
            );

        Future<void> expectUnchanged() async => expect(
          await rows("SELECT role, state FROM person WHERE id = $olga"),
          [
            ['operator', 'active'],
          ],
        );

        test('the reset commits in time: 401', () async {
          final reset = await held(_plain);
          final lowering = lower(bench.sessions());
          await bench.waitForLockWaiter('FROM first_admin WHERE slot = 1');
          reset.release();
          expect((await reset.outcome).exitCode, 0);
          expect(
            await lowering,
            isA<SessionChangeRefused>().having(
              (r) => r.refusal,
              'refusal',
              SessionRefusal.signedOut,
            ),
          );
          await expectUnchanged();
        });

        test('the lowering is sent after the reset: 401', () async {
          expect((await run(_plain)).exitCode, 0);
          expect(
            await lower(bench.sessions()),
            isA<SessionChangeRefused>().having(
              (r) => r.refusal,
              'refusal',
              SessionRefusal.signedOut,
            ),
          );
          await expectUnchanged();
        });

        test('the reset commits after the lock cutoff: 503', () async {
          final reset = await held(_plain);
          final manager = bench.sessions(
            transact: await bench.placesTransact(
              length: const Duration(milliseconds: 600),
            ),
          );
          expect(await lower(manager), isA<SessionChangeUnavailable>());
          reset.release();
          expect((await reset.outcome).exitCode, 0);
          await expectUnchanged();
        });
      });

      test("AC21m the first admin's entry commits before a reset", () async {
        final queue = FakeMailQueue();
        final token = await tokenCommand();
        final code = await claim(
          bench.service(queue: queue),
          queue,
          token,
          _jonas,
        );
        final locked = Completer<void>();
        final gate = Completer<void>();
        addTearDown(() {
          if (!gate.isCompleted) gate.complete();
        });
        final entering = bench
            .service(
              queue: queue,
              probe: (step, tx) async {
                if (step != SignInStep.budgetLock || locked.isCompleted) return;
                locked.complete();
                await gate.future;
              },
            )
            .enterClaim(token, _jonas, code);
        await locked.future;
        final reset = run(_plain);
        await bench.waitForLockWaiter('FROM first_admin WHERE slot = 1');
        gate.complete();
        final entry = await entering;
        expect(entry, isA<EntrySignedIn>());
        expect((await reset).exitCode, 0);
        expect(await admins(), [_jonas]);
        expect((await guard()).token, isFalse);
        expect(
          await rows('''
            SELECT s."endReason" FROM person_session s
            JOIN person p ON p.id = s."personId" WHERE p.email = '$_jonas'
          '''),
          [
            ['reset'],
          ],
        );
      });

      group("AC21n a reset commits before the first admin's entry", () {
        late FakeMailQueue queue;
        late SignInService service;
        late String token;
        late String code;

        setUp(() async {
          queue = FakeMailQueue();
          service = bench.service(queue: queue);
          token = await tokenCommand();
          code = await claim(service, queue, token, _jonas);
        });

        /// Holds [command], sends the claim's entry through [through], waits
        /// until the entry waits for the guard, then lets the reset commit
        /// and returns the entry's answer.
        Future<EntryAnswer> race(
          AccessCommand command, {
          AccessKeys? keys,
          SignInService? through,
        }) async {
          final reset = await held(command, keys: keys);
          final entering = (through ?? service).enterClaim(token, _jonas, code);
          await bench.waitForLockWaiter('FROM first_admin WHERE slot = 1');
          reset.release();
          final outcome = await reset.outcome;
          expect(outcome.exitCode, 0, reason: outcome.message);
          return entering;
        }

        /// A process start after a flagged reset: its setup writes the token
        /// it prints.
        Future<String> restart(AccessKeys keys) async {
          final clock = Stopwatch()..start();
          final result = await bench.transact()<GuardedSetup>(
            (tx) => guardedSetup(
              tx,
              keys,
              SetupMemory(),
              elapsed: () => clock.elapsed,
            ),
          );
          return switch (result) {
            TxCommitted(value: SetupWrote(:final token)) => token.text,
            _ => fail('the setup wrote no token: $result'),
          };
        }

        test('(1) a plain reset in time: code_refused', () async {
          expect(await race(_plain), isA<EntryRefused>());
          expect(await admins(), isEmpty);
          final next = await claim(service, queue, token, _jonas);
          expect(
            await service.enterClaim(token, _jonas, next),
            isA<EntrySignedIn>(),
          );
          expect(await admins(), [_jonas]);
        });

        test('(2) a plain reset after the lock cutoff: 503', () async {
          final reset = await held(_plain);
          final short = bench.service(
            queue: queue,
            deadline: const Duration(milliseconds: 600),
          );
          expect(
            await short.enterClaim(token, _jonas, code),
            isA<EntryUnavailable>(),
          );
          reset.release();
          expect((await reset.outcome).exitCode, 0);
          expect(await admins(), isEmpty);
          expect(
            await service.enterClaim(token, _jonas, code),
            isA<EntryRefused>(),
          );
        });

        test("(3) a flagged reset with the process's own key: "
            'token_refused', () async {
          expect(await race(_flagged), isA<EntryTokenRefused>());
          expect(
            await service.requestClaim(token, _jonas),
            isA<RequestTokenRefused>(),
          );
          final printed = await restart(benchKeys);
          final next = await claim(service, queue, printed, _jonas);
          expect(
            await service.enterClaim(printed, _jonas, next),
            isA<EntrySignedIn>(),
          );
          expect(await admins(), [_jonas]);
        });

        test('(4) a flagged reset with another key: 503', () async {
          expect(
            await race(_flagged, keys: _otherKeys),
            isA<EntryUnavailable>(),
          );
          expect(await admins(), isEmpty);
          final renewed = bench.service(queue: queue, keys: _otherKeys);
          expect(
            await renewed.requestClaim(token, _jonas),
            isA<RequestTokenRefused>(),
          );
        });

        test("(5) the origin-only reset with the process's own origin: "
            'code_refused, and the token stays valid', () async {
          final before = await guard();
          expect(await race(_originOnly), isA<EntryRefused>());
          final after = await guard();
          final rotation = (await rows(
            'SELECT rotation FROM access_key_check',
          )).single[0];
          expect(after.token, isTrue);
          expect(after.rotation, rotation);
          expect(after.rotation, before.rotation! + 1);
          expect(after.generation, before.generation);
          final next = await claim(service, queue, token, _jonas);
          expect(
            await service.enterClaim(token, _jonas, next),
            isA<EntrySignedIn>(),
          );
          expect(await admins(), [_jonas]);
        });

        test("(6) both flags with the process's own key and origin: "
            'token_refused', () async {
          expect(await race(_bothFlags), isA<EntryTokenRefused>());
          expect(
            await service.requestClaim(token, _jonas),
            isA<RequestTokenRefused>(),
          );
          final printed = await restart(benchKeys);
          final next = await claim(service, queue, printed, _jonas);
          expect(
            await service.enterClaim(printed, _jonas, next),
            isA<EntrySignedIn>(),
          );
        });

        test('(7) the origin-only reset records the waiting process\'s '
            'origin', () async {
          // A serves at origin O with its setup done; B waits at origin P.
          final aTokens = <FirstAdminToken?>[];
          final bTokens = <FirstAdminToken?>[];
          KeyWatch watch(AccessKeys keys, List<FirstAdminToken?> tokens) {
            final w = KeyWatch(
              keys: keys,
              store: SqlKeyStore(keys, bench.transact()),
              log: bench.lines.add,
              announce: tokens.add,
              periodic: false,
            );
            addTearDown(w.stop);
            return w;
          }

          final a = watch(benchKeys, aTokens);
          await a.start();
          expect(a.ready, isTrue);
          // A's first setup replaced the command's token: the live one is
          // the token A announced.
          final aToken = aTokens.whereType<FirstAdminToken>().single.text;
          expect(aToken, isNot(token));
          Future<Object?> digest() async => (await rows(
            'SELECT encode("tokenDigest", \'hex\') FROM first_admin',
          )).single[0];
          final aDigest = await digest();
          expect(aDigest, isNotNull);
          final b = watch(_otherOrigin, bTokens);
          await b.start();
          expect(b.ready, isFalse);
          final aService = bench.service(queue: queue);
          final bService = bench.service(queue: queue, keys: _otherOrigin);

          final outcome = await run(_originOnly, keys: _otherOrigin);
          expect(outcome.exitCode, 0, reason: outcome.message);
          // Right after the commit, T is still live at the new rotation.
          final rotation = (await rows(
            'SELECT rotation FROM access_key_check',
          )).single[0];
          expect((await guard()).token, isTrue);
          expect((await guard()).rotation, rotation);
          expect(await digest(), aDigest, reason: "the reset kept A's token");

          await b.tick();
          expect(b.ready, isTrue);
          final t2 = bTokens.whereType<FirstAdminToken>().single.text;
          expect(t2, isNot(aToken));
          expect(await digest(), isNot(aDigest));
          for (final old in [aToken, token]) {
            expect(
              await bService.requestClaim(old, _jonas),
              isA<RequestTokenRefused>(),
            );
          }
          final next = await claim(bService, queue, t2, _jonas);

          await a.tick();
          expect(a.ready, isFalse);
          expect(
            await aService.requestClaim(t2, _eve),
            isA<RequestUnavailable>(),
          );
          expect(
            await aService.enterClaim(t2, _jonas, next),
            isA<EntryUnavailable>(),
          );
          expect(aTokens.whereType<FirstAdminToken>(), hasLength(1));

          expect(
            await bService.enterClaim(t2, _jonas, next),
            isA<EntrySignedIn>(),
          );
          expect(await admins(), [_jonas]);
        });
      });

      group('AC21i a command that runs too long', () {
        /// [inner], whose statement containing [fragment] gets no answer
        /// until [reply] completes.
        Transact stallingOn(
          Transact inner,
          String fragment,
          Future<List<List<Object?>>> reply,
        ) =>
            <T>(Future<T> Function(SqlTx tx) body) =>
                inner<T>((tx) => body(_StallingTx(tx, fragment, reply)));

        test('a statement that never answers ends at the limit', () async {
          await bench.person(_jonas, state: 'active', role: 'admin');
          final reply = Completer<List<List<Object?>>>();
          addTearDown(() {
            if (!reply.isCompleted) reply.completeError(StateError('ended'));
          });
          final outcome =
              await runAccessCommand(
                _invite(_ana),
                benchKeys,
                stallingOn(
                  bench.transact(),
                  'FROM first_admin WHERE slot = 1',
                  reply.future,
                ),
                limit: const Duration(milliseconds: 400),
              ).timeout(
                const Duration(seconds: 20),
                onTimeout: () => fail('the command waited past its limit'),
              );
          reply.completeError(StateError('ended'));
          expect(outcome.exitCode, 1);
          expect(outcome.message, contains('limit'));
          expect(outcome.message, contains('nothing changed'));
          expect(await count('SELECT count(*) FROM person'), 1);
        });

        test('a database check that never answers ends at the admission '
            'limit', () async {
          await bench.person(_jonas, state: 'active', role: 'admin');
          final reply = Completer<List<List<Object?>>>();
          addTearDown(() {
            if (!reply.isCompleted) reply.completeError(StateError('ended'));
          });
          final watch = Stopwatch()..start();
          final outcome =
              await runAccessCommand(
                _invite(_ana),
                benchKeys,
                stallingOn(bench.transact(), 'to_regclass', reply.future),
                admitted: () =>
                    watch.elapsed +
                    admissionLimit -
                    const Duration(milliseconds: 400),
              ).timeout(
                const Duration(seconds: 20),
                onTimeout: () => fail('the checks waited past their limit'),
              );
          reply.completeError(StateError('ended'));
          expect(outcome.exitCode, 1);
          expect(outcome.message, contains('database checks took longer'));
          expect(outcome.message, contains('nothing changed'));
          expect(await count('SELECT count(*) FROM person'), 1);
        });

        test('a reset held past 60 seconds rolls back', () async {
          final admin = await bench.person(
            _jonas,
            state: 'active',
            role: 'admin',
          );
          final live = await bench.signIn(admin, _jonas);
          var elapsed = Duration.zero;
          final outcome = await run(
            _flagged,
            keys: _otherKeys,
            elapsed: () => elapsed,
            beforeCommit: () async => elapsed = const Duration(seconds: 61),
          );
          expect(outcome.exitCode, 1);
          expect(outcome.message, contains('60-second limit'));
          expect(outcome.message, contains('nothing changed'));
          expect((await bench.sessionRow(live.sessionId)).ended, isNull);
          expect(
            await rows('SELECT rotation, "checkHmac" FROM access_key_check'),
            [
              [1, benchKeys.hmac],
            ],
          );
          expect(
            await count(
              "SELECT count(*) FROM access_event WHERE kind = 'reset'",
            ),
            0,
          );
        });

        test('an invite held past 60 seconds rolls back', () async {
          await bench.person(_jonas, state: 'active', role: 'admin');
          var elapsed = Duration.zero;
          final outcome = await run(
            _invite(_ana),
            elapsed: () => elapsed,
            beforeCommit: () async => elapsed = const Duration(seconds: 61),
          );
          expect(outcome.exitCode, 1);
          expect(outcome.message, contains('nothing changed'));
          expect(await count('SELECT count(*) FROM person'), 1);
          expect(await count('SELECT count(*) FROM access_event'), 0);
        });
      });

      test('AC21o a command that ends just in time', () async {
        await bench.person(_jonas, state: 'active', role: 'admin');
        var elapsed = Duration.zero;
        final outcome = await run(
          _invite(_ana),
          elapsed: () => elapsed,
          beforeCommit: () async => elapsed = const Duration(seconds: 59),
        );
        expect(outcome.exitCode, 0, reason: outcome.message);
        expect(
          await rows("SELECT state FROM person WHERE email = '$_ana'"),
          [
            ['invited'],
          ],
        );
      });

      group('AC21p a commit whose outcome is unknown', () {
        final forbidden = RegExp(
          r'run (it|the command|this command) again|retry|ready|readiness',
          caseSensitive: false,
        );

        void expectUnknown(CommandOutcome outcome, List<String> names) {
          expect(outcome.exitCode, 1);
          expect(outcome.message, contains('outcome is unknown'));
          expect(outcome.message, contains('may have changed the same state'));
          expect(outcome.message, contains('not proof'));
          expect(outcome.message, isNot(matches(forbidden)));
          for (final name in names) {
            expect(outcome.message, contains(name));
          }
        }

        /// What each command changed, read on an independent connection.
        Future<List<Object?>> state() async => [
          await count('SELECT count(*) FROM person'),
          await count('SELECT count(*) FROM access_event'),
          (await guard()).generation,
          (await rows(
            'SELECT encode("tokenDigest", \'hex\') FROM first_admin',
          )).single[0],
          (await rows(
            'SELECT rotation, "checkHmac", "consoleOrigin" '
            'FROM access_key_check',
          )).single,
          await count(
            'SELECT count(*) FROM person_session WHERE "endedAt" IS NULL',
          ),
        ];

        final cases = <(String, AccessCommand, AccessKeys, List<String>)>[
          ('an invite', _invite(_ana), benchKeys, ['people.list']),
          (
            'a token command',
            const FirstAdminTokenCommand(),
            benchKeys,
            ["own refusal"],
          ),
          ('a plain reset', _plain, benchKeys, ['cannot be read back']),
          (
            'a flagged reset',
            _flagged,
            _otherKeys,
            ['cannot be read back', '`access_key`', '`/startupz`'],
          ),
          (
            'an origin-only reset',
            _originOnly,
            _otherOrigin,
            ['cannot be read back', '`/startupz`'],
          ),
        ];

        for (final (name, command, keys, names) in cases) {
          for (final fault in CommitFault.values) {
            test('$name, ${fault.name}', () async {
              if (command is InviteCommand) {
                final admin = await bench.person(
                  _jonas,
                  state: 'active',
                  role: 'admin',
                );
                await bench.signIn(admin, _jonas);
              } else if (command is EndAllSessionsCommand) {
                final eve = await bench.person(_eve, state: 'active');
                await bench.signIn(eve, _eve);
              }
              final before = await state();
              final armed = ArmedTransact(bench.transact(), fault);
              final outcome = await run(
                command,
                keys: keys,
                transact: armed.transact,
                beforeCommit: () async => armed.arm(),
              );
              expect(armed.hits, 1);
              expectUnknown(outcome, names);
              final after = await state();
              if (fault == CommitFault.notApplied) {
                expect(after, before);
              } else {
                expect(after, isNot(before));
              }
            });
          }
        }

        /// Transactions whose one commit is lost after it applied, with
        /// [between] committing on another connection before the command
        /// reads the lost reply.
        Transact lostAfter(Future<void> Function() between) =>
            <T>(Future<T> Function(SqlTx tx) body) async {
              final result = await bench.transact()<T>(body);
              expect(result, isA<TxCommitted<T>>());
              await between();
              return TxUnknown<T>(StateError('acknowledgement lost'));
            };

        test('an admin removes the invited person', () async {
          final admin = await bench.person(
            _jonas,
            state: 'active',
            role: 'admin',
          );
          final live = await bench.signIn(admin, _jonas);
          final outcome = await run(
            _invite(_ana),
            transact: lostAfter(() async {
              final id =
                  (await rows(
                        "SELECT id FROM person WHERE email = '$_ana'",
                      )).single[0]!
                      as int;
              expect(
                await bench.sessions().remove(
                  adminId: admin,
                  adminSessionId: live.sessionId,
                  targetId: id,
                ),
                isA<SessionsEnded>(),
              );
            }),
          );
          expectUnknown(outcome, ['people.list']);
          expect(
            await rows("SELECT state FROM person WHERE email = '$_ana'"),
            [
              ['removed'],
            ],
          );
        });

        test('a first admin is created', () async {
          final outcome = await run(
            const FirstAdminTokenCommand(),
            transact: lostAfter(() async {
              await bench.person(_jonas, state: 'active', role: 'admin');
            }),
          );
          expectUnknown(outcome, ['own refusal']);
          expect(await admins(), [_jonas]);
          final refusal = await run(const FirstAdminTokenCommand());
          expect(refusal.exitCode, 1);
          expect(refusal.message, contains('An admin exists already'));
        });

        test('a person signs in after the reset', () async {
          final eve = await bench.person(_eve, state: 'active');
          late BenchSession later;
          final outcome = await run(
            _plain,
            transact: lostAfter(() async {
              later = await bench.signIn(eve, _eve);
            }),
          );
          expectUnknown(outcome, ['cannot be read back']);
          expect((await bench.sessionRow(later.sessionId)).ended, isNull);
        });

        test('a later flagged reset records another key', () async {
          final outcome = await run(
            _flagged,
            transact: lostAfter(() async {
              final later = await run(_flagged, keys: _otherKeys);
              expect(later.exitCode, 0, reason: later.message);
            }),
          );
          expectUnknown(outcome, ['`access_key`']);
          expect(
            await rows('SELECT rotation, "checkHmac" FROM access_key_check'),
            [
              [3, _otherKeys.hmac],
            ],
          );
        });
      });

      group('AC21k a reset on an older database', () {
        final known = knownMigrations('.')!;
        final preAccount = known[known.indexOf(accountMigration) - 1];

        /// A scratch database on the test cluster, built by [build], with a
        /// connection to it; dropped when the test ends.
        Future<pg.Connection> scratch(
          Future<void> Function(pg.Connection db) build,
        ) async {
          final target = await StreamDatabaseEndpoint.resolve(
            bench.session.serverpod,
          );
          final name =
              'correlia_ac21k_${DateTime.now().microsecondsSinceEpoch}';
          await bench.session.db.unsafeSimpleExecute('CREATE DATABASE $name');
          final endpoint = target.endpoint;
          final db = await pg.Connection.open(
            pg.Endpoint(
              host: endpoint.host,
              port: endpoint.port,
              database: name,
              username: endpoint.username,
              password: endpoint.password,
              isUnixSocket: endpoint.isUnixSocket,
            ),
            settings: pg.ConnectionSettings(sslMode: target.sslMode),
          );
          addTearDown(() async {
            await db.close();
            await bench.session.db.unsafeSimpleExecute(
              'DROP DATABASE IF EXISTS $name',
            );
          });
          await db.execute('''
            CREATE TABLE correlia_schema_versions (version integer PRIMARY KEY);
            INSERT INTO correlia_schema_versions VALUES (1);
          ''', queryMode: pg.QueryMode.simple);
          await build(db);
          return db;
        }

        Future<void> migrationTable(pg.Connection db, String? version) async {
          await db.execute('''
            CREATE TABLE serverpod_migrations (
              id bigserial PRIMARY KEY, module text NOT NULL,
              version text NOT NULL, "timestamp" timestamp);
            INSERT INTO serverpod_migrations (module, version)
              VALUES ('serverpod', '20240115074235544');
          ''', queryMode: pg.QueryMode.simple);
          if (version != null) {
            await db.execute(
              pg.Sql.named(
                "INSERT INTO serverpod_migrations (module, version) "
                "VALUES ('correlia', @v)",
              ),
              parameters: {'v': version},
            );
          }
        }

        /// Stand-ins for the account tables, the session and code tables
        /// holding a live session and a pending code; [except] left out.
        Future<void> standIns(
          pg.Connection db, {
          String? except,
        }) async {
          for (final table in accountTables) {
            if (table == except) continue;
            await db.execute('CREATE TABLE $table (id integer PRIMARY KEY)');
          }
          for (final table in ['person_session', 'sign_in_code']) {
            if (table == except) continue;
            await db.execute('INSERT INTO $table VALUES (1)');
          }
        }

        /// Every row of every table of [db], in a stable order.
        Future<Map<String, List<String>>> snapshot(pg.Connection db) async {
          final tables = await db.execute('''
            SELECT table_name FROM information_schema.tables
            WHERE table_schema = 'public' ORDER BY table_name
          ''');
          return {
            for (final [table as String] in tables.map((r) => r.toList()))
              table: [
                for (final row in await db.execute(
                  'SELECT to_jsonb(t)::text FROM $table t ORDER BY 1',
                ))
                  row[0]! as String,
              ],
          };
        }

        Future<CommandOutcome> reset(pg.Connection db) => runAccessCommand(
          _plain,
          benchKeys,
          pgTransact(db),
          migrations: known,
        );

        test('a pre-account database: nothing to end, exit 0', () async {
          final db = await scratch((db) => migrationTable(db, preAccount));
          final before = await snapshot(db);
          final outcome = await reset(db);
          expect(outcome.exitCode, 0, reason: outcome.message);
          expect(outcome.message, contains('predates accounts'));
          expect(await snapshot(db), before);
        });

        test('a database migrated through accounts: the reset ends the '
            'session and voids the code', () async {
          expect(
            await rows(
              "SELECT version FROM serverpod_migrations "
              "WHERE module = 'correlia'",
            ),
            [
              [known.last],
            ],
          );
          final eve = await bench.person(_eve, state: 'active');
          final live = await bench.signIn(eve, _eve);
          await bench.seedCode(eve, '333333', challenge: 2);
          final outcome = await run(_plain);
          expect(outcome.exitCode, 0, reason: outcome.message);
          expect((await bench.sessionRow(live.sessionId)).reason, 'reset');
          expect(
            await bench.service().enterCode(_eve, '333333'),
            isA<EntryRefused>(),
          );
        });

        final foreign = <String, Future<void> Function(pg.Connection)>{
          'no migration table': (db) => standIns(db),
          'a correlia migration this build does not know': (db) async {
            await migrationTable(db, '20991231000000000-from-a-later-build');
            await standIns(db);
          },
          'a pre-account row with account tables holding a session and a '
              'code': (db) async {
            await migrationTable(db, preAccount);
            await standIns(db);
          },
          'an account row but no session table': (db) async {
            await migrationTable(db, accountMigration);
            await standIns(db, except: 'person_session');
          },
        };
        for (final MapEntry(key: name, value: build) in foreign.entries) {
          test('$name: exit 1, nothing changed', () async {
            final db = await scratch(build);
            final before = await snapshot(db);
            final outcome = await reset(db);
            expect(outcome.exitCode, 1);
            expect(outcome.message, contains('foreign or inconsistent'));
            expect(outcome.message, contains('Nothing changed'));
            expect(await snapshot(db), before);
          });
        }
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['e2e'],
  );

  group('the embedded database', () {
    final serverDir = Directory.current;
    final root = E2eRoot(serverDir, 'people-commands-embedded');
    final runDir = p.join(root.dir.path, 'run');
    final known = knownMigrations('.')!;
    final preAccount = known[known.indexOf(accountMigration) - 1];
    late ServerSocket tcp;
    var tcpConnections = 0;
    late ChildServer child;
    late int port;
    late pg.Connection db;
    final temps = <Directory>[];
    Process? standIn;

    // A connection through the cluster's socket to [database].
    Future<pg.Connection> socket(String database) => pg.Connection.open(
      pg.Endpoint(
        host: p.relative(p.join(runDir, '.s.PGSQL.$port')),
        port: port,
        database: database,
        username: 'postgres',
        isUnixSocket: true,
      ),
      settings: const pg.ConnectionSettings(sslMode: pg.SslMode.disable),
    );

    // A server directory whose config names the cluster's data path, with
    // the run-owned TCP listener on the configured host and port.
    String commandDir({String name = 'correlia_test'}) {
      final dir = Directory.systemTemp.createTempSync('correlia-embedded-');
      temps.add(dir);
      Directory(p.join(dir.path, 'config')).createSync();
      Directory(p.join(dir.path, 'migrations')).createSync();
      File(
        p.join('migrations', 'migration_registry.txt'),
      ).copySync(p.join(dir.path, 'migrations', 'migration_registry.txt'));
      File(p.join(dir.path, 'config', 'test.yaml')).writeAsStringSync(
        File('config/test.yaml')
            .readAsStringSync()
            .replaceFirst(
              RegExp(r'\n  dataPath: .*'),
              '\n  dataPath: ${root.pgdata}',
            )
            .replaceFirst('host: localhost\n', 'host: 127.0.0.1\n')
            .replaceFirst(
              RegExp(r'\n  port: 0\n  name: correlia_test'),
              '\n  port: ${tcp.port}\n  name: $name',
            ),
      );
      File(p.join(dir.path, 'config', 'passwords.yaml')).writeAsStringSync(
        "test:\n  database: 'unused'\n  serviceSecret: '$testServiceSecret'\n",
      );
      return dir.path;
    }

    Future<(int, String)> command(List<String> args, String dir) async {
      final out = _Sink();
      final err = _Sink();
      final status = await runAccessCommandLine(
        ['access', ...args, '--mode', 'test'],
        environment: {'SERVERPOD_ALLOWED_ORIGINS': originOf(child)},
        out: out.sink,
        err: err.sink,
        serverDir: dir,
      );
      return (status!, '${await out.text}${await err.text}');
    }

    Future<String> modeOf(String path) async =>
        ((await Process.run('stat', ['-c', '%a', path])).stdout as String)
            .trim();

    setUpAll(() async {
      tcp = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      tcp.listen((connection) {
        tcpConnections++;
        connection.destroy();
      });
      child = await ChildServer.start(
        serverDir: serverDir,
        root: root.dir,
        environment: accessEnvironment,
      );
      await child.waitUntilReady();
      port = int.parse(root.postmasterPid.readAsLinesSync()[3].trim());
      db = await socket('correlia_test');
      await db.execute(
        pg.Sql.named('''
          INSERT INTO person ("email","emailKey","emailSort","displayName",
            "nameSort","role","state","invitedAt","codeChallenge",
            "codeHourCount")
          VALUES (@e, @e, convert_to(@e, 'UTF8'), NULL, ''::bytea, 'admin',
            'active', now(), 0, 0)
        '''),
        parameters: {'e': _olga},
      );
    });

    tearDownAll(() async {
      standIn?.kill();
      if (db.isOpen) await db.close();
      await tearDownChildren([child]);
      if (root.postmasterPid.existsSync()) root.postmasterPid.deleteSync();
      root.deleteAfterExit();
      await tcp.close();
      for (final dir in temps) {
        dir.deleteSync(recursive: true);
      }
    });

    test('AC21c the running embedded database', () async {
      // The api process made the data root private before the cluster
      // started (D6), although the test created it with the umask.
      for (final dir in [root.dir.path, runDir]) {
        expect(
          int.parse(await modeOf(dir), radix: 8) & 0x12,
          0,
          reason: '$dir is writable by group or others',
        );
      }
      final result = await Process.run(
        Platform.resolvedExecutable,
        ['bin/main.dart', 'access', 'invite', _ana, 'viewer', '--mode', 'test'],
        environment: {
          'SERVERPOD_DATABASE_DATA_PATH': root.pgdata,
          'SERVERPOD_SERVICE_SECRET': testServiceSecret,
          'SERVERPOD_ALLOWED_ORIGINS': originOf(child),
        },
      );
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(
        (await db.execute(
          pg.Sql.named('SELECT role, state FROM person WHERE email = @e'),
          parameters: {'e': _ana},
        )).map((r) => r.toList()),
        [
          ['viewer', 'invited'],
        ],
      );
    });

    test('AC21f a valid socket wins over a TCP listener', () async {
      final dir = commandDir();
      final (invited, inviteText) = await command([
        'invite',
        _jonas,
        'viewer',
      ], dir);
      expect(invited, 0, reason: inviteText);
      final (reset, resetText) = await command(['end-all-sessions'], dir);
      expect(reset, 0, reason: resetText);
      expect(
        (await db.execute(
          "SELECT count(*) FROM access_event WHERE kind = 'reset'",
        )).single[0],
        1,
      );
      expect(tcpConnections, 0);
    });

    test('AC21d no valid socket and no fallback', () async {
      final commands = [
        ['invite', _eve, 'viewer'],
        ['first-admin-token'],
        ['end-all-sessions'],
      ];

      // A schema that predates this change, in the running cluster.
      final scratch = 'correlia_ac21d_${DateTime.now().microsecondsSinceEpoch}';
      await db.execute('CREATE DATABASE $scratch');
      final old = await socket(scratch);
      try {
        await old.execute('''
          CREATE TABLE serverpod_migrations (
            id bigserial PRIMARY KEY, module text NOT NULL,
            version text NOT NULL, "timestamp" timestamp);
          INSERT INTO serverpod_migrations (module, version)
            VALUES ('serverpod', '20240115074235544');
        ''', queryMode: pg.QueryMode.simple);
        await old.execute(
          pg.Sql.named(
            "INSERT INTO serverpod_migrations (module, version) "
            "VALUES ('correlia', @v)",
          ),
          parameters: {'v': preAccount},
        );
        final dir = commandDir(name: scratch);
        for (final args in commands.take(2)) {
          final (status, text) = await command(args, dir);
          expect(status, 1, reason: '$args: $text');
          expect(text, contains('from before accounts'), reason: '$args');
        }
        expect(
          (await old.execute(
            "SELECT count(*) FROM information_schema.tables "
            "WHERE table_schema = 'public'",
          )).single[0],
          1,
        );
      } finally {
        await old.close();
        await db.execute('DROP DATABASE $scratch');
      }

      // The cluster stops; nothing below may start it or reach TCP.
      await db.close();
      expect(await child.closeStdin(), 0, reason: child.output);
      final dir = commandDir();
      var decoyConnections = 0;
      var decoyBytes = 0;

      Future<void> refused(String reason) async {
        for (final args in commands) {
          final (status, text) = await command(args, dir);
          expect(status, 1, reason: '$args: $text');
          expect(text, contains(reason), reason: '$args: $text');
          expect(text, contains('Nothing changed'), reason: '$args');
          expect(text, isNot(contains(testServiceSecret)));
        }
      }

      void lockFile(int pid, {String? dataDir}) =>
          root.postmasterPid.writeAsStringSync(
            '$pid\n${dataDir ?? root.pgdata}\n1797702664\n$port\n../run\n'
            '\n  3943110   5898306\nready   \n',
          );

      await refused('is not running');

      final gone = await Process.start('true', []);
      await gone.exitCode;
      lockFile(gone.pid);
      await refused('is stale');

      // A process of the run's user stands in for a postmaster; its working
      // directory is the data directory, and it holds no socket.
      standIn = await Process.start('sleep', [
        '600',
      ], workingDirectory: root.pgdata);
      lockFile(standIn!.pid, dataDir: '/nonexistent/pgdata');
      await refused('names another data directory');

      lockFile(standIn!.pid);
      for (final writable in [runDir, root.dir.path]) {
        expect((await Process.run('chmod', ['770', writable])).exitCode, 0);
        await refused("'chmod go-w $writable'");
        expect((await Process.run('chmod', ['700', writable])).exitCode, 0);
      }

      final decoy = await ServerSocket.bind(
        InternetAddress(
          p.relative(p.join(runDir, '.s.PGSQL.$port')),
          type: InternetAddressType.unix,
        ),
        0,
      );
      decoy.listen((connection) {
        decoyConnections++;
        connection.listen((bytes) => decoyBytes += bytes.length);
      });
      try {
        await refused('does not hold the socket');
      } finally {
        await decoy.close();
        final path = File(p.join(runDir, '.s.PGSQL.$port'));
        if (path.existsSync()) path.deleteSync();
      }

      standIn!.kill();
      await standIn!.exitCode;
      standIn = null;
      root.postmasterPid.deleteSync();
      expect(decoyConnections, 0);
      expect(decoyBytes, 0);
      expect(tcpConnections, 0);
      expect(root.postmasterPid.existsSync(), isFalse);
      expect(processesNaming(root.pgdata), isEmpty);
    });
  }, timeout: const Timeout(Duration(minutes: 6)));
}

/// An [IOSink] whose text the test reads once the command is done.
final class _Sink {
  final _bytes = <int>[];
  late final sink = IOSink(_Collect(_bytes));

  Future<String> get text async {
    await sink.flush();
    return utf8.decode(_bytes);
  }
}

final class _Collect implements StreamConsumer<List<int>> {
  _Collect(this._bytes);

  final List<int> _bytes;

  @override
  Future<void> addStream(Stream<List<int>> stream) =>
      stream.forEach(_bytes.addAll);

  @override
  Future<void> close() async {}
}

/// A transaction whose statement containing [_fragment] waits for [_reply].
final class _StallingTx implements SqlTx {
  _StallingTx(this._tx, this._fragment, this._reply);

  final SqlTx _tx;
  final String _fragment;
  final Future<List<List<Object?>>> _reply;

  @override
  Future<List<List<Object?>>> query(
    String sql, [
    Map<String, Object?> parameters = const {},
  ]) => sql.contains(_fragment) ? _reply : _tx.query(sql, parameters);
}
