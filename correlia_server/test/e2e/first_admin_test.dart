@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_client/correlia_client.dart';
import 'package:test/test.dart';

import '../support/sign_in_process.dart';
import '../support/test_people.dart';

const _installer = 'installer@example.test';
const _other = 'other@example.test';

void main() {
  test(
    'claim survives restart and cannot repeat',
    () => withSignInProcess((p) async {
      final first = await p.start();
      final token = await TestPeople.installerToken(first);
      final setup = p.client(first).firstAdmin;
      await setup.requestCode(token, _installer);
      final code = p.mail.codesFor(_installer).single;
      final session = (await setup.claim(token, _installer, code)).token;
      final me = await p.client(first, session).me.get();
      expect((me.email, me.role), (_installer, PersonRole.admin));
      // The token is the one secret the log may show.
      expect(first.output, contains(token));
      for (final secret in [wholeCode(code), session]) {
        expect(first.output, isNot(contains(secret)));
      }
      expect(await first.closeStdin(), 0, reason: first.output);

      final second = await p.start();
      expect(second.output, contains('[correlia] Ready to serve'));
      expect(second.output, isNot(contains('setup token')));
      expect((await p.client(second, session).me.get()).id, me.id);

      final again = p.client(second).firstAdmin;
      final sent = p.mail.messages.length;
      Future<void> refused(Future<void> call) =>
          expectLater(call, throwsA(isA<SignInRefusedException>()));
      for (final email in [_installer, _other]) {
        await refused(again.requestCode(token, email));
        await refused(again.claim(token, email, code));
      }
      expect(p.mail.messages, hasLength(sent));

      final later = await p.signIn(second, _installer);
      expect((await p.client(second, later).me.get()).id, me.id);
      final pg = await p.operator.connect();
      final people = await pg.execute('SELECT email, role FROM person');
      expect(people.single.toList(), [_installer, 'admin']);
    }),
  );
}
