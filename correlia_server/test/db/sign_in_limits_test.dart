import 'dart:async';

import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/sign_in_bench.dart';

const _ana = 'ana@example.test';
const _ben = 'ben@example.test';
const _cy = 'cy@example.test';
const _dee = 'dee@example.test';

void main() {
  withServerpod(
    'sign-in code limits',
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

      test('SI3 too many requests', () async {
        final ana = await bench.person(_ana);
        for (var i = 0; i < 5; i++) {
          if (i > 0) await bench.advance(const Duration(minutes: 1));
          expect(
            await service.requestCode(_ana),
            same(const RequestAnswered()),
          );
        }
        expect(queue.mails, hasLength(5));
        final fifth = queue.mails.last.code;
        final fifthAt = bench.now;

        await bench.setClock(fifthAt.add(const Duration(seconds: 30)));
        expect(await service.requestCode(_ana), same(const RequestAnswered()));
        await bench.setClock(fifthAt.add(const Duration(seconds: 70)));
        expect(await service.requestCode(_ana), same(const RequestAnswered()));

        expect(queue.mails, hasLength(5));
        expect(queue.released, 2);
        expect(await bench.hourCount(ana), 5);
        expect(await bench.budget(mailBudgetName), 5);

        await bench.setClock(fifthAt.add(const Duration(seconds: 80)));
        expect(
          await service.enterCode(_ana, fifth),
          isA<EntrySignedIn>(),
        );
        bench.expectNoSecretsLogged([_ana, ...codes.drawn]);
      });

      group('SI3b two requests at the same moment', () {
        /// Two processes, each with its own queue, asking for [_ana]'s code
        /// once both have passed their first key read.
        Future<void> run({required bool together}) async {
          final ana = await bench.person(_ana);
          final queues = [FakeMailQueue(), FakeMailQueue()];
          final paused = [Completer<void>(), Completer<void>()];
          final go = [Completer<void>(), Completer<void>()];
          SignInService process(int i) => bench.service(
            queue: queues[i],
            codes: codes,
            probe: (step, _) async {
              if (step == SignInStep.addressLookup) {
                paused[i].complete();
                await go[i].future;
              }
            },
          );
          final calls = [
            process(0).requestCode(_ana),
            process(1).requestCode(_ana),
          ];
          await Future.wait([for (final p in paused) p.future]);
          if (together) {
            go[0].complete();
            go[1].complete();
          } else {
            go[0].complete();
            await calls[0];
            go[1].complete();
          }
          final answers = await Future.wait(calls);

          expect(answers, everyElement(same(const RequestAnswered())));
          final mails = [...queues[0].mails, ...queues[1].mails];
          expect(mails, hasLength(1));
          expect(queues[0].released + queues[1].released, 1);
          expect(await bench.hourCount(ana), 1);
          expect(await bench.budget(mailBudgetName), 1);
          expect(
            await service.enterCode(_ana, mails.single.code),
            isA<EntrySignedIn>(),
          );
        }

        test('one after the other', () => run(together: false));
        test('released together', () => run(together: true));
      });

      test('SI3c the server-wide mail limit', () async {
        final limited = bench.service(
          queue: queue,
          codes: codes,
          maxPerHour: 3,
        );
        final people = [_ana, _ben, _cy, _dee];
        for (final address in people) {
          await bench.person(address);
        }
        for (final address in people) {
          expect(
            await limited.requestCode(address),
            same(const RequestAnswered()),
          );
          await bench.advance(const Duration(minutes: 10));
        }
        expect([for (final m in queue.mails) m.address], [_ana, _ben, _cy]);
        expect(await bench.budget(mailBudgetName), 3);
        expect(
          bench.lines,
          contains(
            'Sign-in mail limit reached: code requests send no mail until '
            "the server's hour window ends",
          ),
        );

        // The window opened with the first request, at the bench start.
        await bench.setClock(
          benchStart.add(const Duration(minutes: 59, seconds: 59)),
        );
        expect(await limited.requestCode(_dee), same(const RequestAnswered()));
        expect(queue.mails, hasLength(3));
        await bench.setClock(benchStart.add(const Duration(hours: 1)));
        expect(await limited.requestCode(_dee), same(const RequestAnswered()));
        expect(queue.mails.last.address, _dee);
        expect(queue.mails, hasLength(4));
        expect(await bench.budget(mailBudgetName), 1);
        expect(
          await limited.enterCode(_dee, queue.mails.last.code),
          isA<EntrySignedIn>(),
        );
        bench.expectNoSecretsLogged([...people, ...codes.drawn]);
      });

      test('SI4 removed people get no code', () async {
        final ana = await bench.person(_ana);
        final ben = await bench.person(_ben, state: 'active');
        await bench.remove(ana);
        await bench.remove(ben);
        expect(await service.requestCode(_ana), same(const RequestAnswered()));
        expect(await service.requestCode(_ben), same(const RequestAnswered()));
        expect(queue.mails, isEmpty);
        expect(await bench.code(ana), isNull);
        expect(await bench.code(ben), isNull);
        expect(codes.drawn, isEmpty);
      });

      test('SI4b a full mail queue keeps the earlier code', () async {
        final ana = await bench.person(_ana);
        expect(await service.requestCode(_ana), same(const RequestAnswered()));
        final earlier = queue.mails.single.code;
        final stored = await bench.code(ana);
        await bench.advance(const Duration(minutes: 1));

        queue.capacity = 0;
        expect(await service.requestCode(_ana), same(const RequestAnswered()));
        expect(queue.mails, hasLength(1));
        expect(await bench.code(ana), stored);
        expect(await bench.hourCount(ana), 1);
        expect(await bench.budget(mailBudgetName), 1);
        expect(
          bench.lines,
          contains('Sign-in code request not taken: the mail queue is full'),
        );

        queue.capacity = 100;
        expect(await service.enterCode(_ana, earlier), isA<EntrySignedIn>());
        bench.expectNoSecretsLogged([_ana, ...codes.drawn]);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
