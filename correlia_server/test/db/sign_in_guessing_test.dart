import 'dart:async';
import 'dart:math';

import 'package:correlia_server/src/access/access_command.dart';
import 'package:correlia_server/src/access/access_pipeline.dart';
import 'package:correlia_server/src/access/access_rules.dart';
import 'package:correlia_server/src/access/first_admin_setup.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/session_lookup.dart';
import 'package:correlia_server/src/access/session_manager.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:serverpod/serverpod.dart' show QueryParameters;
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

const _ana = 'ana@example.test';
const _ben = 'ben@example.test';
const _cy = 'cy@example.test';
const _dee = 'dee@example.test';

/// The [i]th address nobody invited.
String _stranger(int i) => 'stranger$i@example.test';

/// A six-digit code that is not [code].
String _wrong(String code) => code == '000000' ? '000001' : '000000';

void main() {
  withServerpod(
    'sign-in guessing',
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

      /// Asks for a code for [address] and returns the mailed one.
      Future<String> codeFor(String address) async {
        expect(
          await service.requestCode(address),
          same(const RequestAnswered()),
        );
        return queue.mails.lastWhere((m) => m.address == address).code;
      }

      test('SI8b unknown and removed addresses cannot sign in', () async {
        final ana = await bench.person(_ana);
        await bench.person(_ben);
        final cy = await bench.person(_cy);
        codes.then(['111111', '222222', '333333']);
        expect(await codeFor(_ana), '111111');
        final benCode = await codeFor(_ben);
        expect(benCode, '222222');
        final cyCode = await codeFor(_cy);
        await bench.remove(cy);

        expect(
          await service.enterCode('nobody@example.test', '111111'),
          same(const EntryRefused()),
        );
        expect(
          await service.enterCode(_cy, cyCode),
          same(const EntryRefused()),
        );
        expect(
          await service.enterCode(_ana, benCode),
          same(const EntryRefused()),
        );

        expect(await bench.liveSessions(), 0);
        expect(await bench.budget(guessBudgetName), 3);
        expect((await bench.code(ana))!.tries, 1);
        bench.expectNoSecretsLogged([_ana, _ben, _cy, ...codes.drawn]);
      });

      test('SI8c the server-wide budget', () async {
        final ana = await bench.person(_ana);
        final ben = await bench.person(_ben);
        await bench.person(_cy);
        final dee = await bench.person(_dee);
        final anaCode = await codeFor(_ana);
        final benCode = await codeFor(_ben);
        final cyCode = await codeFor(_cy);
        final signedIn = await service.enterCode(_cy, cyCode);
        expect(signedIn, isA<EntrySignedIn>());
        final secret = (signedIn as EntrySignedIn).secret;

        // 100 wrong entries in the window's first 200 seconds.
        final windowStart = bench.now;
        for (var i = 0; i < 100; i++) {
          final answer = switch (i % 4) {
            0 => await service.enterCode(_ana, _wrong(anaCode)),
            1 => await service.enterCode(_ben, _wrong(benCode)),
            _ => await service.enterCode(_stranger(i), '123456'),
          };
          expect(answer, same(const EntryRefused()));
          await bench.advance(const Duration(seconds: 2));
        }
        expect(await bench.budget(guessBudgetName), 100);
        expect((await bench.code(ana))!.tries, 5);
        expect((await bench.code(ben))!.tries, 5);

        await bench.setClock(windowStart.add(const Duration(minutes: 5)));
        final deeCode = await codeFor(_dee);
        expect(
          await service.enterCode(_dee, deeCode),
          same(const EntryRefused()),
        );
        expect(
          await service.enterCode(_stranger(200), '123456'),
          same(const EntryRefused()),
        );
        expect((await bench.code(dee))!.tries, 0);
        expect(await bench.budget(guessBudgetName), 100);
        expect(await bench.liveSessions(dee), 0);

        final lookup = DatabaseSessionLookup(
          transact: bench.transact(),
          log: bench.lines.add,
          origin: benchOrigin,
        );
        expect(await lookup.find(secret), isA<FoundSession>());
        expect(
          bench.lines.where(
            (l) =>
                l ==
                'Sign-in entries refused: the guessing budget is spent until '
                    'its window ends',
          ),
          hasLength(1),
        );

        await bench.setClock(
          windowStart.add(const Duration(minutes: 9, seconds: 59)),
        );
        expect(
          await service.enterCode(_dee, deeCode),
          same(const EntryRefused()),
        );
        await bench.setClock(windowStart.add(guessWindow));
        expect(await service.enterCode(_dee, deeCode), isA<EntrySignedIn>());
        bench.expectNoSecretsLogged([
          _ana,
          _ben,
          _cy,
          _dee,
          secret,
          ...codes.drawn,
        ]);
      });

      test(
        "SI8e the budget is shared across the first admin's creation",
        () async {
          final command = await runAccessCommand(
            const FirstAdminTokenCommand(),
            benchKeys,
            bench.transact(),
          );
          final token = RegExp(
            r'fa1\.[A-Za-z0-9_-]{43}',
          ).firstMatch(command.message)![0]!;
          final windowStart = bench.now;
          expect(
            await service.requestClaim(token, _ana),
            same(const RequestAnswered()),
          );
          final spentCode = queue.mails.last.code;

          // 60 failed claim entries in the window's first 2 minutes: five
          // wrong codes spend the claim, then entries meet no live claim.
          for (var i = 0; i < 60; i++) {
            expect(
              await service.enterClaim(token, _ana, _wrong(spentCode)),
              same(const EntryRefused()),
            );
            await bench.advance(const Duration(seconds: 2));
          }
          expect(await bench.budget(guessBudgetName), 60);

          final claimCode = await (() async {
            expect(
              await service.requestClaim(token, _ben),
              same(const RequestAnswered()),
            );
            return queue.mails.last.code;
          })();
          final admin = await service.enterClaim(token, _ben, claimCode);
          expect(admin, isA<EntrySignedIn>());
          final adminId = (admin as EntrySignedIn).personId;
          final adminSession =
              (await bench.session.db.unsafeQuery(
                    'SELECT id FROM person_session WHERE "personId" = @id',
                    parameters: QueryParameters.named({'id': adminId}),
                  )).single[0]!
                  as int;
          final invited = await bench.sessions().invite(
            adminId: adminId,
            adminSessionId: adminSession,
            address: _cy,
            role: PersonRole.viewer,
          );
          expect(invited, isA<PersonInvited>());
          final cy = (invited as PersonInvited).personId;

          for (var i = 0; i < 40; i++) {
            expect(
              await service.enterCode(_stranger(i), '123456'),
              same(const EntryRefused()),
            );
          }
          expect(await bench.budget(guessBudgetName), guessBudget);
          final cyCode = await codeFor(_cy);
          expect(
            await service.enterCode(_cy, cyCode),
            same(const EntryRefused()),
          );
          expect((await bench.code(cy))!.tries, 0);
          expect(await bench.liveSessions(cy), 0);

          await bench.setClock(windowStart.add(guessWindow));
          expect(await service.enterCode(_cy, cyCode), isA<EntrySignedIn>());
          bench.expectNoSecretsLogged([token, admin.secret, ...codes.drawn]);
        },
      );

      group('SI8f the last charge and a correct entry at once', () {
        /// 99 charged entries, then a wrong entry and [_ben]'s correct entry
        /// on two processes, both paused before their budget lock and let
        /// go in [order].
        Future<void> run(String order) async {
          final ben = await bench.person(_ben);
          final benCode = await codeFor(_ben);
          for (var i = 0; i < 99; i++) {
            await service.enterCode(_stranger(i), '123456');
          }
          expect(await bench.budget(guessBudgetName), 99);

          final paused = {
            'wrong': Completer<void>(),
            'correct': Completer<void>(),
          };
          final go = {'wrong': Completer<void>(), 'correct': Completer<void>()};
          SignInService process(String name) => bench.service(
            queue: queue,
            codes: codes,
            probe: (step, _) async {
              if (step == SignInStep.budgetLock) {
                paused[name]!.complete();
                await go[name]!.future;
              }
            },
          );
          final wrong = process('wrong').enterCode(_stranger(99), '123456');
          final correct = process('correct').enterCode(_ben, benCode);
          await Future.wait([for (final p in paused.values) p.future]);
          switch (order) {
            case 'wrong first':
              go['wrong']!.complete();
              await wrong;
              go['correct']!.complete();
            case 'correct first':
              go['correct']!.complete();
              await correct;
              go['wrong']!.complete();
            default:
              go['wrong']!.complete();
              go['correct']!.complete();
          }
          final wrongAnswer = await wrong;
          final correctAnswer = await correct;

          expect(wrongAnswer, same(const EntryRefused()));
          expect(await bench.budget(guessBudgetName), 100);
          switch (correctAnswer) {
            case EntrySignedIn():
              expect(order, isNot('wrong first'));
              expect(await bench.liveSessions(ben), 1);
            case EntryRefused():
              expect(order, isNot('correct first'));
              expect((await bench.code(ben))!.tries, 0);
              expect(await bench.liveSessions(ben), 0);
            case _:
              fail('unexpected answer $correctAnswer');
          }
        }

        for (final order in ['wrong first', 'correct first', 'together']) {
          test(order, () => run(order));
        }
      });

      group('SI8g an out-of-shape entry is not charged', () {
        test('an address that is not one opens no transaction', () async {
          var opened = 0;
          final counting = bench.service(
            queue: queue,
            codes: codes,
            transact: <T>(body) async {
              opened++;
              return TxRolledBack<T>(StateError('no transaction expected'));
            },
          );
          for (final address in [
            'not an address',
            'ana',
            'ana@',
            '@example.test',
            'ana@example',
            'a@b@example.test',
            '<ana@example.test>',
          ]) {
            expect(
              await counting.enterCode(address, '123456'),
              same(const EntryInvalid()),
              reason: address,
            );
            expect(
              await counting.requestCode(address),
              same(const RequestInvalid()),
              reason: address,
            );
          }
          expect(opened, 0);
        });

        test('out-of-shape first-admin tokens get invalid_input', () async {
          final ana = await bench.person(_ana);
          await codeFor(_ana);
          final before = await bench.code(ana);
          final good = FirstAdminToken.generate(Random(7)).text;
          final body = good.substring(firstAdminTokenPrefix.length);
          const alphabet =
              'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'
              '0123456789-_';
          final last = alphabet.indexOf(body[42]);
          final spare = alphabet[(last & ~3) | 1];
          final tokens = {
            'short': good.substring(0, good.length - 1),
            'long': '${good}A',
            'prefix': 'fa2.$body',
            'padding': 'fa1.${body.substring(0, 42)}=',
            'alphabet': 'fa1.${body.substring(0, 20)}+${body.substring(21)}',
            'unused bits': 'fa1.${body.substring(0, 42)}$spare',
          };
          expect(parseFirstAdminToken(good), isNotNull);
          expect(tokens['unused bits']!.length, good.length);

          Future<String> refusal(Future<Object?> call) async {
            try {
              await call;
              return 'answered';
            } on AccessInputException catch (error) {
              return error.code;
            } on AccessUnavailable {
              return 'unavailable';
            }
          }

          final session = builder;
          for (final MapEntry(key: label, value: token) in tokens.entries) {
            expect(
              await refusal(
                endpoints.firstAdmin.requestCode(session, token, _dee),
              ),
              'invalid_input',
              reason: label,
            );
            expect(
              await refusal(
                endpoints.firstAdmin.enterCode(session, token, _dee, '123456'),
              ),
              'invalid_input',
              reason: label,
            );
          }
          expect(
            await refusal(
              endpoints.firstAdmin.requestCode(session, good, 'not an address'),
            ),
            'invalid_input',
          );
          // A well-formed token passes the shape check; this harness has no
          // sign-in service, so it answers unavailable there.
          expect(
            await refusal(
              endpoints.firstAdmin.requestCode(session, good, _dee),
            ),
            'unavailable',
          );
          expect(await bench.budget(guessBudgetName), isNull);
          expect(await bench.code(ana), before);
        });
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
