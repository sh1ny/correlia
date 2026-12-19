import 'package:correlia_server/src/access/access_command.dart';
import 'package:correlia_server/src/access/first_admin_setup.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/sign_in_bench.dart';

const _jonas = 'jonas@example.org';

/// The printed form of a first-admin token.
final _tokenPattern = RegExp(r'fa1\.[A-Za-z0-9_-]{43}');

/// One api start run in process: its key watch, what it printed to standard
/// error, its log, and the token writes it committed.
typedef _Start = ({
  KeyWatch watch,
  List<String> printed,
  List<String> logged,
  List<(FirstAdminToken, TokenWrite)> writes,
});

void main() {
  withServerpod(
    'first admin tokens',
    (builder, endpoints) {
      late SignInBench bench;
      late FakeMailQueue queue;
      late SignInService service;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        queue = FakeMailQueue();
        service = bench.service(queue: queue);
      });

      /// Starts an api process in process with [config] as its config file:
      /// its first key read and any setup after it.
      Future<_Start> start({Object? config}) async {
        final printed = <String>[];
        final logged = <String>[];
        final writes = <(FirstAdminToken, TokenWrite)>[];
        final printToken = printsTokenAtStart(config);
        final watch = KeyWatch(
          keys: benchKeys,
          store: SqlKeyStore(benchKeys, bench.transact()),
          log: logged.add,
          periodic: false,
          onTokenWrite: (token, write) => writes.add((token, write)),
          announce: (token) => announceFirstAdmin(
            token,
            printToken: printToken,
            origin: benchOrigin,
            printLine: printed.add,
            log: logged.add,
          ),
        );
        addTearDown(watch.stop);
        await watch.start();
        return (
          watch: watch,
          printed: printed,
          logged: logged,
          writes: writes,
        );
      }

      /// The tokens [start] printed.
      List<String> tokensOf(_Start start) => [
        for (final line in start.printed)
          for (final match in _tokenPattern.allMatches(line)) match[0]!,
      ];

      Future<CommandOutcome> tokenCommand() => runAccessCommand(
        const FirstAdminTokenCommand(),
        benchKeys,
        bench.transact(),
      );

      Future<int> count(String table) async =>
          (await bench.session.db.unsafeQuery(
                'SELECT count(*) FROM $table',
              )).single[0]!
              as int;

      Future<RequestAnswer> ask(String token) =>
          service.requestClaim(token, _jonas);

      test('AC14 each start replaces the token', () async {
        final first = await start();
        final second = await start();
        final [t1] = tokensOf(first);
        final [t2] = tokensOf(second);
        expect(t2, isNot(t1));
        expect(await ask(t1), same(const RequestTokenRefused()));
        expect(await ask(t2), same(const RequestAnswered()));
        for (final line in [...first.logged, ...second.logged]) {
          expect(line, isNot(contains('fa1.')));
        }
      });

      test('AC15b printing turned off', () async {
        final config = {
          'firstAdmin': {'printTokenAtStart': false},
        };
        final started = await start(config: config);
        expect(started.watch.ready, isTrue);
        expect(started.printed, isEmpty);
        for (final line in started.logged) {
          expect(line, isNot(contains('fa1.')));
        }
        expect(
          started.logged,
          contains(contains('Run `access first-admin-token`')),
        );
        final outcome = await tokenCommand();
        expect(outcome.exitCode, 0);
        final token = _tokenPattern.firstMatch(outcome.message)![0]!;
        expect(await ask(token), same(const RequestAnswered()));
      });

      test('AC15c the printed token is lost or stale', () async {
        final starts = await Future.wait([start(), start()]);
        final printed = [for (final s in starts) ...tokensOf(s)];
        expect(printed, hasLength(2));
        final writes = [for (final s in starts) ...s.writes];
        writes.sort((a, b) => a.$2.generation.compareTo(b.$2.generation));
        final last = writes.last.$1.text;
        final stale = printed.singleWhere((t) => t != last);
        expect(await ask(stale), same(const RequestTokenRefused()));
        expect(await ask(last), same(const RequestAnswered()));
        final code = queue.mails.single.code;

        final outcome = await tokenCommand();
        expect(outcome.exitCode, 0);
        final fresh = _tokenPattern.firstMatch(outcome.message)![0]!;
        expect(
          await service.enterClaim(last, _jonas, code),
          isA<EntryTokenRefused>(),
        );
        await bench.advance(const Duration(minutes: 1));
        expect(await ask(stale), same(const RequestTokenRefused()));
        expect(await ask(last), same(const RequestTokenRefused()));
        expect(await ask(fresh), same(const RequestAnswered()));
        expect(
          await service.enterClaim(fresh, _jonas, queue.mails.last.code),
          isA<EntrySignedIn>(),
        );
      });

      test('AC15 no token after the first admin', () async {
        final before = await tokenCommand();
        final earlier = _tokenPattern.firstMatch(before.message)![0]!;
        await bench.person('admin@example.org', state: 'active', role: 'admin');
        final started = await start();
        expect(started.watch.ready, isTrue);
        expect(started.printed, isEmpty);
        expect(started.writes, isEmpty);
        expect(
          started.logged,
          isNot(contains(contains('No admin exists yet'))),
        );
        final outcome = await tokenCommand();
        expect(outcome.exitCode, 1);
        expect(outcome.message, contains('An admin exists already'));
        expect(_tokenPattern.hasMatch(outcome.message), isFalse);
        expect(await ask(earlier), same(const RequestTokenRefused()));
      });

      test('AC15d two first starts', () async {
        await bench.clear();
        final starts = await Future.wait([start(), start()]);
        expect(await count('first_admin'), 1);
        expect(await count('access_key_check'), 1);
        for (final started in starts) {
          expect(started.watch.ready, isTrue);
        }
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
