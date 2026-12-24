@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/people/people.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:serverpod/serverpod.dart' show NotAuthorizedException;
import 'package:serverpod_auth_idp_server/core.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/sign_in_fixture.dart';

void main() {
  withServerpod(
    'session limits',
    (builder, _) {
      test('idle and absolute boundaries apply independently', () async {
        final session = builder.build();
        initializeSignIn(session.serverpod, RecordingMail());
        final time = MovableClock();
        await time.run(() async {
          final person = await addPerson(session, 'sam@example.test');
          Future<String> issue() async =>
              (await AuthServices.instance.tokenManager.issueToken(
                session,
                authUserId: person.authUserId,
                method: 'email',
                scopes: const {},
              )).token;
          Future<bool> accepted(String token) async =>
              await authenticate(session, token) != null;

          final idle = await issue();
          time.advance(const Duration(hours: 11));
          expect(await accepted(idle), isTrue);
          time.advance(const Duration(hours: 13));
          expect(await accepted(idle), isFalse);

          // The last use is saved at most once a minute.
          final close = await issue();
          time.advance(const Duration(seconds: 30));
          expect(await accepted(close), isTrue);
          time.advance(const Duration(hours: 12, seconds: -29));
          expect(await accepted(close), isFalse);

          final busy = await issue();
          for (var hour = 1; hour < 7 * 24; hour++) {
            time.advance(const Duration(hours: 1));
            expect(await accepted(busy), isTrue, reason: 'hour $hour');
          }
          time.advance(const Duration(hours: 1, seconds: 1));
          expect(await accepted(busy), isFalse);
        });
      });

      test('listening ends with its own session and never renews it', () async {
        final session = builder.build();
        initializeSignIn(session.serverpod, RecordingMail());
        final time = MovableClock();
        await time.run(() async {
          final over = throwsA(isA<NotAuthorizedException>());
          final sam = await addPerson(session, 'live@example.test');

          /// Signs sam in on another device. Gives its token and the check that
          /// a stream opened there makes.
          Future<(String, Future<void> Function())> device() async {
            final token = (await AuthServices.instance.tokenManager.issueToken(
              session,
              authUserId: sam.authUserId,
              method: 'email',
              scopes: const {},
            )).token;
            final caller = (await authenticate(session, token))!;
            final stream = builder.copyWith(
              authentication: AuthenticationOverride.authenticationInfo(
                caller.userIdentifier,
                caller.scopes,
                authId: caller.authId,
              ),
            );
            return (token, () => People.requireLive(stream.build()));
          }

          final (_, quiet) = await device();
          final (token, used) = await device();
          for (var hour = 1; hour < 12; hour++) {
            time.advance(const Duration(hours: 1));
            await quiet();
          }
          await authenticate(session, token);
          time.advance(const Duration(hours: 1, seconds: 1));
          await expectLater(quiet(), over);
          await used();

          for (var hour = 12; hour < 7 * 24 - 1; hour++) {
            time.advance(const Duration(hours: 1));
            await authenticate(session, token);
            await used();
          }
          time.advance(const Duration(hours: 1));
          await expectLater(used(), over);

          final (_, removed) = await device();
          await removed();
          await PersonRow.db.updateRow(session, sam.copyWith(active: false));
          await expectLater(removed(), over);
        });
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
