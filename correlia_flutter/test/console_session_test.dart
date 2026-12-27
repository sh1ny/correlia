import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/console_connection.dart';
import 'package:correlia_flutter/src/console_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:serverpod_auth_core_flutter/serverpod_auth_core_flutter.dart';

import 'console_fakes.dart' show flush;
import 'session_fakes.dart';

void main() {
  const ada = 'ada@example.test';
  late FakeSessionApi api;
  late ConsoleSession session;

  setUp(() {
    api = FakeSessionApi();
    session = ConsoleSession(api);
    addTearDown(session.dispose);
  });

  String? shownEmail() => switch (session.identity) {
    SignedIn(:final person) => person.email,
    _ => null,
  };

  group('old metadata and a rejected cookie cannot confirm entry', () {
    test('old metadata without a session is cleared', () async {
      api.stored = accepted();
      final answer = api.hold('currentPerson');
      final started = session.start();
      await flush();
      expect(session.identity, isA<CheckingIdentity>());
      answer.complete();
      await started;
      expect(session.identity, isA<SignedOut>());
      expect(api.stored, isNull);
    });

    test('the server confirms a person without stored metadata', () async {
      api
        ..who = person(ada, role: PersonRole.incidentOperator)
        ..failures['restore'] = Exception('storage is blocked');
      await session.start();
      expect(shownEmail(), ada);
      expect(api.calls, ['restore', 'currentPerson']);
    });

    test('an unanswered identity read shows nobody', () async {
      api
        ..stored = accepted()
        ..failures['currentPerson'] = lostReply;
      await session.start();
      expect(session.identity, isA<UnknownIdentity>());
    });

    test('a refused cookie is not an entry, and a new one works', () async {
      await session.start();
      expect(await session.signIn(ada, '123456'), CodeEntry.unconfirmed);
      expect(session.identity, isA<UnknownIdentity>());
      expect(api.stored, isNull);

      api.who = person(ada);
      expect(await session.signIn(ada, '654321'), CodeEntry.confirmed);
      expect(shownEmail(), ada);
    });

    test('the older session of another person is not an entry', () async {
      api.who = person('grace@example.test');
      await session.start();
      expect(await session.signIn(ada, '123456'), CodeEntry.unconfirmed);
      expect(shownEmail(), isNull);
      expect(api.stored, isNull);
    });

    test('a claim needs the admin role', () async {
      api.who = person(ada, role: PersonRole.incidentOperator);
      expect(await session.claim('t', ada, '123456'), CodeEntry.unconfirmed);
      expect(shownEmail(), isNull);
      api.who = person(ada, role: PersonRole.admin);
      expect(await session.claim('t', ada, '123456'), CodeEntry.confirmed);
      expect(shownEmail(), ada);
    });

    test('a reply that carries a session secret is not an entry', () async {
      api
        ..who = person(ada)
        ..failures['store'] = StateError('token in the body');
      expect(await session.signIn(ada, '123456'), CodeEntry.unconfirmed);
      expect(shownEmail(), isNull);
    });

    test('a server that is not ready has not refused this console', () async {
      for (final (answer, identity) in [
        ('server_starting', isA<UnknownIdentity>()),
        ('Console access denied', isA<AccessRefused>()),
      ]) {
        api.failures['currentPerson'] = ConsoleAccessDeniedException(
          message: answer,
        );
        await session.check();
        expect(session.identity, identity);
      }
    });

    test('blocked storage does not undo a confirmed entry', () async {
      api
        ..who = person(ada)
        ..failures['store'] = Exception('storage is blocked');
      expect(await session.signIn(ada, '123456'), CodeEntry.confirmed);
      expect(shownEmail(), ada);
    });

    test('letter case and spaces do not change the address', () async {
      api.who = person(ada);
      expect(
        await session.signIn(' Ada@Example.test ', '123456'),
        CodeEntry.confirmed,
      );
    });

    test('every refusal keeps the current person', () async {
      api.who = person(ada);
      await session.start();
      final epoch = session.listEpoch;
      for (final refusal in [
        SignInRefusedException(),
        PeopleException(reason: PeopleRefusal.invalidEmail),
      ]) {
        api.failures['signIn'] = refusal;
        expect(await session.signIn('b@example.test', '1'), CodeEntry.refused);
        expect(shownEmail(), ada);
        expect(session.listEpoch, epoch);
      }
    });

    test('a refusal that also took the old session shows nobody', () async {
      api.who = person(ada);
      await session.start();
      api.failures['signIn'] = SignInRefusedException();
      final reply = api.hold('signIn');
      final entry = session.signIn('b@example.test', '123456');
      api.who = null;
      reply.complete();
      expect(await entry, CodeEntry.refused);
      await flush();
      expect(session.identity, isA<SignedOut>());
      expect(api.stored, isNull);
    });
  });

  group('abandoned or unanswered submissions never replay or redirect', () {
    test('a second submission waits for the first', () async {
      final reply = api.hold('requestCode');
      final first = session.requestCode(ada);
      expect(session.busy, isTrue);
      expect(await session.requestCode(ada), isNull);
      expect(await session.signIn(ada, '123456'), isNull);
      expect(await session.claim('t', ada, '123456'), isNull);
      expect(await session.requestFirstAdminCode('t', ada), isNull);
      reply.complete();
      expect(await first, CodeRequest.acknowledged);
      expect(session.busy, isFalse);
      expect(api.calls, ['requestCode $ada']);
    });

    test('a lost exchange reply shows nobody and is not sent again', () async {
      api.who = person('grace@example.test');
      await session.start();
      api.failures['claim'] = lostReply;
      expect(await session.claim('t', ada, '123456'), CodeEntry.unconfirmed);
      expect(session.identity, isA<UnknownIdentity>());
      expect(api.count('claim'), 1);

      api.who = person(ada, role: PersonRole.admin);
      await session.check();
      expect(shownEmail(), ada);
      expect(api.count('claim'), 1);
    });

    test('an entry finishes after its form is left', () async {
      await session.start();
      final epoch = session.listEpoch;
      final reply = api.hold('signIn');
      final entry = session.signIn(ada, '123456');
      await flush();
      api.who = person(ada);
      reply.complete();
      await entry;
      expect(shownEmail(), ada);
      expect(session.listEpoch, greaterThan(epoch));
    });

    test('an accepted code hides the previous person at once', () async {
      api.who = person('grace@example.test');
      await session.start();
      api.who = person(ada);
      final answer = api.hold('currentPerson');
      final entry = session.signIn(ada, '123456');
      await flush();
      expect(api.count('currentPerson'), 2);
      expect(shownEmail(), isNull);
      answer.complete();
      await entry;
      expect(shownEmail(), ada);
    });

    test('an older identity read cannot replace a new person', () async {
      api.who = person('grace@example.test');
      final old = api.hold('currentPerson');
      final started = session.start();
      await flush();
      api.who = person(ada);
      await session.signIn(ada, '123456');
      old.complete();
      await started;
      expect(shownEmail(), ada);
    });

    test('an older refusal cannot clear a new session', () async {
      final old = api.hold('currentPerson');
      final started = session.start();
      await flush();
      api.who = person(ada);
      await session.signIn(ada, '123456');
      old.complete();
      await started;
      expect(shownEmail(), ada);
      expect(api.stored, isNotNull);
    });

    test('an older identity read cannot undo a sign-out', () async {
      api.who = person(ada);
      final old = api.hold('currentPerson');
      final started = session.start();
      await flush();
      await session.signIn(ada, '123456');
      await session.signOut();
      old.complete();
      await started;
      expect(session.identity, isA<SignedOut>());
    });

    test('a sign-out waits for a running entry and still wins', () async {
      api.who = person(ada);
      await session.start();
      final reply = api.hold('signIn');
      final entry = session.signIn(ada, '123456');
      await flush();
      final out = session.signOut();
      expect(session.identity, isA<SigningOut>());
      expect(session.busy, isTrue);
      expect(api.count('signOutDevice'), 0);
      reply.complete();
      await entry;
      expect(shownEmail(), isNull);
      await out;
      expect(session.identity, isA<SignedOut>());
      expect(api.count('signOutDevice'), 1);
    });

    test('requests tell the page which field to correct', () async {
      Future<CodeRequest?> ask(Object failure) {
        api.failures['requestFirstAdminCode'] = failure;
        return session.requestFirstAdminCode('t', ada);
      }

      expect(await ask(SignInRefusedException()), CodeRequest.tokenRefused);
      expect(
        await ask(PeopleException(reason: PeopleRefusal.invalidEmail)),
        CodeRequest.addressRefused,
      );
      expect(await ask(lostReply), CodeRequest.unanswered);
      expect(session.busy, isFalse);
    });

    test('nothing happens after the console closes', () async {
      final api = FakeSessionApi(who: person(ada));
      final session = ConsoleSession(api);
      final answer = api.hold('currentPerson');
      final started = session.start();
      await flush();
      session.dispose();
      answer.complete();
      await started;
    });
  });

  group('already ended is not an uncertain sign-out', () {
    for (final (failure, identity) in <(Object?, Matcher)>[
      (null, isA<SignedOut>().having((s) => s.confirmed, 'confirmed', true)),
      (
        noSession,
        isA<SignedOut>().having((s) => s.confirmed, 'confirmed', true),
      ),
      (lostReply, isA<SignOutUnconfirmed>()),
      (ServerpodClientForbidden(), isA<SignOutUnconfirmed>()),
      (ServerpodClientInternalServerError(), isA<SignOutUnconfirmed>()),
    ]) {
      test('${failure ?? 'accepted'}', () async {
        api
          ..who = person(ada)
          ..stored = accepted();
        await session.start();
        if (failure != null) api.failures['signOutDevice'] = failure;
        await session.signOut();
        expect(session.identity, identity);
        expect(api.stored, isNull);
        expect(api.count('signOutDevice'), 1);
      });
    }

    test('the browser client sends a refused sign-out once', () async {
      var sent = 0;
      final client =
          Client(
              'http://localhost/',
              httpClientOverride: MockClient((request) async {
                sent++;
                return http.Response('', 401);
              }),
            )
            ..authSessionManager = FlutterAuthSessionManager(
              storage: _NoStorage(),
            );
      await expectLater(
        ServerSessionApi(client).signOutDevice(),
        throwsA(isA<ServerpodClientUnauthorized>()),
      );
      expect(sent, 1);
    });
  });

  group('the lists check their person again', () {
    setUp(() async {
      api
        ..who = person(ada)
        ..stored = accepted();
      await session.start();
    });

    test('a new role keeps the lists and another person does not', () async {
      final epoch = session.listEpoch;
      api.who = person(ada, role: PersonRole.admin);
      await session.recheck();
      expect(
        session.identity,
        isA<SignedIn>().having(
          (s) => s.person.role,
          'role',
          PersonRole.admin,
        ),
      );
      expect(session.listEpoch, epoch);

      api.who = person(
        'grace@example.test',
      ).copyWith(id: const Uuid().v4obj());
      await session.recheck();
      expect(shownEmail(), 'grace@example.test');
      expect(session.listEpoch, greaterThan(epoch));
    });

    test('only the current lists can replace themselves', () async {
      final epoch = session.listEpoch;
      final late = api.hold('currentPerson');
      final replaced = session.replaceLists(epoch);
      expect(session.listEpoch, epoch + 1, reason: 'before any answer');
      await session.replaceLists(epoch);
      expect(session.listEpoch, epoch + 1);
      session.stop(ConsoleStop.refused);
      late.complete();
      await replaced;
      await session.replaceLists(session.listEpoch);
      expect(session.identity, isA<AccessRefused>());
      expect(api.count('currentPerson'), 2);
    });

    test('a late answer cannot undo what ended the session', () async {
      final late = api.hold('currentPerson');
      final recheck = session.recheck();
      session.stop(ConsoleStop.ended);
      late.complete();
      await recheck;
      await flush();
      expect(session.identity, isA<SignedOut>());
      expect(api.stored, isNull);
      expect(api.count('signOutDevice'), 0);
    });
  });

  test(
    'each call reaches its server method with the right arguments',
    () async {
      final sent = <String>[];
      final server = MockClient((request) async {
        sent.add('${request.url.path} ${request.body}');
        final reply = request.url.path == '/me/get' ? person(ada) : accepted();
        return http.Response(SerializationManager.encode(reply), 200);
      });
      final client = Client('http://localhost/', httpClientOverride: server)
        ..authSessionManager = FlutterAuthSessionManager(storage: _NoStorage());
      final api = ServerSessionApi(client);

      await api.currentPerson();
      await api.requestCode(ada);
      await api.signIn(ada, '123456');
      await api.requestFirstAdminCode('token', ada);
      await api.claim('token', ada, '123456');
      await api.signOutDevice();
      expect(sent, [
        '/me/get {}',
        '/codeSignIn/requestCode {"email":"$ada"}',
        '/codeSignIn/signIn {"email":"$ada","code":"123456"}',
        '/firstAdmin/requestCode {"token":"token","email":"$ada"}',
        '/firstAdmin/claim {"token":"token","email":"$ada","code":"123456"}',
        '/serverpod_auth_core.status/signOutDevice {}',
      ]);
    },
  );
}

final class _NoStorage implements ClientAuthSuccessStorage {
  @override
  Future<AuthSuccess?> get() async => null;

  @override
  Future<void> set(AuthSuccess? data) async {}
}
