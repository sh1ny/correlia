@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/people/code_sign_in.dart';
import 'package:correlia_server/src/people/first_admin.dart';
import 'package:correlia_server/src/people/sign_in_mail.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/sign_in_fixture.dart';

const _first = 'first@example.test';
const _other = 'other@example.test';

void main() {
  withServerpod(
    'first admin',
    (builder, _) {
      late Session session;
      late RecordingMail mail;
      late MovableClock time;

      setUp(() async {
        session = builder.build();
        mail = RecordingMail();
        time = MovableClock();
        initializeSignIn(session.serverpod, mail);
        await session.db.unsafeExecute(
          'TRUNCATE person, first_admin_setup, serverpod_auth_core_user, '
          'serverpod_auth_idp_rate_limited_request_attempt CASCADE',
        );
      });

      final refused = throwsA(isA<SignInRefusedException>());

      Future<void> expectNobody() async {
        expect(await PersonRow.db.count(session), 0);
        for (final table in ['user', 'session']) {
          final rows = await session.db.unsafeQuery(
            'SELECT count(*) FROM serverpod_auth_core_$table',
          );
          expect(rows.single.single, 0, reason: table);
        }
      }

      test(
        'mismatched proof leaves setup open',
        () => time.run(() async {
          final stale = (await FirstAdmin.newToken(session))!;
          final token = (await FirstAdmin.newToken(session))!;
          expect(token, isNot(stale));
          final stored = await FirstAdminSetupRow.db.find(session);
          expect(stored.single.toString(), isNot(contains(token)));

          for (final wrong in ['', 'wrong', stale]) {
            await expectLater(
              FirstAdmin.requestCode(session, wrong, _first),
              refused,
            );
          }
          await expectLater(
            FirstAdmin.requestCode(session, token, 'not an address'),
            throwsA(isA<PeopleException>()),
          );
          // An address is nobody's until the claim, so ordinary sign-in is
          // closed to it.
          await CodeSignIn.requestCode(session, _first);
          expect(mail.sent, isEmpty);

          await FirstAdmin.requestCode(session, token, _other);
          final otherCode = mail.codeFor(_other);
          await FirstAdmin.requestCode(session, token, _first);
          final code = mail.codeFor(_first);
          for (final (what, attempt) in [
            (
              'replaced address',
              () => FirstAdmin.claim(session, token, _other, otherCode),
            ),
            (
              'code of another address',
              () => FirstAdmin.claim(
                session,
                token,
                _first,
                otherCode == code ? wrongCode(code) : otherCode,
              ),
            ),
            (
              'old token',
              () => FirstAdmin.claim(session, stale, _first, code),
            ),
            ('ordinary entry', () => CodeSignIn.signIn(session, _first, code)),
          ]) {
            await expectLater(attempt(), refused, reason: what);
          }
          await expectNobody();

          time.advance(const Duration(minutes: 10, seconds: 1));
          await expectLater(
            FirstAdmin.claim(session, token, _first, code),
            refused,
          );
          await expectNobody();

          // A failed delivery changes nothing and the next request works.
          mail.beforeSend = () async => throw const SignInMailFailure('down');
          await FirstAdmin.requestCode(session, token, _first);
          mail.beforeSend = null;
          await FirstAdmin.requestCode(session, token, _first);

          // A claim that fails at its last step leaves nothing usable behind.
          await session.db.unsafeExecute(
            'ALTER TABLE serverpod_auth_core_session '
            'ADD CONSTRAINT no_sessions CHECK (false) NOT VALID',
          );
          final last = mail.codeFor(_first);
          await expectLater(
            FirstAdmin.claim(session, token, _first, last),
            refused,
          );
          await session.db.unsafeExecute(
            'ALTER TABLE serverpod_auth_core_session '
            'DROP CONSTRAINT no_sessions',
          );
          await expectNobody();

          final success = await FirstAdmin.claim(session, token, _first, last);
          final signedIn = await authenticate(session, success.token);
          final admin = (await PersonRow.db.find(session)).single;
          expect(admin.authUserId, signedIn!.authUserId);
          expect((admin.email, admin.role), (_first, PersonRole.admin));

          expect(await FirstAdmin.newToken(session), isNull);
          await expectLater(
            FirstAdmin.requestCode(session, token, _other),
            refused,
          );
          await expectLater(
            FirstAdmin.requestCode(session, '', _other),
            refused,
          );
        }),
      );

      test('concurrent claims grant one session', () async {
        final token = (await FirstAdmin.newToken(session))!;
        await FirstAdmin.requestCode(session, token, _first);
        final code = mail.codeFor(_first);
        final results = await Future.wait([
          for (var i = 0; i < 2; i++)
            FirstAdmin.claim(
              builder.build(),
              token,
              _first,
              code,
            ).then<Object>((success) => success, onError: (Object e) => e),
        ]);
        expect(results.whereType<AuthSuccess>(), hasLength(1));
        expect(results.whereType<SignInRefusedException>(), hasLength(1));
        expect(await PersonRow.db.count(session), 1);
        final sessions = await session.db.unsafeQuery(
          'SELECT count(*) FROM serverpod_auth_core_session',
        );
        expect(sessions.single.single, 1);
        expect(await FirstAdmin.newToken(session), isNull);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
