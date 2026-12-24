@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';
import 'package:serverpod_auth_idp_server/providers/email.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/sign_in_fixture.dart';

/// What Correlia relies on in the pinned sign-in module.
void main() {
  withServerpod(
    'the sign-in module',
    (builder, _) {
      late Session session;
      late RecordingMail mail;
      late EmailIdp idp;

      setUp(() {
        session = builder.build();
        mail = RecordingMail();
        initializeSignIn(session.serverpod, mail);
        idp = AuthServices.instance.emailIdp;
      });

      Future<UuidValue> request(String email) => session.db.transaction(
        (tx) => idp.startOtpLogin(session, email: email, transaction: tx),
      );

      Future<int> attempts(String source) async {
        final rows = await session.db.unsafeQuery(
          'SELECT count(*) FROM serverpod_auth_idp_rate_limited_request_attempt'
          ' WHERE source = @source',
          parameters: QueryParameters.named({'source': source}),
        );
        return rows.single.single! as int;
      }

      test(
        'sends six digits and refuses an address without admission',
        () async {
          await addPerson(session, 'known@example.test');
          await request('  Known@Example.test ');
          expect(mail.sent.single.address, 'known@example.test');
          expect(mail.sent.single.code, matches(RegExp(r'^[0-9]{6}$')));

          // The module calls the sender for unknown addresses too.
          await expectLater(request('stranger@example.test'), throwsStateError);
          expect(mail.sent, hasLength(1));
          expect(
            await EmailAccountOtpLoginRequest.db.count(
              session,
              where: (t) => t.email.equals('stranger@example.test'),
            ),
            0,
          );
        },
      );

      test('an account created between verify and finish signs in', () async {
        await FirstAdminSetupRow.db.insertRow(
          session,
          FirstAdminSetupRow(
            slot: 0,
            tokenDigest: '',
            pendingEmail: 'first@example.test',
            claimed: false,
          ),
        );
        final id = await request('first@example.test');

        Future<AuthSuccess> claim({bool fail = false}) =>
            session.db.transaction((tx) async {
              final proof = await idp.verifyOtpLoginCode(
                session,
                otpLoginRequestId: id,
                verificationCode: mail.codeFor('first@example.test'),
                transaction: tx,
              );
              expect(proof.accountExists, isFalse);
              final user = await AuthServices.instance.authUsers.create(
                session,
                transaction: tx,
              );
              await idp.admin.createEmailAuthentication(
                session,
                authUserId: user.id,
                email: 'first@example.test',
                password: null,
                transaction: tx,
              );
              final success = await idp.finishOtpLogin(
                session,
                otpLoginToken: proof.token,
                transaction: tx,
              );
              expect(success.authUserId, user.id);
              if (fail) throw _Rollback(success.token);
              return success;
            });

        // Nothing of a failed claim stays, except the counted attempt.
        final counted = await attempts('otp_login_verification');
        final rolledBack = await claim(fail: true).then<String>(
          (_) => fail('the claim must fail'),
          onError: (Object error) => (error as _Rollback).token,
        );
        expect(await authenticate(session, rolledBack), isNull);
        expect(
          await EmailAccount.db.count(
            session,
            where: (t) => t.email.equals('first@example.test'),
          ),
          0,
        );
        expect(await attempts('otp_login_verification'), counted + 1);

        final success = await claim();
        final signedIn = await authenticate(session, success.token);
        expect(signedIn?.authUserId, success.authUserId);
        await expectLater(claim(), throwsA(anything));
      });

      test('wrong entries count although the request rolls back', () async {
        await addPerson(session, 'counted@example.test');
        final id = await request('counted@example.test');
        final before = await attempts('otp_login_verification');
        await expectLater(
          session.db.transaction(
            (tx) => idp.verifyOtpLoginCode(
              session,
              otpLoginRequestId: id,
              verificationCode: wrongCode(mail.codeFor('counted@example.test')),
              transaction: tx,
            ),
          ),
          throwsA(isA<EmailAccountRequestException>()),
        );
        expect(await attempts('otp_login_verification'), before + 1);
      });

      test('revocation joins the transaction and tells open calls', () async {
        final person = await addPerson(session, 'gone@example.test');
        Future<String> issue() async =>
            (await AuthServices.instance.tokenManager.issueToken(
              session,
              authUserId: person.authUserId,
              method: 'email',
              scopes: const {},
            )).token;
        final tokens = [await issue(), await issue()];
        final told = <SerializableModel>[];
        final channel = MessageCentralServerpodChannels.revokedAuthentication(
          person.authUserId.uuid,
        );
        session.messages.addListener(channel, told.add);
        addTearDown(() => session.messages.removeListener(channel, told.add));

        Future<void> revoke({required bool fail}) =>
            session.db.transaction((tx) async {
              await AuthServices.instance.tokenManager.revokeAllTokens(
                session,
                authUserId: person.authUserId,
                transaction: tx,
              );
              if (fail) throw const _Rollback('');
            });

        await expectLater(revoke(fail: true), throwsA(isA<_Rollback>()));
        for (final token in tokens) {
          expect(await authenticate(session, token), isNotNull);
        }
        told.clear();
        await revoke(fail: false);
        for (final token in tokens) {
          expect(await authenticate(session, token), isNull);
        }
        expect(told, isNotEmpty);
      });

      test('only the exact live session is listed as current', () async {
        final time = MovableClock();
        await time.run(() async {
          final manager =
              AuthServices.getTokenManager<ServerSideSessionsTokenManager>();
          final person = await addPerson(session, 'devices@example.test');
          Future<UuidValue> issue() async {
            final token = (await manager.issueToken(
              session,
              authUserId: person.authUserId,
              method: 'email',
              scopes: const {},
            )).token;
            final caller = await authenticate(session, token);
            return caller!.serverSideSessionId;
          }

          final expired = await issue();
          time.advance(const Duration(hours: 13));
          final revoked = await issue();
          await manager.revokeToken(session, tokenId: revoked.uuid);
          final phone = await issue();
          final desk = await issue();

          Future<List<ServerSideSessionInfo>> listed({bool? expired}) =>
              manager.serverSideSessions.listSessions(
                session,
                authUserId: person.authUserId,
                expired: expired,
              );
          Future<Map<UuidValue, DateTime>> lastUses() async => {
            for (final row in await listed()) row.id: row.lastUsed,
          };

          // Past the minute after which a real call would save its use.
          time.advance(const Duration(minutes: 5));
          final uses = await lastUses();
          expect(uses.keys, unorderedEquals([expired, phone, desk]));
          expect(
            (await listed(expired: false)).map((row) => row.id),
            unorderedEquals([phone, desk]),
          );
          expect(await lastUses(), uses);

          await manager.revokeToken(session, tokenId: phone.uuid);
          expect((await listed(expired: false)).single.id, desk);
          time.advance(const Duration(hours: 12));
          expect(await listed(expired: false), isEmpty);
        });
      });

      test('old rows stay until something deletes them', () async {
        final time = MovableClock();
        await time.run(() async {
          await addPerson(session, 'old@example.test');
          final id = await request('old@example.test');
          time.advance(const Duration(days: 30));
          // Expiry is a check, not a clean-up: nothing here ran a sweeper.
          expect(
            await EmailAccountOtpLoginRequest.db.findById(session, id),
            isNotNull,
          );
        });
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}

final class _Rollback implements Exception {
  const _Rollback(this.token);

  final String token;
}
