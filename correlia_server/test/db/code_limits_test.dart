@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/people/code_sign_in.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/sign_in_fixture.dart';

void main() {
  withServerpod(
    'code limits',
    (builder, _) {
      late Session session;
      late RecordingMail mail;
      late MovableClock time;

      setUp(() {
        session = builder.build();
        mail = RecordingMail();
        time = MovableClock();
        initializeSignIn(session.serverpod, mail);
      });

      final refused = throwsA(isA<SignInRefusedException>());
      Future<void> request(String email) =>
          CodeSignIn.requestCode(session, email);
      Future<void> signIn(String email, String code) =>
          CodeSignIn.signIn(session, email, code);

      test(
        'fifth try after two minutes works once',
        () => time.run(() async {
          const sam = 'sam@example.test';
          await addPerson(session, sam);
          await request(sam);
          final code = mail.codeFor(sam);
          time.advance(const Duration(minutes: 2));
          for (var i = 0; i < 4; i++) {
            await expectLater(signIn(sam, wrongCode(code)), refused);
          }
          final success = await CodeSignIn.signIn(session, sam, code);
          expect(await authenticate(session, success.token), isNotNull);
          await expectLater(signIn(sam, code), refused);
        }),
      );

      test(
        'wrong attempts and expiry exhaust proof',
        () => time.run(() async {
          const tries = 'tries@example.test';
          await addPerson(session, tries);
          await request(tries);
          final code = mail.codeFor(tries);
          for (var i = 0; i < 5; i++) {
            await expectLater(signIn(tries, wrongCode(code)), refused);
          }
          await expectLater(signIn(tries, code), refused);

          const slow = 'slow@example.test';
          await addPerson(session, slow);
          await request(slow);
          time.advance(const Duration(minutes: 10, seconds: 1));
          await expectLater(signIn(slow, mail.codeFor(slow)), refused);

          // Just inside the limit the same code would have worked.
          await request(slow);
          time.advance(const Duration(minutes: 9, seconds: 59));
          await signIn(slow, mail.codeFor(slow));

          // A code that arrives after its request gave up is worth nothing.
          const late = 'late@example.test';
          await addPerson(session, late);
          mail.late = true;
          await request(late);
          await expectLater(signIn(late, mail.codeFor(late)), refused);

          // Nor does such a request replace the code before it.
          mail.late = false;
          await request(late);
          final earlier = mail.codeFor(late);
          mail.late = true;
          await request(late);
          expect(mail.sent.where((m) => m.address == late), hasLength(3));
          await signIn(late, earlier);
        }),
      );

      test(
        'address shares budget until success or expiry',
        () => time.run(() async {
          const ann = 'ann@example.test';
          await addPerson(session, ann);
          final other = builder.build();
          for (var i = 0; i < 5; i++) {
            // Two callers and two spellings use one budget.
            await CodeSignIn.requestCode(
              i.isEven ? session : other,
              i.isEven ? ann : ' ANN@Example.test ',
            );
            time.advance(const Duration(minutes: 1));
          }
          expect(mail.sent, hasLength(5));
          await request(ann);
          expect(mail.sent, hasLength(5));

          final codes = [for (final mail in mail.sent) mail.code];
          final replaced = codes.firstWhere((code) => code != codes.last);
          await expectLater(signIn(ann, replaced), refused);
          await signIn(ann, codes.last);
          await request(ann);
          expect(mail.sent, hasLength(6));

          const bob = 'bob@example.test';
          await addPerson(session, bob);
          Future<int> requests(int count) async {
            final before = mail.sent.length;
            for (var i = 0; i < count; i++) {
              await request(bob);
            }
            return mail.sent.length - before;
          }

          expect(await requests(2), 2);
          time.advance(const Duration(minutes: 30));
          expect(await requests(4), 3);
          // The first two are now older than an hour, the other three are not.
          time.advance(const Duration(minutes: 30, seconds: 1));
          expect(await requests(3), 2);
        }),
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
