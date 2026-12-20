@Timeout(Duration(minutes: 6))
@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/access/access_command.dart';
import 'package:correlia_server/src/access/access_rules.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

const _ana = 'ana@example.org';
const _jonas = 'jonas@example.org';

/// Keys from another service secret, at the bench's origin.
final _otherKeys = AccessKeys.fromSecret(
  'correlia-other-service-secret-0123456789abcdef',
  benchOrigin,
);

final _tokenPattern = RegExp(r'fa1\.[A-Za-z0-9_-]{43}');

InviteCommand _invite(String address, PersonRole role) =>
    InviteCommand((address: address, role: role, displayName: null));

const _reset = EndAllSessionsCommand(ResetFlags());

void main() {
  group('AC21 bad command input', () {
    test('an unknown role, a malformed address or an unknown option is a '
        'usage error that repeats no argument', () async {
      const secret = 'correlia-pasted-by-mistake-0123456789';
      for (final args in [
        ['invite', _ana, 'owner'],
        ['invite', 'ana@@example.org', 'viewer'],
        ['invite', 'ana example.org', 'viewer'],
        ['invite', _ana, 'viewer', '--secret=$secret'],
        ['invite', _ana, 'viewer', secret],
        ['first-admin-token', secret],
      ]) {
        final out = _Sink();
        final err = _Sink();
        final status = await runAccessCommandLine(
          ['access', ...args],
          environment: const {},
          out: out.sink,
          err: err.sink,
          // No server directory: a usage error loads nothing.
          serverDir: '/nonexistent',
        );
        expect(status, 2, reason: '$args');
        expect(await out.text, isEmpty);
        final text = await err.text;
        expect(text, contains('Usage:'), reason: '$args');
        expect(text, isNot(contains(secret)), reason: '$args');
        expect(text, isNot(contains('ana@@')), reason: '$args');
      }
    });
  });

  withServerpod(
    'people commands',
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

      Future<CommandOutcome> run(
        AccessCommand command, {
        AccessKeys? keys,
      }) => runAccessCommand(command, keys ?? benchKeys, bench.transact());

      test('AC19 invite from the command line', () async {
        await bench.person(_jonas, state: 'active', role: 'admin');
        final outcome = await run(_invite(_ana, PersonRole.viewer));
        expect(outcome.exitCode, 0, reason: outcome.message);
        expect(outcome.message, contains('Invited $_ana as viewer'));
        expect(
          await rows(
            "SELECT email, role, state FROM person WHERE email = '$_ana'",
          ),
          [
            [_ana, 'viewer', 'invited'],
          ],
        );
        expect(
          await rows('''
            SELECT e.kind, e."actorRef", e.detail FROM access_event e
            JOIN person p ON p.id = e."subjectPersonId"
            WHERE p.email = '$_ana'
          '''),
          [
            ['person_invited', 'command', 'viewer'],
          ],
        );
        // The same address again is refused and changes nothing.
        final again = await run(_invite(_ana, PersonRole.admin));
        expect(again.exitCode, 1);
        expect(again.message, contains('invited or active person already'));
        expect(await count('SELECT count(*) FROM person'), 2);
      });

      test('AC20 invite before any admin exists', () async {
        // An operator who is active, and an invited admin, are not admins.
        await bench.person(
          'olga@example.org',
          state: 'active',
          role: 'operator',
        );
        await bench.person('ida@example.org', role: 'admin');
        for (final role in PersonRole.values) {
          final outcome = await run(_invite(_ana, role));
          expect(outcome.exitCode, 1);
          expect(outcome.message, contains('access first-admin-token'));
        }
        expect(await count('SELECT count(*) FROM person'), 2);
        expect(await count('SELECT count(*) FROM access_event'), 0);
      });

      test('AC21l a command with the wrong key or no key row', () async {
        await bench.person(_jonas, state: 'active', role: 'admin');
        for (final command in [
          _invite(_ana, PersonRole.viewer),
          const FirstAdminTokenCommand(),
        ]) {
          final outcome = await run(command, keys: _otherKeys);
          expect(outcome.exitCode, 1);
          expect(outcome.message, contains('service secret does not match'));
          expect(outcome.message, contains('Nothing changed'));
        }
        expect(await count('SELECT count(*) FROM person'), 1);
        expect(
          await count(
            'SELECT count(*) FROM first_admin WHERE "tokenDigest" IS NOT NULL',
          ),
          0,
        );

        // No api process has created the key-check and first-admin rows.
        await bench.clear();
        await bench.person(_jonas, state: 'active', role: 'admin');
        for (final command in [
          _invite(_ana, PersonRole.viewer),
          const FirstAdminTokenCommand(),
        ]) {
          final outcome = await run(command);
          expect(outcome.exitCode, 1);
          expect(outcome.message, contains('No key check exists yet'));
        }
        expect(await count('SELECT count(*) FROM access_key_check'), 0);
        expect(await count('SELECT count(*) FROM first_admin'), 0);
        expect(await count('SELECT count(*) FROM person'), 1);
        expect(await count('SELECT count(*) FROM access_event'), 0);
      });

      group('AC21q a command with the right key, and the rotation', () {
        test('an invite, then a flagged reset with a new secret', () async {
          final admin = await bench.person(
            _jonas,
            state: 'active',
            role: 'admin',
          );
          final first = await bench.signIn(admin, _jonas);
          final second = await bench.signIn(admin, _jonas);
          final invite = await run(_invite(_ana, PersonRole.viewer));
          expect(invite.exitCode, 0, reason: invite.message);

          final reset = await run(
            const EndAllSessionsCommand(ResetFlags(newServiceSecret: true)),
            keys: _otherKeys,
          );
          expect(reset.exitCode, 0, reason: reset.message);
          expect(reset.message, contains('Ended 2 sessions'));
          for (final s in [first, second]) {
            expect((await bench.sessionRow(s.sessionId)).reason, 'reset');
          }
          expect(
            await rows('SELECT rotation, "checkHmac" FROM access_key_check'),
            [
              [2, _otherKeys.hmac],
            ],
          );
          expect(
            await rows('''
              SELECT "actorRef", "eventCount" FROM access_event
              WHERE kind = 'reset'
            '''),
            [
              ['command', 2],
            ],
          );
        });

        test('with no admin and a pending claim, only the flagged reset '
            'with the new secret changes anything', () async {
          final queue = FakeMailQueue();
          final service = bench.service(queue: queue);
          final token = _tokenPattern
              .firstMatch((await run(const FirstAdminTokenCommand())).message)!
              .group(0)!;
          expect(
            await service.requestClaim(token, _jonas),
            same(const RequestAnswered()),
          );
          final code = queue.mails.single.code;
          Future<List<Object?>> guard() async => (await rows('''
            SELECT rotation, "checkHmac", f."claimId" IS NOT NULL,
              f."tokenDigest" IS NOT NULL
            FROM access_key_check, first_admin f
          ''')).single;
          final before = await guard();

          for (final command in [const FirstAdminTokenCommand(), _reset]) {
            final outcome = await run(command, keys: _otherKeys);
            expect(outcome.exitCode, 1, reason: outcome.message);
            expect(outcome.message, contains('service secret'));
          }
          expect(await guard(), before);
          expect(await count('SELECT count(*) FROM access_event'), 0);

          final flagged = await run(
            const EndAllSessionsCommand(ResetFlags(newServiceSecret: true)),
            keys: _otherKeys,
          );
          expect(flagged.exitCode, 0, reason: flagged.message);
          expect(await guard(), [2, _otherKeys.hmac, false, false]);
          expect(
            await rows('''
              SELECT "actorRef", "eventCount" FROM access_event
              WHERE kind = 'reset'
            '''),
            [
              ['command', 0],
            ],
          );
          // A process with the new secret refuses the old token, and with it
          // the claim's code.
          final renewed = bench.service(queue: queue, keys: _otherKeys);
          expect(
            await renewed.enterClaim(token, _jonas, code),
            isA<EntryTokenRefused>(),
          );
          expect(
            await renewed.requestClaim(token, _jonas),
            isA<RequestTokenRefused>(),
          );
          expect(await count('SELECT count(*) FROM person'), 0);
        });
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['e2e'],
  );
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
