import 'dart:async';
import 'dart:typed_data';

import 'package:correlia_server/src/access/access_command.dart';
import 'package:correlia_server/src/access/access_pipeline.dart';
import 'package:correlia_server/src/access/first_admin_setup.dart';
import 'package:correlia_server/src/access/key_check.dart' show SqlTx;
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

const _jonas = 'jonas@example.org';
const _eve = 'eve@example.org';
const _ana = 'ana@example.org';

/// The printed form of a first-admin token.
final _tokenPattern = RegExp(r'fa1\.[A-Za-z0-9_-]{43}');

/// The first admin's claim state on the guard row, read on an independent
/// connection.
typedef _Guard = ({
  int generation,
  String? writer,
  bool hasToken,
  int? claimId,
  String? claimEmail,
  int wrongTries,
});

void main() {
  withServerpod(
    'first admin claims',
    (builder, endpoints) {
      late SignInBench bench;
      late FakeMailQueue queue;
      late ScriptedCodes codes;
      late SignInService service;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        queue = FakeMailQueue();
        codes = ScriptedCodes();
        service = bench.service(queue: queue, codes: codes);
      });

      /// Runs `access first-admin-token` over [transact] and returns its
      /// token.
      Future<String> tokenCommand({Transact? transact}) async {
        final outcome = await runAccessCommand(
          const FirstAdminTokenCommand(),
          benchKeys,
          transact ?? bench.transact(),
        );
        expect(outcome.exitCode, 0, reason: outcome.message);
        return _tokenPattern.firstMatch(outcome.message)![0]!;
      }

      /// A process start: a guarded setup with a fresh memory, which must
      /// write a token.
      Future<SetupWrote> restart() async {
        final clock = Stopwatch()..start();
        final result = await bench.transact()<GuardedSetup>(
          (tx) => guardedSetup(
            tx,
            benchKeys,
            SetupMemory(),
            elapsed: () => clock.elapsed,
          ),
        );
        return switch (result) {
          TxCommitted(value: final SetupWrote wrote) => wrote,
          _ => fail('the restart wrote no token: $result'),
        };
      }

      Future<List<List<Object?>>> rows(
        String sql, [
        Map<String, Object?> parameters = const {},
      ]) async => [
        for (final row in await bench.session.db.unsafeQuery(
          sql,
          parameters: QueryParameters.named(parameters),
        ))
          row.toList(),
      ];

      Future<_Guard> guard() async {
        final [
          generation,
          writer,
          hasToken,
          claimId,
          claimEmail,
          wrongTries,
        ] = (await rows('''
          SELECT generation, encode("tokenWriterId", 'hex'),
            "tokenDigest" IS NOT NULL, "claimId", "claimEmail",
            "claimWrongTries"
          FROM first_admin WHERE slot = 1
        ''')).single;
        return (
          generation: generation! as int,
          writer: writer as String?,
          hasToken: hasToken! as bool,
          claimId: claimId as int?,
          claimEmail: claimEmail as String?,
          wrongTries: wrongTries! as int,
        );
      }

      Future<List<String>> admins() async => [
        for (final row in await rows('''
          SELECT email FROM person WHERE role = 'admin' AND state = 'active'
          ORDER BY id
        '''))
          row[0]! as String,
      ];

      Future<int> people() async =>
          (await rows('SELECT count(*) FROM person')).single[0]! as int;

      /// Asks for a claim code for [address] with [token], which must be
      /// accepted, and returns the mailed code.
      Future<String> claim(String token, String address) async {
        final before = queue.mails.length;
        expect(
          await service.requestClaim(token, address),
          same(const RequestAnswered()),
        );
        expect(queue.mails, hasLength(before + 1));
        expect(queue.mails.last.address, address);
        return queue.mails.last.code;
      }

      Future<EntryAnswer> enter(
        String token,
        String address,
        String code, {
        SignInService? through,
      }) => (through ?? service).enterClaim(token, address, code);

      Matcher signedInAs(String address) => isA<EntrySignedIn>()
          .having((a) => a.email, 'email', address)
          .having((a) => a.role, 'role', 'admin');

      /// Transactions of [inner] that, once their body has run, hold their
      /// locks until [gate] completes, completing [reached] first.
      Transact heldCommit(
        Transact inner,
        Completer<void> reached,
        Future<void> gate,
      ) =>
          <T>(Future<T> Function(SqlTx tx) body) => inner<T>((tx) async {
            final value = await body(tx);
            if (!reached.isCompleted) reached.complete();
            await gate;
            return value;
          });

      Future<void> spendBudget() => bench.session.db.unsafeExecute(
        '''
        INSERT INTO access_budget (name, "windowStart", used)
        VALUES (@name, correlia_now() AT TIME ZONE 'UTC', @n)
        ON CONFLICT (name) DO UPDATE SET used = EXCLUDED.used,
          "windowStart" = EXCLUDED."windowStart"
        ''',
        parameters: QueryParameters.named({
          'name': guessBudgetName,
          'n': guessBudget,
        }),
      );

      test('AC16 the first admin signs in', () async {
        final token = await tokenCommand();
        final code = await claim(token, _jonas);
        final answer = await enter(token, _jonas, code);
        expect(answer, signedInAs(_jonas));
        final personId = (answer as EntrySignedIn).personId;
        expect(await admins(), [_jonas]);
        expect(await bench.state(personId), 'active');
        expect(await bench.liveSessions(personId), 1);
        final after = await guard();
        expect(after.hasToken, isFalse);
        expect(after.claimId, isNull);
        await bench.advance(const Duration(minutes: 1));
        expect(
          await service.requestClaim(token, _eve),
          same(const RequestTokenRefused()),
        );
        expect(await enter(token, _jonas, code), isA<EntryTokenRefused>());
        expect(queue.mails, hasLength(1));
        bench.expectNoSecretsLogged([token, code, answer.secret]);
      });

      test('AC16b a malformed first-admin address', () async {
        final token = await tokenCommand();
        final long = '${'a' * (255 - '@example.org'.length)}@example.org';
        expect(Uint8List.fromList(long.codeUnits), hasLength(255));
        for (final address in ['jonas@', 'jonas@example.org\nx', long]) {
          expect(
            await service.requestClaim(token, address),
            same(const RequestInvalid()),
            reason: address,
          );
        }
        expect(queue.mails, isEmpty);
        expect((await guard()).claimId, isNull);
        final code = await claim(token, _jonas);
        expect(await enter(token, _jonas, code), signedInAs(_jonas));
      });

      test('AC16c the code entered with another address', () async {
        final token = await tokenCommand();
        final code = await claim(token, _jonas);
        expect(await enter(token, _eve, code), isA<EntryRefused>());
        expect((await guard()).wrongTries, 1);
        expect(await bench.budget(guessBudgetName), 1);
        expect(await admins(), isEmpty);
        expect(await people(), 0);
        expect(await enter(token, _jonas, code), signedInAs(_jonas));
      });

      test('AC17 a lost mail does not use up the token', () async {
        final token = await tokenCommand();
        final lost = await claim(token, _jonas);
        await bench.advance(const Duration(minutes: 1));
        final code = await claim(token, _ana);
        expect(await enter(token, _jonas, lost), isA<EntryRefused>());
        expect(await enter(token, _ana, code), signedInAs(_ana));
        expect(await admins(), [_ana]);
      });

      test('AC18 a later claim replaces an earlier one', () async {
        final token = await tokenCommand();
        final first = await claim(token, _jonas);
        await bench.advance(const Duration(minutes: 1));
        final second = await claim(token, _eve);
        expect(await enter(token, _jonas, first), isA<EntryRefused>());
        expect(await enter(token, _eve, second), signedInAs(_eve));
        expect(await admins(), [_eve]);
      });

      test('AC18b a restart while a claim is pending', () async {
        final old = await tokenCommand();
        final code = await claim(old, _jonas);
        final started = await restart();
        expect(await enter(old, _jonas, code), isA<EntryTokenRefused>());
        expect(await admins(), isEmpty);
        await bench.advance(const Duration(minutes: 1));
        final fresh = await claim(started.token.text, _jonas);
        expect(
          await enter(started.token.text, _jonas, fresh),
          signedInAs(_jonas),
        );
      });

      test('AC18g a restart does not take the live-token shortcut', () async {
        final first = await restart();
        final t1 = first.token.text;
        final code = await claim(t1, _jonas);
        final before = await guard();
        expect(before.generation, first.write.generation);
        final second = await restart();
        final t2 = second.token.text;
        expect(t2, isNot(t1));
        final after = await guard();
        expect(after.generation, before.generation + 1);
        expect(after.generation, second.write.generation);
        expect(after.writer, isNot(before.writer));
        expect(after.writer, _hex(second.write.writerId));
        expect(after.claimId, isNull);
        expect(await enter(t1, _jonas, code), isA<EntryTokenRefused>());
        expect(await enter(t2, _jonas, code), isA<EntryRefused>());
        await bench.advance(const Duration(minutes: 1));
        final fresh = await claim(t2, _jonas);
        expect(await enter(t2, _jonas, fresh), signedInAs(_jonas));
      });

      test('AC18b2 claims within a minute', () async {
        final token = await tokenCommand();
        final code = await claim(token, _jonas);
        await bench.advance(const Duration(seconds: 59));
        expect(
          await service.requestClaim(token, _eve),
          same(const RequestAnswered()),
        );
        expect(queue.mails, hasLength(1));
        expect((await guard()).claimEmail, _jonas);
        expect(await enter(token, _jonas, code), signedInAs(_jonas));
      });

      test('AC18h the hourly claim limit survives a new token', () async {
        final t1 = await tokenCommand();
        for (var minute = 0; minute < 5; minute++) {
          await bench.setClock(benchStart.add(Duration(minutes: minute)));
          await claim(t1, 'p$minute@example.org');
        }
        expect(queue.mails, hasLength(5));
        await bench.setClock(benchStart.add(const Duration(minutes: 5)));
        final t2 = await tokenCommand();
        await bench.setClock(benchStart.add(const Duration(minutes: 6)));
        expect(
          await service.requestClaim(t2, _jonas),
          same(const RequestAnswered()),
        );
        expect(queue.mails, hasLength(5));
        expect((await guard()).claimId, isNull);
        await bench.setClock(benchStart.add(const Duration(minutes: 61)));
        final code = await claim(t2, _jonas);
        expect(queue.mails, hasLength(6));
        expect(await enter(t2, _jonas, code), signedInAs(_jonas));
      });

      group('AC18d the token command races a code entry', () {
        test('the entry holds the guard and commits first', () async {
          final token = await tokenCommand();
          final code = await claim(token, _jonas);
          Future<CommandOutcome>? command;
          final racing = bench.service(
            queue: queue,
            codes: codes,
            probe: (step, tx) async {
              if (step != SignInStep.budgetLock || command != null) return;
              command = runAccessCommand(
                const FirstAdminTokenCommand(),
                benchKeys,
                bench.transact(),
              );
              await bench.waitForLockWaiter('generation FROM first_admin');
            },
          );
          expect(
            await enter(token, _jonas, code, through: racing),
            signedInAs(_jonas),
          );
          final outcome = await command!;
          expect(outcome.exitCode, 1);
          expect(outcome.message, contains('An admin exists already'));
          expect(_tokenPattern.hasMatch(outcome.message), isFalse);
          expect(await admins(), [_jonas]);
        });

        test('the command holds the guard and commits in time', () async {
          final token = await tokenCommand();
          final code = await claim(token, _jonas);
          final reached = Completer<void>();
          final gate = Completer<void>();
          final command = runAccessCommand(
            const FirstAdminTokenCommand(),
            benchKeys,
            heldCommit(bench.transact(), reached, gate.future),
          );
          await reached.future;
          final entry = enter(token, _jonas, code);
          await bench.waitForLockWaiter('FROM first_admin WHERE slot = 1');
          gate.complete();
          final outcome = await command;
          expect(outcome.exitCode, 0);
          expect(await entry, isA<EntryTokenRefused>());
          final fresh = _tokenPattern.firstMatch(outcome.message)![0]!;
          await bench.advance(const Duration(minutes: 1));
          final next = await claim(fresh, _jonas);
          expect(await enter(fresh, _jonas, next), signedInAs(_jonas));
        });

        test(
          'the command holds the guard past the entry\'s lock cutoff',
          () async {
            final token = await tokenCommand();
            final code = await claim(token, _jonas);
            final budget = await bench.budget(guessBudgetName);
            final reached = Completer<void>();
            final gate = Completer<void>();
            final command = runAccessCommand(
              const FirstAdminTokenCommand(),
              benchKeys,
              heldCommit(bench.transact(), reached, gate.future),
            );
            await reached.future;
            final short = bench.service(
              queue: queue,
              codes: codes,
              deadline: const Duration(milliseconds: 600),
            );
            expect(
              await enter(token, _jonas, code, through: short),
              isA<EntryUnavailable>(),
            );
            expect(await admins(), isEmpty);
            expect((await guard()).wrongTries, 0);
            expect(await bench.budget(guessBudgetName), budget);
            gate.complete();
            final outcome = await command;
            expect(outcome.exitCode, 0);
            final fresh = _tokenPattern.firstMatch(outcome.message)![0]!;
            await bench.advance(const Duration(minutes: 1));
            final next = await claim(fresh, _jonas);
            expect(await enter(fresh, _jonas, next), signedInAs(_jonas));
          },
        );
      });

      group('AC18e two correct entries at once', () {
        test('the first commits in time for the second', () async {
          final token = await tokenCommand();
          final code = await claim(token, _jonas);
          final reached = Completer<void>();
          final gate = Completer<void>();
          final first = bench.service(
            queue: queue,
            codes: codes,
            transact: heldCommit(bench.transact(), reached, gate.future),
          );
          final one = enter(token, _jonas, code, through: first);
          await reached.future;
          final two = enter(token, _jonas, code);
          await bench.waitForLockWaiter('FROM first_admin WHERE slot = 1');
          gate.complete();
          expect(await one, signedInAs(_jonas));
          expect(await two, isA<EntryTokenRefused>());
          expect(await admins(), [_jonas]);
          expect(await bench.liveSessions(), 1);
        });

        test(
          'the first holds its commit past the second\'s lock cutoff',
          () async {
            final token = await tokenCommand();
            final code = await claim(token, _jonas);
            final reached = Completer<void>();
            final gate = Completer<void>();
            final first = bench.service(
              queue: queue,
              codes: codes,
              transact: heldCommit(bench.transact(), reached, gate.future),
            );
            final one = enter(token, _jonas, code, through: first);
            await reached.future;
            final short = bench.service(
              queue: queue,
              codes: codes,
              deadline: const Duration(milliseconds: 600),
            );
            expect(
              await enter(token, _jonas, code, through: short),
              isA<EntryUnavailable>(),
            );
            gate.complete();
            expect(await one, signedInAs(_jonas));
            expect(await enter(token, _jonas, code), isA<EntryTokenRefused>());
            expect(await admins(), [_jonas]);
            expect(await bench.liveSessions(), 1);
          },
        );
      });

      test('AC18f answers while the budget is spent', () async {
        final replaced = await tokenCommand();
        final token = await tokenCommand();
        await spendBudget();
        // The claim's code is made halfway through the spent window, so it
        // is still live when the window ends.
        await bench.advance(guessWindow ~/ 2);
        expect(
          await enter('fa1.short', _jonas, '123456'),
          isA<EntryInvalid>(),
        );
        expect(
          await enter(replaced, _jonas, '123456'),
          isA<EntryTokenRefused>(),
        );
        expect(await enter(token, _jonas, '123456'), isA<EntryRefused>());
        final code = await claim(token, _jonas);
        expect(await enter(token, _jonas, code), isA<EntryRefused>());
        expect(await bench.budget(guessBudgetName), guessBudget);
        expect((await guard()).wrongTries, 0);
        expect(await admins(), isEmpty);
        await bench.advance(guessWindow ~/ 2);
        expect(await enter(token, _jonas, code), signedInAs(_jonas));
      });

      group("AC18c the first admin's reply is lost", () {
        test('before its headers reach the browser', () async {
          final token = await tokenCommand();
          final code = await claim(token, _jonas);
          final lost = ArmedTransact(bench.transact(), CommitFault.applied);
          final through = bench.service(
            queue: queue,
            codes: codes,
            transact: lost.transact,
          );
          lost.arm();
          expect(
            await enter(token, _jonas, code, through: through),
            isA<EntryUnavailable>(),
          );
          expect(lost.hits, 1);
          expect(await admins(), [_jonas]);
          // The page asks whoAmI with no cookie: signed out.
          expect(
            await bench.call(bench.lookup(), null),
            _signedOut,
          );
          expect(await enter(token, _jonas, code), isA<EntryTokenRefused>());
          final admin =
              (await rows(
                    "SELECT id FROM person WHERE role = 'admin'",
                  )).single[0]!
                  as int;
          final session = await bench.signIn(admin, _jonas);
          expect(
            await bench.call(bench.lookup(), session.secret),
            isA<Proceed>(),
          );
        });

        test('after the browser stored the cookie', () async {
          final token = await tokenCommand();
          final code = await claim(token, _jonas);
          final answer = await enter(token, _jonas, code);
          final secret = (answer as EntrySignedIn).secret;
          // The reply's body is lost after its cookie was stored: the page's
          // whoAmI carries the cookie and finds the new admin.
          expect(
            await bench.call(bench.lookup(), secret),
            isA<Proceed>(),
          );
        });
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final _signedOut = isA<Refusal>().having(
  (r) => r.answer,
  'answer',
  AccessAnswer.unauthorized,
);
