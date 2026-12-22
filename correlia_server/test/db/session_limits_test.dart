@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/src/people/sign_in_module.dart';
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
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
