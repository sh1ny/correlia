import 'dart:async';
import 'dart:io';

import 'package:correlia_server/src/access/access_check.dart';
import 'package:correlia_server/src/access/access_pipeline.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/person_access.dart' show testServiceSecret;
import '../support/sign_in_bench.dart';

const _ana = 'ana@example.test';
const _ben = 'ben@example.test';
const _cy = 'cy@example.test';
const _gone = 'gone@example.test';
const _nobody = 'nobody@example.test';

/// The mail [queue] got for [address] last.
String _mailed(FakeMailQueue queue, String address) =>
    queue.mails.lastWhere((m) => m.address == address).code;

/// Asks for a code for [address] and returns the mailed one.
Future<String> _codeFor(
  SignInService service,
  FakeMailQueue queue,
  String address,
) async {
  final before = queue.mails.length;
  expect(await service.requestCode(address), isA<RequestAnswered>());
  expect(queue.mails, hasLength(before + 1));
  return _mailed(queue, address);
}

void main() {
  withServerpod(
    'sign-in codes',
    (builder, _) {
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

      test('SI1 invited and unknown addresses look the same', () async {
        final ana = await bench.person(_ana);
        final people = await bench.session.db.unsafeQuery(
          'SELECT count(*) FROM person',
        );
        final invited = await service.requestCode(_ana);
        final unknown = await service.requestCode(_nobody);
        expect(invited, isA<RequestAnswered>());
        expect(unknown, isA<RequestAnswered>());
        expect(identical(invited, unknown), isTrue);
        expect(queue.mails, [(address: _ana, code: codes.drawn.single)]);
        expect(await bench.code(ana), isNotNull);
        expect(
          (await bench.session.db.unsafeQuery(
            'SELECT count(*) FROM person',
          )).single[0],
          people.single[0],
        );
        expect(
          await bench.session.db.unsafeQuery(
            'SELECT 1 FROM person WHERE email = @a',
            parameters: QueryParameters.named({'a': _nobody}),
          ),
          isEmpty,
        );
        expect(await bench.budget(mailBudgetName), 1);
        bench.expectNoSecretsLogged([_ana, _nobody, ...codes.drawn]);
      });

      test('SI1b failures look the same for every address', () async {
        final ana = await bench.person(_ana);
        final gone = await bench.person(_gone);
        final earlier = await _codeFor(service, queue, _ana);
        await bench.remove(gone);
        await bench.advance(const Duration(minutes: 1));
        final before = await bench.code(ana);
        final mailsBefore = queue.mails.length;

        // First run: the invited person's row is held past the cutoffs.
        final reached = <String>[];
        final held = bench.service(
          queue: queue,
          codes: codes,
          deadline: const Duration(milliseconds: 800),
          probe: (step, _) async {
            if (step == SignInStep.keyLock) reached.add('keyLock');
          },
        );
        final release = await bench.hold(
          (session, tx) => session.db.unsafeQuery(
            'SELECT 1 FROM person WHERE id = @id FOR UPDATE',
            parameters: QueryParameters.named({'id': ana}),
            transaction: tx,
          ),
        );
        final requests = [
          for (final a in [_ana, _gone, _nobody]) await held.requestCode(a),
        ];
        final entries = [
          for (final a in [_ana, _gone, _nobody])
            await held.enterCode(a, earlier),
        ];
        await release();
        for (final answer in requests) {
          expect(answer, same(const RequestAnswered()));
        }
        for (final answer in entries) {
          expect(answer, same(const EntryRefused()));
        }
        // The removed and unknown addresses reached the locked key read
        // without waiting; the invited address's calls never did.
        expect(reached, hasLength(4));
        final waits = bench.lines.where(
          (l) => RegExp(
            r'^Sign-in code (request|entry) rolled back: '
            '(lock_not_available|query_canceled)',
          ).hasMatch(l),
        );
        expect(waits, hasLength(2), reason: bench.lines.join('\n'));
        expect(await bench.code(ana), before);
        expect(await bench.hourCount(ana), 1);
        expect(await bench.budget(mailBudgetName), 1);
        // Each entry for the removed and unknown address is charged once.
        expect(await bench.budget(guessBudgetName), 2);
        expect(queue.mails, hasLength(mailsBefore));
        expect(await bench.liveSessions(), 0);

        // Second run: the address lookup statement fails for everyone.
        bench.lines.clear();
        final faults = <String>[];
        final failing = bench.service(
          queue: queue,
          codes: codes,
          probe: (step, tx) async {
            if (step == SignInStep.addressLookup) {
              faults.add('lookup');
              await tx.query('SELECT 1 / 0');
            }
          },
        );
        final requests2 = [
          for (final a in [_ana, _gone, _nobody]) await failing.requestCode(a),
        ];
        final entries2 = [
          for (final a in [_ana, _gone, _nobody])
            await failing.enterCode(a, earlier),
        ];
        expect(requests2, everyElement(same(const RequestAnswered())));
        expect(entries2, everyElement(same(const EntryRefused())));
        expect(faults, hasLength(6));
        expect(
          bench.lines.where((l) => l.contains('rolled back')),
          hasLength(6),
        );
        expect(await bench.code(ana), before);
        expect(await bench.budget(guessBudgetName), 2);
        expect(await bench.budget(mailBudgetName), 1);
        expect(queue.mails, hasLength(mailsBefore));
        expect(await bench.liveSessions(), 0);
        bench.expectNoSecretsLogged([_ana, _gone, _nobody, ...codes.drawn]);
      });

      group('SI1c commits whose outcome is unknown', () {
        Future<void> run({required bool committed}) async {
          final ana = await bench.person(_ana);
          final ben = await bench.person(_ben);
          final cy = await bench.person(_cy);
          final anaEarlier = await _codeFor(service, queue, _ana);
          final benCode = await _codeFor(service, queue, _ben);
          final cyCode = await _codeFor(service, queue, _cy);
          await bench.advance(const Duration(minutes: 1));
          final wrong = cyCode == '000000' ? '000001' : '000000';
          final anaBefore = await bench.code(ana);
          final mails = queue.mails.length;
          final lossy = bench.service(
            queue: queue,
            codes: codes,
            transact: committed
                ? lostAcknowledgement(bench.transact())
                : failAfterCommitSent(bench.transact()),
          );

          expect(await lossy.requestCode(_ana), same(const RequestAnswered()));
          expect(
            await lossy.enterCode(_ben, benCode),
            same(const EntryRefused()),
          );
          expect(await lossy.enterCode(_cy, wrong), same(const EntryRefused()));
          expect(queue.mails, hasLength(mails));

          final anaCode = await bench.code(ana);
          if (committed) {
            expect(anaCode!.challenge, anaBefore!.challenge + 1);
            expect(
              anaCode.digest,
              expectedDigest(ana, anaCode.challenge, codes.drawn.last),
            );
            expect(await bench.hourCount(ana), 2);
            expect(await bench.budget(mailBudgetName), 4);
            expect(await bench.code(ben), isNull);
            expect(await bench.liveSessions(ben), 1);
            expect((await bench.code(cy))!.tries, 1);
            expect(await bench.budget(guessBudgetName), 1);
          } else {
            expect(anaCode, anaBefore);
            expect(await bench.hourCount(ana), 1);
            expect(await bench.budget(mailBudgetName), 3);
            expect((await bench.code(ben))!.tries, 0);
            expect(await bench.liveSessions(), 0);
            expect((await bench.code(cy))!.tries, 0);
            expect(await bench.budget(guessBudgetName), isNull);
          }
          expect(
            bench.lines.where((l) => l.contains('outcome unknown')),
            hasLength(3),
          );

          // Later, each person signs in with a new code.
          await bench.advance(const Duration(minutes: 1));
          for (final address in [_ana, _ben, _cy]) {
            final fresh = await _codeFor(service, queue, address);
            expect(
              await service.enterCode(address, fresh),
              isA<EntrySignedIn>(),
              reason: address,
            );
          }
          bench.expectNoSecretsLogged([
            _ana,
            _ben,
            _cy,
            anaEarlier,
            ...codes.drawn,
          ]);
        }

        test('the commit applied', () => run(committed: true));
        test('the commit failed', () => run(committed: false));
      });

      group('SI1e a failure before the first key read answers 503', () {
        /// A transaction that fails before its body runs, as a refused
        /// connection does, with [outcome] for [error].
        Transact failing(TxResult<Never> Function(Object error) outcome) =>
            <T>(body) async =>
                outcome(const SocketException('connection refused'))
                    as TxResult<T>;

        for (final (name, outcome) in [
          ('rolled back', (Object e) => TxRolledBack<Never>(e)),
          ('unknown', (Object e) => TxUnknown<Never>(e)),
        ]) {
          test('the connection is refused ($name)', () async {
            await bench.person(_ana);
            final mails = queue.mails.length;
            final refused = bench.service(
              queue: queue,
              codes: codes,
              transact: failing(outcome),
            );
            for (final address in [_ana, _nobody]) {
              expect(
                await refused.requestCode(address),
                same(const RequestUnavailable()),
                reason: address,
              );
              expect(
                await refused.enterCode(address, '123456'),
                same(const EntryUnavailable()),
                reason: address,
              );
            }
            expect(queue.mails, hasLength(mails));
            expect(bench.lines, everyElement(contains('refused')));
            bench.expectNoSecretsLogged([_ana, _nobody]);
          });
        }
      });

      group('SI1d a key rotation and an unknown address', () {
        const keyL = 'sign-in-test-other-secret-0123456789abcdef';
        const otherOrigin = 'http://localhost:9182';

        /// Commits one reset of [change]: a flagged key reset or an
        /// origin-only reset.
        Future<void> reset(String change) async {
          final result = await bench.transact()<void>(
            (tx) => resetAccess(
              tx,
              change == 'key'
                  ? AccessKeys.fromSecret(keyL, benchOrigin)
                  : AccessKeys.fromSecret(testServiceSecret, otherOrigin),
              change == 'key'
                  ? const ResetFlags(newServiceSecret: true)
                  : const ResetFlags(newConsoleOrigin: true),
            ),
          );
          expect(result, isA<TxCommitted<void>>());
        }

        test('a call after the reset answers 503 from its first key read, '
            'and the next is refused by the startup gate', () async {
          for (final change in ['key', 'origin']) {
            for (final kind in ['request', 'correct', 'wrong']) {
              for (final address in [_ana, _nobody]) {
                final label = '$change $kind $address';
                await bench.clear();
                await bench.createRows(benchKeys);
                bench.lines.clear();
                final ana = await bench.person(_ana);
                final code = await _codeFor(service, queue, _ana);
                await bench.advance(const Duration(minutes: 1));
                final mails = queue.mails.length;
                final budgets = [
                  await bench.budget(mailBudgetName),
                  await bench.budget(guessBudgetName),
                ];

                final watch = KeyWatch(
                  keys: benchKeys,
                  store: SqlKeyStore(benchKeys, bench.transact()),
                  log: bench.lines.add,
                  announce: (_) {},
                  clock: () => Duration.zero,
                );
                await watch.tick();
                expect(watch.ready, isTrue, reason: label);
                final steps = <SignInStep>[];
                final process = bench.service(
                  queue: queue,
                  codes: codes,
                  probe: (step, _) async => steps.add(step),
                  onMismatch: ({required origin, recorded}) =>
                      watch.observeMismatch(origin: origin, recorded: recorded),
                );

                /// One call through the startup gate of D10.
                Future<String> call() async {
                  final judged = await judgeCall(
                    CallFacts(
                      method: kind == 'request'
                          ? 'signIn.requestCode'
                          : 'signIn.enterCode',
                      role: ProcessRole.api,
                      ready: watch.ready,
                      authorization: const NoAuthorization(),
                      cookieSecret: null,
                      sessionHeader: null,
                      localAllowed: false,
                    ),
                    lookup: const _NoLookup(),
                    machines: const _NoMachines(),
                    check: const RuleAccessCheck(),
                  );
                  if (judged case Refusal(stage: 'startup')) return 'gate 503';
                  final answer = kind == 'request'
                      ? await process.requestCode(address)
                      : await process.enterCode(
                          address,
                          kind == 'correct'
                              ? code
                              : (code == '000000' ? '000001' : '000000'),
                        );
                  return switch (answer) {
                    RequestUnavailable() || EntryUnavailable() => '503',
                    _ => '$answer',
                  };
                }

                await reset(change);
                expect(await call(), '503', reason: label);
                expect(steps, [SignInStep.keyRead], reason: label);
                steps.clear();
                expect(await call(), 'gate 503', reason: label);
                expect(steps, isEmpty, reason: label);

                expect(queue.mails, hasLength(mails), reason: label);
                expect(await bench.code(ana), isNull, reason: label);
                expect(await bench.liveSessions(), 0, reason: label);
                expect(
                  [
                    await bench.budget(mailBudgetName),
                    await bench.budget(guessBudgetName),
                  ],
                  budgets,
                  reason: label,
                );
                expect(
                  bench.lines,
                  contains(
                    change == 'key'
                        ? 'Sign-in code ${kind == 'request' ? 'request' : 'entry'}'
                              ' refused: key_mismatch'
                        : 'Sign-in code ${kind == 'request' ? 'request' : 'entry'}'
                              ' refused: origin_mismatch',
                  ),
                  reason: label,
                );
                bench.expectNoSecretsLogged([_ana, _nobody, code, keyL]);
              }
            }
          }
        });

        for (final change in ['key', 'origin']) {
          test('calls paused after their first key read roll back at the '
              'locked read ($change)', () async {
            for (final kind in ['request', 'correct', 'wrong']) {
              final label = '$change $kind';
              await bench.clear();
              await bench.createRows(benchKeys);
              bench.lines.clear();
              final ana = await bench.person(_ana);
              final code = await _codeFor(service, queue, _ana);
              await bench.advance(const Duration(minutes: 1));
              final mails = queue.mails.length;
              final before = await bench.code(ana);
              final budgets = [
                await bench.budget(mailBudgetName),
                await bench.budget(guessBudgetName),
              ];
              final paused = {
                _ana: Completer<void>(),
                _nobody: Completer<void>(),
              };
              final go = {_ana: Completer<void>(), _nobody: Completer<void>()};
              final personLocked = <String, bool>{};

              SignInService process(String address) => bench.service(
                queue: queue,
                codes: codes,
                probe: (step, _) async {
                  switch (step) {
                    case SignInStep.addressLookup:
                      paused[address]!.complete();
                      await go[address]!.future;
                    case SignInStep.keyLock:
                      personLocked[address] = await _personIsLocked(
                        bench,
                        ana,
                      );
                    case _:
                  }
                },
              );

              Future<Object> call(String address) => kind == 'request'
                  ? process(address).requestCode(address)
                  : process(address).enterCode(
                      address,
                      kind == 'correct'
                          ? code
                          : (code == '000000' ? '000001' : '000000'),
                    );

              final calls = [call(_ana), call(_nobody)];
              await Future.wait([for (final c in paused.values) c.future]);
              await reset(change);
              // One at a time, so each lock probe sees only its own call.
              go[_ana]!.complete();
              final answers = [await calls[0]];
              go[_nobody]!.complete();
              answers.add(await calls[1]);

              expect(personLocked, {_ana: true, _nobody: false}, reason: label);
              expect(answers[0], same(answers[1]), reason: label);
              expect(
                answers[0],
                kind == 'request'
                    ? same(const RequestAnswered())
                    : same(const EntryRefused()),
                reason: label,
              );
              expect(queue.mails, hasLength(mails), reason: label);
              // The reset voided the code; the calls wrote none.
              expect(await bench.code(ana), isNull, reason: label);
              expect(before, isNotNull);
              expect(await bench.liveSessions(), 0, reason: label);
              expect(
                [
                  await bench.budget(mailBudgetName),
                  await bench.budget(guessBudgetName),
                ],
                budgets,
                reason: label,
              );
              final noun = kind == 'request' ? 'request' : 'entry';
              expect(
                bench.lines.where(
                  (l) =>
                      l == 'Sign-in code $noun rolled back: ${change}_mismatch',
                ),
                hasLength(2),
                reason: '$label\n${bench.lines.join('\n')}',
              );
              bench.expectNoSecretsLogged([_ana, _nobody, code, keyL]);
            }
          });
        }
      });

      test('SI2 a new code replaces the old one', () async {
        await bench.person(_ana);
        final first = await _codeFor(service, queue, _ana);
        await bench.advance(const Duration(minutes: 1));
        final second = await _codeFor(service, queue, _ana);
        expect(second, isNot(first));
        expect(await service.enterCode(_ana, first), isA<EntryRefused>());
        expect(await service.enterCode(_ana, second), isA<EntrySignedIn>());
      });

      test('SI2b a redraw never repeats the replaced code', () async {
        final ana = await bench.person(_ana);
        codes.then(['424242']);
        expect(await _codeFor(service, queue, _ana), '424242');
        await bench.advance(const Duration(minutes: 1));
        codes.then(['424242', '171717']);
        expect(await _codeFor(service, queue, _ana), '171717');
        expect(codes.drawn, ['424242', '424242', '171717']);
        final stored = await bench.code(ana);
        expect(
          stored!.digest,
          expectedDigest(ana, stored.challenge, '171717'),
        );
        expect(await service.enterCode(_ana, '424242'), isA<EntryRefused>());
        expect(await service.enterCode(_ana, '171717'), isA<EntrySignedIn>());
      });

      test('SI5 a correct code signs in', () async {
        final ana = await bench.person(_ana);
        final code = await _codeFor(service, queue, _ana);
        await bench.advance(const Duration(minutes: 9, seconds: 59));
        final answer = await service.enterCode(_ana, code);
        expect(answer, isA<EntrySignedIn>());
        answer as EntrySignedIn;
        expect(answer.personId, ana);
        expect(answer.email, _ana);
        expect(answer.secret, startsWith('cs1.'));
        expect(await bench.liveSessions(ana), 1);
        expect(await bench.state(ana), 'active');
        expect(await service.enterCode(_ana, code), isA<EntryRefused>());
        expect(await bench.liveSessions(ana), 1);
      });

      test('SI6 the code expires', () async {
        final ana = await bench.person(_ana);
        final code = await _codeFor(service, queue, _ana);
        await bench.advance(const Duration(minutes: 10));
        expect(await service.enterCode(_ana, code), isA<EntryRefused>());
        expect(await bench.liveSessions(ana), 0);
        expect(await bench.state(ana), 'invited');
      });

      test('SI7 five wrong entries end the code', () async {
        final ana = await bench.person(_ana);
        final code = await _codeFor(service, queue, _ana);
        final wrong = [
          for (var i = 0; i < 6; i++) '00000$i',
        ].where((c) => c != code).take(5);
        for (final entry in wrong) {
          expect(await service.enterCode(_ana, entry), isA<EntryRefused>());
        }
        expect((await bench.code(ana))!.tries, 5);
        expect(await service.enterCode(_ana, code), isA<EntryRefused>());
        expect(await bench.liveSessions(ana), 0);
      });

      test('SI8 malformed entries', () async {
        final ana = await bench.person(_ana);
        final code = await _codeFor(service, queue, _ana);
        expect(
          await service.enterCode(_ana, code.substring(1)),
          isA<EntryRefused>(),
        );
        expect(await service.enterCode(_ana, 'abcdef'), isA<EntryRefused>());
        expect((await bench.code(ana))!.tries, 2);
        expect(await bench.budget(guessBudgetName), 2);
        expect(
          await service.enterCode(_ana, '  $code  '),
          isA<EntrySignedIn>(),
        );
      });

      test('SI8i a correct entry whose commit is not acknowledged', () async {
        final ana = await bench.person(_ana);
        final code = await _codeFor(service, queue, _ana);
        final lossy = bench.service(
          queue: queue,
          codes: codes,
          transact: lostAcknowledgement(bench.transact()),
        );
        expect(await lossy.enterCode(_ana, code), same(const EntryRefused()));
        expect(await bench.code(ana), isNull);
        expect(await bench.liveSessions(ana), 1);
        // Nobody holds its secret; it expires after 12 idle hours.
        Future<bool> idle() async =>
            (await bench.session.db.unsafeQuery(
                  'SELECT "lastUsedAt" <= correlia_now() - interval \'12 hours\' '
                  'FROM person_session WHERE "personId" = @id',
                  parameters: QueryParameters.named({'id': ana}),
                )).single[0]!
                as bool;
        expect(await idle(), isFalse);
        await bench.advance(const Duration(hours: 11, minutes: 59));
        expect(await idle(), isFalse);
        await bench.advance(const Duration(minutes: 1));
        expect(await idle(), isTrue);
        expect(await service.enterCode(_ana, code), isA<EntryRefused>());
        final fresh = await _codeFor(service, queue, _ana);
        expect(await service.enterCode(_ana, fresh), isA<EntrySignedIn>());
      });

      group('SI8j a wrong entry whose commit is not acknowledged', () {
        late int ana;
        late String code;
        late String wrong;
        late SignInService lossy;

        setUp(() async {
          ana = await bench.person(_ana);
          code = await _codeFor(service, queue, _ana);
          wrong = code == '000000' ? '000001' : '000000';
          lossy = bench.service(
            queue: queue,
            codes: codes,
            transact: lostAcknowledgement(bench.transact()),
          );
        });

        test('one lost wrong entry, then the correct code', () async {
          expect(
            await lossy.enterCode(_ana, wrong),
            same(const EntryRefused()),
          );
          expect((await bench.code(ana))!.tries, 1);
          expect(await bench.budget(guessBudgetName), 1);
          expect(await service.enterCode(_ana, code), isA<EntrySignedIn>());
        });

        test('the same wrong code again, then the correct code', () async {
          expect(
            await lossy.enterCode(_ana, wrong),
            same(const EntryRefused()),
          );
          expect(await service.enterCode(_ana, wrong), isA<EntryRefused>());
          expect((await bench.code(ana))!.tries, 2);
          expect(await bench.budget(guessBudgetName), 2);
          expect(await service.enterCode(_ana, code), isA<EntrySignedIn>());
        });

        test('a lost fifth wrong entry', () async {
          for (var i = 0; i < 4; i++) {
            expect(await service.enterCode(_ana, wrong), isA<EntryRefused>());
          }
          expect(
            await lossy.enterCode(_ana, wrong),
            same(const EntryRefused()),
          );
          expect(await service.enterCode(_ana, code), isA<EntryRefused>());
          expect(await bench.liveSessions(ana), 0);
          await bench.advance(const Duration(minutes: 1));
          final fresh = await _codeFor(service, queue, _ana);
          expect(await service.enterCode(_ana, fresh), isA<EntrySignedIn>());
        });
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}

/// Whether [personId]'s row is locked by another transaction now.
Future<bool> _personIsLocked(SignInBench bench, int personId) async {
  final probe = await bench.session.serverpod.createSession(
    enableLogging: false,
  );
  try {
    await probe.db.transaction<void>((tx) async {
      await probe.db.unsafeQuery(
        'SELECT 1 FROM person WHERE id = @id FOR UPDATE NOWAIT',
        parameters: QueryParameters.named({'id': personId}),
        transaction: tx,
      );
    });
    return false;
  } on DatabaseQueryException catch (error) {
    if ('$error'.contains('55P03')) return true;
    rethrow;
  } finally {
    await probe.close();
  }
}

final class _NoLookup implements SessionLookup {
  const _NoLookup();

  @override
  Future<SessionLookupResult> find(String cookieSecret) =>
      throw StateError('a public rule reads no session');

  @override
  Future<void> touch(FoundSession session) async {}
}

final class _NoMachines implements MachineCredentials {
  const _NoMachines();

  @override
  MachineCaller? resolve(String bearer) => null;
}
