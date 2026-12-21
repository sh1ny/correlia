import 'dart:convert';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/console_session.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart' show flush, testNow;
import 'session_fakes.dart';

const s = 's_handle_one';
const t = 's_handle_two';

String pendingValue(int writtenAt) => jsonEncode({
  'installation': '0123456789abcdef0123456789abcdef',
  'writtenAt': writtenAt,
});

final class Tab {
  Tab(FakeOrigin origin, this.clock)
    : storage = origin.tab(),
      api = FakeSessionApi() {
    session = ConsoleSession(
      api: api,
      storage: storage,
      clock: clock.call,
      timerFactory: clock.timer,
    );
  }

  final FakeClock clock;
  final FakeTabStorage storage;
  final FakeSessionApi api;
  late final ConsoleSession session;

  ConsoleAccess get access => session.access;

  /// Starts the tab and answers its first whoAmI with [handle].
  Future<void> signedInAs(String handle) async {
    session.start();
    await flush();
    api.answerWho(personWith(handle));
    await flush();
  }
}

/// Fails every open config fetch, as an unreachable server does.
Future<void> failFetches(FakeSessionApi api) async {
  for (final fetch in api.addressFetches) {
    if (!fetch.reply.isCompleted) fetch.reply.completeError(StateError('x'));
  }
  await flush();
}

void main() {
  late FakeOrigin origin;
  late FakeClock clock;

  setUp(() {
    origin = FakeOrigin();
    clock = FakeClock(testNow);
  });

  Tab tab() => Tab(origin, clock);

  group('identity on load', () {
    test('CS1 a browser without a session gets the sign-in page', () async {
      final a = tab()..session.start();
      expect(a.access, isA<AccessChecking>());
      expect(a.api.log, ['whoAmI']);
      a.api.failWho(ServerpodClientUnauthorized());
      await flush();
      expect(a.access, isA<AccessSignedOut>());
      expect(a.session.handle, isNull);
    });

    test('a live session opens the console with its handle', () async {
      final a = tab();
      await a.signedInAs(s);
      expect(a.access, isA<AccessSignedIn>());
      expect(a.session.handle, s);
      expect(a.session.permits(a.session.generation), isTrue);
    });

    test(
      'CS2d a forbidden identity check holds no handle and does not retry',
      () async {
        final a = tab()..session.start();
        a.api.failWho(ServerpodClientForbidden());
        await flush();
        expect(a.access, isA<AccessDenied>());
        expect(a.session.handle, isNull);
        await clock.advance(const Duration(minutes: 5));
        expect(a.api.whoAmICalls, hasLength(1));
        a.session.retryIdentity();
        expect(a.api.whoAmICalls, hasLength(2));
        a.api.failWho(ServerpodClientForbidden());
        await flush();
        a.session.useAnotherAddress();
        expect(a.access, isA<AccessSignedOut>());
        expect(a.api.signOuts, isEmpty);
      },
    );

    test('CS2d a 401 then a forbidden whoAmI drops the older reply', () async {
      final a = tab();
      await a.signedInAs(s);
      final older = a.session.generation;
      a.session.signedOutAnswer(older);
      expect(a.session.current(older), isFalse);
      expect(a.api.whoAmICalls, hasLength(2));
      a.api.failWho(ServerpodClientForbidden());
      await flush();
      expect(a.access, isA<AccessDenied>());
      expect(a.session.current(older), isFalse);
      expect(a.session.permits(older), isFalse);
    });

    test('CS2c a server failure and no answer are not a sign-out', () async {
      final a = tab()..session.start();
      a.api.failWho(ServerpodClientUnknownHttpException('', 500));
      await flush();
      expect(a.access, isA<AccessUnreachable>());
      expect((a.access as AccessUnreachable).offline, isFalse);
      await clock.advance(const Duration(seconds: 1));
      expect(a.api.whoAmICalls, hasLength(2));
      a.api.failWho(ServerpodClientNetworkException('down'));
      await flush();
      expect((a.access as AccessUnreachable).offline, isTrue);
      await clock.advance(const Duration(seconds: 2));
      a.api.answerWho(personWith(s));
      await flush();
      expect(a.access, isA<AccessSignedIn>());
    });
  });

  group('signed-out answers', () {
    test('UI27c a 401 asks whoAmI once and loads the other person', () async {
      final a = tab();
      await a.signedInAs(s);
      final first = a.session.generation;
      a.session.signedOutAnswer(first);
      a.session.signedOutAnswer(first);
      expect(a.api.whoAmICalls, hasLength(2));
      expect(a.api.closedStreams, 1);
      a.api.answerWho(personWith(t, id: 8));
      await flush();
      expect(a.session.handle, t);
      expect(a.session.generation, isNot(first));
    });

    test('UI27b the one whoAmI answers signed out', () async {
      final a = tab();
      await a.signedInAs(s);
      a.session.signedOutAnswer(a.session.generation);
      a.api.failWho(ServerpodClientUnauthorized());
      await flush();
      expect(a.access, isA<AccessSignedOut>());
      expect((a.access as AccessSignedOut).notice, isNull);
    });
  });

  group('sign-out', () {
    test(
      'CS8 the key is written before the send and removed by its answer',
      () async {
        final a = tab();
        await a.signedInAs(s);
        // What storage holds as the request enters the API.
        final atSend = <String?>[];
        a.api.onSignOut = (handle) => atSend
          ..add(origin.values[pendingSignOutKey(handle)])
          ..add(origin.values[sessionStorageKey]);
        a.api.log.clear();
        a.session.signOut();
        expect(atSend, hasLength(2));
        expect(atSend.first, isNotNull, reason: 'the key is written first');
        expect(
          jsonDecode(atSend.first!),
          containsPair('installation', '0123456789abcdef0123456789abcdef'),
        );
        expect(atSend.last, '', reason: 'the session key is emptied first');
        expect(a.api.signOuts.single.handle, s);
        expect(a.access, isA<AccessSignedOut>());
        expect(origin.values[sessionStorageKey], '');
        a.api.signOuts.single.reply.complete(SignOutOutcome.signedOut);
        await flush();
        expect(origin.values.containsKey(pendingSignOutKey(s)), isFalse);
        // Leaving the stopped state asks whoAmI once.
        expect(a.api.openWho, 1);
        a.api.failWho(ServerpodClientUnauthorized());
        await flush();
        expect((a.access as AccessSignedOut).notice, isNull);
      },
    );

    test('CS9 an offline sign-out says it is not confirmed and retries '
        'after 10, 20 and 40 seconds', () async {
      final a = tab();
      await a.signedInAs(s);
      a.session.signOut();
      a.api.signOuts.last.reply.completeError(
        ServerpodClientNetworkException('down'),
      );
      await flush();
      expect(
        (a.access as AccessSignedOut).notice,
        SessionNotice.notConfirmed,
      );
      final sendTimes = <Duration>[Duration.zero];
      var elapsed = Duration.zero;
      for (var step = 0; step < 70; step++) {
        final before = a.api.signOuts.length;
        await clock.advance(const Duration(seconds: 1));
        elapsed += const Duration(seconds: 1);
        await failFetches(a.api);
        if (a.api.signOuts.length > before) {
          sendTimes.add(elapsed);
          a.api.signOuts.last.reply.completeError(
            ServerpodClientNetworkException('down'),
          );
          await flush();
          await failFetches(a.api);
        }
      }
      expect(sendTimes, const [
        Duration.zero,
        Duration(seconds: 10),
        Duration(seconds: 30),
        Duration(seconds: 70),
      ]);
      expect(origin.values.containsKey(pendingSignOutKey(s)), isTrue);
    });

    test('CS9l refused storage still sends and keeps S in memory', () async {
      final a = tab();
      await a.signedInAs(s);
      origin.refuseWrites = true;
      a.session.signOut();
      expect(a.api.signOuts.single.handle, s);
      expect(
        (a.access as AccessSignedOut).notice,
        SessionNotice.cannotRemember,
      );
      a.api.signOuts.single.reply.completeError(
        ServerpodClientNetworkException('down'),
      );
      await flush();
      expect(
        (a.access as AccessSignedOut).notice,
        SessionNotice.cannotRemember,
      );
      a.api.addressFetches.single.reply.complete();
      await clock.advance(const Duration(seconds: 10));
      expect(a.api.signOuts, hasLength(2));
      a.api.signOuts.last.reply.complete(SignOutOutcome.signedOut);
      await flush();
      expect((a.access as AccessSignedOut).notice, isNull);
    });

    test(
      'CS9b session_changed settles S and says it may still be open',
      () async {
        origin.values[pendingSignOutKey(s)] = pendingValue(1);
        final a = tab()..session.start();
        a.api.signOuts.single.reply.complete(SignOutOutcome.sessionChanged);
        await flush();
        expect(origin.values.containsKey(pendingSignOutKey(s)), isFalse);
        // The first whoAmI of the load returns the other person.
        a.api.answerWho(personWith(t, id: 8));
        await flush();
        expect(a.session.handle, t);
      },
    );

    test('CS9 a reload sends the remembered sign-out and a whoAmI for S '
        'counts as signed out', () async {
      origin.values[pendingSignOutKey(s)] = pendingValue(1);
      final a = tab()..session.start();
      expect(a.api.log.first, 'signOut:$s');
      a.api.answerWho(personWith(s));
      await flush();
      expect(a.access, isA<AccessSignedOut>());
      expect((a.access as AccessSignedOut).stoppedFor, s);
      expect(a.session.permits(a.session.generation), isFalse);
      a.api.signOuts.single.reply.complete(SignOutOutcome.signedOut);
      await flush();
      a.api.failWho(ServerpodClientUnauthorized());
      await flush();
      expect(a.access, isA<AccessSignedOut>());
      expect((a.access as AccessSignedOut).notice, isNull);
    });

    test('CS9d notSignedIn removes the key without a note', () async {
      origin.values[pendingSignOutKey(s)] = pendingValue(1);
      final a = tab()..session.start();
      a.api.signOuts.single.reply.complete(SignOutOutcome.notSignedIn);
      await flush();
      expect(origin.values, isNot(contains(pendingSignOutKey(s))));
    });

    test(
      'otherInstallation keeps the key and checks the address first',
      () async {
        origin.values[pendingSignOutKey(s)] = pendingValue(1);
        final a = tab()..session.start();
        a.api.signOuts.single.reply.complete(SignOutOutcome.otherInstallation);
        await flush();
        expect(origin.values, contains(pendingSignOutKey(s)));
        expect(a.api.log, contains('refreshAddress'));
        // The fetch is aborted after 5 seconds.
        await clock.advance(const Duration(seconds: 5));
        expect(a.api.addressFetches.single.reply.isCompleted, isFalse);
        // Before the next send the address is fetched again.
        await clock.advance(const Duration(seconds: 5));
        expect(a.api.addressFetches, hasLength(2));
        expect(a.api.signOuts, hasLength(1));
        a.api.addressFetches.last.reply.complete();
        await flush();
        expect(a.api.signOuts, hasLength(2));
      },
    );
  });

  group('SI19k a page load whose pending sign-out is unconfirmed', () {
    for (final whoFirst in [true, false]) {
      test(
        'shows the sign-in page with the note '
        '(${whoFirst ? 'whoAmI' : 'sign-out'} answered first)',
        () async {
          origin.values[pendingSignOutKey(s)] = pendingValue(1);
          final a = tab()..session.start();
          Future<void> who() async {
            a.api.failWho(ServerpodClientUnauthorized());
            await flush();
          }

          Future<void> other() async {
            a.api.signOuts.single.reply.complete(
              SignOutOutcome.otherInstallation,
            );
            await flush();
          }

          if (whoFirst) {
            await who();
            await other();
          } else {
            await other();
            await who();
          }
          expect(origin.values, contains(pendingSignOutKey(s)));
          expect(
            a.access,
            isA<AccessSignedOut>().having(
              (access) => access.notice,
              'notice',
              SessionNotice.notConfirmed,
            ),
          );

          // Its own installation settles it later: the note goes.
          await clock.advance(const Duration(seconds: 10));
          a.api.addressFetches.last.reply.complete();
          await flush();
          expect(a.api.signOuts, hasLength(2));
          a.api.signOuts.last.reply.complete(SignOutOutcome.signedOut);
          await flush();
          expect(origin.values, isNot(contains(pendingSignOutKey(s))));
          expect(
            a.access,
            isA<AccessSignedOut>().having(
              (access) => access.notice,
              'notice',
              isNull,
            ),
          );
        },
      );
    }
  });

  group('rounds', () {
    test('CS9p at most 2 sends in flight, in writtenAt order', () async {
      final writes = {'h6': 6, 'h1': 1, 'h4': 4, 'h2': 2, 'h5': 5, 'h3': 3};
      writes.forEach(
        (handle, at) =>
            origin.values[pendingSignOutKey(handle)] = pendingValue(at),
      );
      final a = tab()..session.start();
      expect(a.api.openSignOuts.map((c) => c.handle), ['h1', 'h2']);
      a.api.signOuts[0].reply.complete(SignOutOutcome.signedOut);
      await flush();
      expect(a.api.openSignOuts.map((c) => c.handle), ['h2', 'h3']);
      a.api.signOuts[1].reply.complete(SignOutOutcome.notSignedIn);
      await flush();
      a.api.signOuts[2].reply.complete(SignOutOutcome.sessionChanged);
      await flush();
      a.api.signOuts[3].reply.completeError(
        ServerpodClientUnknownHttpException('', 503),
      );
      await flush();
      a.api.signOuts[4].reply.completeError(
        ServerpodClientUnknownHttpException('', 503),
      );
      await flush();
      expect(a.api.openSignOuts.map((c) => c.handle), ['h6']);
      await clock.advance(const Duration(seconds: 15));
      expect(a.api.signOuts[5].aborted, isTrue);
      expect(a.api.signOuts.map((c) => c.handle), [
        'h1',
        'h2',
        'h3',
        'h4',
        'h5',
        'h6',
      ]);
      expect(
        origin.values.keys.where((k) => k.startsWith('pendingSignOut:')),
        unorderedEquals([
          pendingSignOutKey('h4'),
          pendingSignOutKey('h5'),
          pendingSignOutKey('h6'),
        ]),
      );
      // A late answer to the aborted send changes no key.
      a.api.signOuts[5].reply.complete(SignOutOutcome.signedOut);
      await flush();
      expect(origin.values, contains(pendingSignOutKey('h6')));
    });

    test('CS9r a key written mid-round joins its tail; a failed key waits for '
        'a later round', () async {
      for (var i = 1; i <= 3; i++) {
        origin.values[pendingSignOutKey('e$i')] = pendingValue(i);
      }
      final a = tab();
      await a.signedInAs(s);
      expect(a.session.rounds, [
        ['e1', 'e2', 'e3'],
      ]);
      a.session.signOut();
      expect(a.session.rounds, [
        ['e1', 'e2', 'e3', s],
      ]);
      // e1 fails at once; it does not come back in this round.
      a.api.signOuts[0].reply.completeError(
        ServerpodClientNetworkException('down'),
      );
      await flush();
      expect(a.api.openSignOuts.map((c) => c.handle), ['e2', 'e3']);
      await clock.advance(const Duration(seconds: 15));
      expect(a.api.openSignOuts.map((c) => c.handle), [s]);
      a.api.openSignOuts.single.reply.complete(SignOutOutcome.signedOut);
      await flush();
      expect(origin.values, isNot(contains(pendingSignOutKey(s))));
      // e1 failed first, so it is the only key eligible when round 1 ends.
      expect(a.session.rounds, [
        ['e1', 'e2', 'e3', s],
        ['e1'],
      ]);
    });
  });

  group('CS9r every key gets its turn', () {
    final ended = [for (var i = 1; i <= 12; i++) 'e$i'];

    void rememberEnded() {
      for (final (i, handle) in ended.indexed) {
        origin.values[pendingSignOutKey(handle)] = pendingValue(i + 1);
      }
    }

    List<String> sent(Tab a) => [for (final c in a.api.signOuts) c.handle];

    /// The sends of each finished round, cut from the send log by the
    /// scheduler's own round record.
    void eachRoundSendsItsMembersOnce(Tab a) {
      final sends = sent(a);
      var offset = 0;
      for (final round in a.session.rounds) {
        if (offset + round.length > sends.length) break;
        expect(
          sends.sublist(offset, offset + round.length),
          unorderedEquals(round),
          reason: 'round ${a.session.rounds.indexOf(round) + 1}',
        );
        offset += round.length;
      }
    }

    /// Runs the clock, answering S's sends at once and letting every other
    /// send stall until its 15-second abort.
    Future<void> drive(Tab a, bool Function() until) async {
      for (var step = 0; !until(); step++) {
        expect(step, lessThan(3000), reason: 'sends stopped');
        expect(a.api.openSignOuts.length, lessThanOrEqualTo(2));
        for (final call in a.api.openSignOuts.toList()) {
          if (call.handle == s) call.reply.complete(SignOutOutcome.signedOut);
        }
        for (final fetch in a.api.addressFetches) {
          if (!fetch.reply.isCompleted) fetch.reply.complete();
        }
        await flush();
        await clock.advance(const Duration(seconds: 1));
      }
    }

    int selectedBefore(Tab a, int round) =>
        a.session.rounds.take(round).fold(0, (n, r) => n + r.length);

    test('a reload during the third round', () async {
      rememberEnded();
      origin.values[pendingSignOutKey(s)] = pendingValue(100);
      final a = tab();
      await a.signedInAs(s);
      expect(a.session.rounds.first, [...ended, s]);
      expect(sent(a).take(2), ['e1', 'e2']);
      await drive(
        a,
        () =>
            a.session.rounds.length == 3 &&
            a.api.signOuts.length > selectedBefore(a, 2) &&
            a.api.signOuts.length < selectedBefore(a, 3),
      );
      expect(sent(a).take(13), [...ended, s]);
      expect(origin.values, isNot(contains(pendingSignOutKey(s))));
      expect(sent(a).skip(13), isNot(contains(s)));
      eachRoundSendsItsMembersOnce(a);
      for (final round in a.session.rounds.skip(1)) {
        expect(ended, containsAll(round));
      }

      a.session.dispose();
      final b = tab()..session.start();
      b.api.failWho(ServerpodClientUnauthorized());
      await flush();
      expect(b.session.rounds.first, ended);
      expect(sent(b).take(2), ['e1', 'e2']);
      await drive(b, () => b.session.rounds.length >= 4);
      expect(sent(b).take(12), ended);
      eachRoundSendsItsMembersOnce(b);
      expect(
        ended.every((h) => origin.values.containsKey(pendingSignOutKey(h))),
        isTrue,
      );
    });

    test('S written while the third round is held after selection', () async {
      rememberEnded();
      final a = tab();
      await a.signedInAs(s);
      await drive(
        a,
        () =>
            a.session.rounds.length == 3 &&
            a.api.openSignOuts.isNotEmpty &&
            a.api.signOuts.length < selectedBefore(a, 3),
      );
      final third = List.of(a.session.rounds[2]);
      a.session.signOut();
      expect(a.session.rounds[2], [...third, s]);
      await drive(a, () => sent(a).contains(s));
      // S goes after every key the third round selected, and before the
      // next round starts.
      expect(a.session.rounds, hasLength(3));
      final sends = sent(a);
      expect(sends.indexOf(s), selectedBefore(a, 3) - 1);
      expect(
        sends.sublist(selectedBefore(a, 2), sends.length - 1),
        unorderedEquals(third),
      );
      a.api.openSignOuts
          .singleWhere((c) => c.handle == s)
          .reply
          .complete(
            SignOutOutcome.signedOut,
          );
      await flush();
      expect(origin.values, isNot(contains(pendingSignOutKey(s))));
      eachRoundSendsItsMembersOnce(a);
    });

    test('a reload after S is written and before it is sent', () async {
      rememberEnded();
      final a = tab();
      await a.signedInAs(s);
      expect(a.api.openSignOuts.map((c) => c.handle), ['e1', 'e2']);
      a.session.signOut();
      expect(a.session.rounds.single.last, s);
      expect(sent(a), isNot(contains(s)));

      a.session.dispose();
      final b = tab()..session.start();
      expect(b.session.rounds.first, [...ended, s]);
      await drive(b, () => sent(b).contains(s));
      expect(sent(b), [...ended, s]);
      b.api.openSignOuts
          .singleWhere((c) => c.handle == s)
          .reply
          .complete(
            SignOutOutcome.signedOut,
          );
      await flush();
      expect(origin.values, isNot(contains(pendingSignOutKey(s))));
    });
  });

  group('other tabs', () {
    test(
      'CS9e another tab signs out: the key stops this tab without whoAmI',
      () async {
        final a = tab();
        final b = tab();
        await a.signedInAs(s);
        await b.signedInAs(s);
        final generation = b.session.generation;
        a.session.signOut();
        expect(b.access, isA<AccessSignedOut>());
        expect(
          (b.access as AccessSignedOut).notice,
          SessionNotice.notConfirmed,
        );
        expect(b.session.current(generation), isFalse);
        b.session.signedOutAnswer(generation);
        expect(b.api.whoAmICalls, hasLength(1));
        expect(b.api.signOuts, isEmpty);
      },
    );

    test(
      'CS9m a tab that missed the event stops at its next request',
      () async {
        final a = tab();
        final b = tab();
        await a.signedInAs(s);
        await b.signedInAs(s);
        b.storage.dropEvents = true;
        a.session.signOut();
        expect(b.access, isA<AccessSignedIn>());
        expect(b.session.permits(b.session.generation), isFalse);
        expect(b.access, isA<AccessSignedOut>());
        expect(b.api.signOuts, isEmpty);
      },
    );

    test('CS9m the 2-second check stops a tab that missed the event', () async {
      final a = tab();
      final b = tab();
      await a.signedInAs(s);
      await b.signedInAs(s);
      b.storage.dropEvents = true;
      a.session.signOut();
      await clock.advance(const Duration(seconds: 2));
      expect(b.access, isA<AccessSignedOut>());
      expect(b.api.whoAmICalls, hasLength(1));
    });

    test('CS9m resume stops a hidden tab', () async {
      final a = tab();
      final b = tab();
      await a.signedInAs(s);
      await b.signedInAs(s);
      b.storage.dropEvents = true;
      a.session.signOut();
      b.session.resumed();
      expect(b.access, isA<AccessSignedOut>());
    });

    test('CS9i a stopped tab follows the session key to T once', () async {
      final a = tab();
      final b = tab();
      await a.signedInAs(s);
      await b.signedInAs(s);
      a.session.signOut();
      final c = tab();
      c.session.start();
      await flush();
      c.api.failWho(ServerpodClientUnauthorized());
      await flush();
      c.session.entered(personWith(t, id: 8));
      expect(b.api.openWho, 1);
      b.api.answerWho(personWith(t, id: 8));
      await flush();
      expect(b.session.handle, t);
      expect(b.api.signOuts, isEmpty);
    });

    test(
      'CS9i the poll finds T within 2 seconds when events are dropped',
      () async {
        final a = tab();
        final b = tab();
        await a.signedInAs(s);
        await b.signedInAs(s);
        a.session.signOut();
        b.storage.dropEvents = true;
        origin.values[sessionStorageKey] = t;
        await clock.advance(const Duration(seconds: 2));
        expect(b.api.openWho, 1);
        await clock.advance(const Duration(seconds: 4));
        expect(b.api.openWho, 1);
      },
    );

    test('CS9i a tab with typed text stays on its step', () async {
      final a = tab();
      final b = tab();
      await a.signedInAs(s);
      await b.signedInAs(s);
      a.session.signOut();
      b.session.typing = true;
      origin.values[sessionStorageKey] = t;
      await clock.advance(const Duration(seconds: 4));
      expect(b.api.openWho, 0);
    });

    test('CS9i text typed before signing in does not hold the next blank '
        'form', () async {
      final a = tab();
      final b = tab();
      // B's form reported typing, then B signed in, so the form went away
      // without reporting that it was empty.
      b.session.typing = true;
      await a.signedInAs(s);
      await b.signedInAs(s);
      a.session.signOut();
      origin.values[sessionStorageKey] = t;
      await clock.advance(const Duration(seconds: 4));
      expect(b.api.openWho, 1);
    });

    test('CS9e a tab that followed T sees the next sign-out even when the '
        'pending key is gone', () async {
      final a = tab();
      final b = tab();
      await a.signedInAs(s);
      await b.signedInAs(s);
      // B signs out S itself: the session key it last wrote is empty.
      b.session.signOut();
      a.session.entered(personWith(t, id: 8));
      a.api.answerWho(personWith(t, id: 8));
      expect(b.api.openWho, 1);
      b.api.answerWho(personWith(t, id: 8));
      await flush();
      expect(a.session.handle, t);
      expect(b.session.handle, t);
      // A signs out T while B misses the events; the reply settles first.
      b.storage.dropEvents = true;
      a.session.signOut();
      a.api.signOuts.last.reply.complete(SignOutOutcome.signedOut);
      await flush();
      expect(origin.values, isNot(contains(pendingSignOutKey(t))));
      expect(origin.values[sessionStorageKey], '');
      final asked = b.api.whoAmICalls.length;
      b.storage.deliver(sessionStorageKey);
      expect(b.access, isA<AccessChecking>());
      expect(b.api.whoAmICalls, hasLength(asked + 1));
    });

    for (final ending in ['answer', 'failure']) {
      test('CS9i typing that starts while the follow check is out keeps the '
          'form ($ending)', () async {
        final a = tab();
        final b = tab();
        await a.signedInAs(s);
        await b.signedInAs(s);
        a.session.signOut();
        origin.values[sessionStorageKey] = t;
        b.storage.deliver(sessionStorageKey);
        expect(b.api.openWho, 1);
        b.session.typing = true;
        if (ending == 'answer') {
          b.api.answerWho(personWith(t, id: 8));
        } else {
          b.api.failWho(ServerpodClientUnknownHttpException('', 503));
        }
        await flush();
        expect(b.access, isA<AccessSignedOut>());
        expect(b.session.handle, isNull);
        await clock.advance(const Duration(seconds: 60));
        expect(b.access, isA<AccessSignedOut>());
        expect(b.api.openWho, 0);
      });
    }

    test('CS9c another tab signs in as T: this tab loads T', () async {
      final a = tab();
      final b = tab();
      await a.signedInAs(s);
      await b.signedInAs(s);
      final old = a.session.generation;
      b.session.entered(personWith(t, id: 8));
      expect(a.access, isA<AccessChecking>());
      expect(a.session.current(old), isFalse);
      a.api.answerWho(personWith(t, id: 8));
      await flush();
      expect(a.session.handle, t);
    });
  });

  group('storage and keys', () {
    test('CS9p a round that storage interrupted resumes once storage '
        'is readable again', () async {
      origin.values[pendingSignOutKey(t)] = pendingValue(1);
      final a = tab()..session.start();
      expect(a.api.signOuts.single.handle, t);
      origin.blocked = true;
      a.api.answerWho(personWith(s));
      await flush();
      expect(
        (a.access as AccessSignedOut).notice,
        SessionNotice.storageBlocked,
      );
      a.api.signOuts.single.reply.complete(SignOutOutcome.otherInstallation);
      await flush();
      await failFetches(a.api);
      origin.blocked = false;
      a.session.entered(personWith(s));
      await clock.advance(const Duration(seconds: 10));
      await failFetches(a.api);
      expect(a.api.signOuts.where((call) => call.handle == t), hasLength(2));
    });

    test('CS9o storage that cannot be read stops the tab', () async {
      final a = tab();
      await a.signedInAs(s);
      origin.blocked = true;
      expect(a.session.permits(a.session.generation), isFalse);
      expect(
        (a.access as AccessSignedOut).notice,
        SessionNotice.storageBlocked,
      );
      expect(a.api.signOuts, isEmpty);
    });

    test('CS9o storage blocked from the page load reads nothing', () async {
      origin.blocked = true;
      final a = tab()..session.start();
      expect(
        (a.access as AccessSignedOut).notice,
        SessionNotice.storageBlocked,
      );
      expect(a.api.whoAmICalls, isEmpty);
      expect(a.api.signOuts, isEmpty);
    });

    test(
      'CS9o an entry while storage is blocked keeps the explanation',
      () async {
        origin.blocked = true;
        final a = tab()..session.start();
        a.session.entered(personWith(s));
        await flush();
        expect(
          (a.access as AccessSignedOut).notice,
          SessionNotice.storageBlocked,
        );
        expect(a.api.whoAmICalls, isEmpty);
      },
    );

    test(
      'CS9o an entry once storage is allowed again opens the console',
      () async {
        origin.values[pendingSignOutKey(t)] = pendingValue(1);
        origin.blocked = true;
        final a = tab()..session.start();
        origin.blocked = false;
        a.session.entered(personWith(s));
        // The page load's pending keys are read and sent now.
        expect(a.api.signOuts.single.handle, t);
        expect(a.access, isA<AccessChecking>());
        a.api.answerWho(personWith(s));
        await flush();
        expect(a.session.handle, s);
      },
    );

    test(
      'a damaged key is never sent until whoAmI returns its handle',
      () async {
        origin.values[pendingSignOutKey(s)] = '{"installation":"zz"}';
        final a = tab()..session.start();
        expect(a.api.signOuts, isEmpty);
        a.api.answerWho(personWith(s));
        await flush();
        expect(a.access, isA<AccessSignedOut>());
        final repaired =
            jsonDecode(origin.values[pendingSignOutKey(s)]!) as Map;
        expect(repaired['installation'], '0123456789abcdef0123456789abcdef');
        expect(a.api.signOuts.single.handle, s);
      },
    );
  });

  group('replies that cross a sign-out', () {
    test(
      'CS9q a whoAmI read before the sign-out committed is asked again',
      () async {
        origin.values[pendingSignOutKey(s)] = pendingValue(1);
        final a = tab()..session.start();
        expect(a.api.signOuts.single.handle, s);
        expect(a.api.openWho, 1);
        // The sign-out commits and settles first; the whoAmI that read S
        // before the commit answers after it.
        a.api.signOuts.single.reply.complete(SignOutOutcome.signedOut);
        await flush();
        expect(origin.values.containsKey(pendingSignOutKey(s)), isFalse);
        a.api.answerWho(personWith(s));
        await flush();
        expect(a.access, isNot(isA<AccessSignedIn>()));
        expect(a.api.openWho, 1);
        a.api.failWho(ServerpodClientUnauthorized());
        await flush();
        expect(a.access, isA<AccessSignedOut>());
        expect(a.session.handle, isNull);
      },
    );

    test('CS7d a recovered entry tells the other tabs', () async {
      final a = tab();
      final b = tab();
      await a.signedInAs(s);
      b.session.start();
      await flush();
      b.api.failWho(ServerpodClientUnauthorized());
      await flush();
      final confirmed = b.session.confirmEntry();
      await flush();
      b.api.answerWho(personWith(t));
      expect(await confirmed, isTrue);
      expect(origin.values[sessionStorageKey], t);
      // A follows through the storage event, not a later 401.
      expect(a.access, isA<AccessChecking>());
      expect(a.api.openWho, 1);
      a.api.answerWho(personWith(t));
      await flush();
      expect(a.session.handle, t);
    });

    test('D21 a clearing reply after another sign-in is announced', () async {
      final a = tab();
      final b = tab();
      await a.signedInAs(s);
      await b.signedInAs(s);
      a.session.signOut();
      // B signs in as T before A's sign-out reply arrives.
      b.session.entered(personWith(t));
      await flush();
      b.api.answerWho(personWith(t));
      await flush();
      expect(b.session.handle, t);
      final asked = b.api.whoAmICalls.length;
      // A's reply clears the browser's cookie, T's included.
      a.api.signOuts.single.reply.complete(SignOutOutcome.signedOut);
      await flush();
      expect(origin.values[sessionStorageKey], '');
      expect(b.access, isA<AccessChecking>());
      expect(b.api.whoAmICalls, hasLength(asked + 1));
      b.api.failWho(ServerpodClientUnauthorized());
      await flush();
      expect(b.access, isA<AccessSignedOut>());
    });

    test(
      'D21 a session_changed reply clears nothing and announces nothing',
      () async {
        final a = tab();
        final b = tab();
        await a.signedInAs(s);
        await b.signedInAs(s);
        a.session.signOut();
        b.session.entered(personWith(t));
        await flush();
        b.api.answerWho(personWith(t));
        await flush();
        final asked = b.api.whoAmICalls.length;
        a.api.signOuts.single.reply.complete(SignOutOutcome.sessionChanged);
        await flush();
        expect(origin.values[sessionStorageKey], t);
        expect(b.session.handle, t);
        expect(b.api.whoAmICalls, hasLength(asked));
      },
    );

    test(
      'a signing-out tab that signed in again rechecks after the clearing reply',
      () async {
        final a = tab();
        await a.signedInAs(s);
        a.session.signOut();
        a.session.entered(personWith(t));
        await flush();
        a.api.answerWho(personWith(t));
        await flush();
        expect(a.session.handle, t);
        final asked = a.api.whoAmICalls.length;
        a.api.signOuts.single.reply.complete(SignOutOutcome.signedOut);
        await flush();
        expect(a.api.whoAmICalls, hasLength(asked + 1));
        expect(a.access, isA<AccessChecking>());
      },
    );
  });

  group('a remembered sign-out settles while another session shows', () {
    for (final outcome in [
      SignOutOutcome.notSignedIn,
      SignOutOutcome.sessionChanged,
    ]) {
      test('D21 ${outcome.name} asks who is signed in', () async {
        origin.values[pendingSignOutKey(s)] = pendingValue(1);
        final a = tab()..session.start();
        a.api.answerWho(personWith(t, id: 8));
        await flush();
        expect(a.session.handle, t);
        final old = a.session.generation;
        final closed = a.api.closedStreams;
        a.api.signOuts.single.reply.complete(outcome);
        await flush();
        expect(a.access, isA<AccessChecking>());
        expect(a.session.current(old), isFalse);
        expect(a.api.closedStreams, closed + 1);
        expect(a.api.openWho, 1);
        a.api.answerWho(personWith(t, id: 8));
        await flush();
        expect(a.session.handle, t);
        expect(
          (a.access as AccessSignedIn).notice,
          outcome == SignOutOutcome.sessionChanged
              ? SessionNotice.mayStillBeOpen
              : null,
        );
      });
    }
  });

  group('a server that is starting', () {
    test('CS9k S still live resumes the lists after whoAmI', () async {
      final a = tab();
      await a.signedInAs(s);
      var resumed = 0;
      a.session.onResumeLists = () => resumed++;
      final generation = a.session.generation;
      a.session.startingAnswer(generation);
      expect(a.session.permits(generation), isFalse);
      await clock.advance(const Duration(seconds: 9));
      expect(a.api.whoAmICalls, hasLength(1));
      await clock.advance(const Duration(seconds: 1));
      a.api.failWho(ServerpodClientUnknownHttpException('', 503));
      await flush();
      await clock.advance(const Duration(seconds: 19));
      expect(a.api.whoAmICalls, hasLength(2));
      await clock.advance(const Duration(seconds: 1));
      a.api.answerWho(personWith(s));
      await flush();
      expect(resumed, 1);
      expect(a.session.generation, generation);
      expect(a.session.permits(generation), isTrue);
    });

    test(
      'CS9k the lists are held and no reply counts while uncertain',
      () async {
        final a = tab();
        await a.signedInAs(s);
        var held = 0;
        a.session.onHoldLists = () => held++;
        final generation = a.session.generation;
        a.session.startingAnswer(generation);
        expect(held, 1);
        expect(a.session.current(generation), isFalse);
        a.session.startingAnswer(generation);
        expect(held, 1);
      },
    );

    test('CS9k S ended shows sign-in; T loads T', () async {
      final a = tab();
      await a.signedInAs(s);
      a.session.startingAnswer(a.session.generation);
      await clock.advance(const Duration(seconds: 10));
      a.api.answerWho(personWith(t, id: 8));
      await flush();
      expect(a.session.handle, t);
      a.session.startingAnswer(a.session.generation);
      await clock.advance(const Duration(seconds: 10));
      a.api.failWho(ServerpodClientUnauthorized());
      await flush();
      expect(a.access, isA<AccessSignedOut>());
    });
  });

  group('following the session key', () {
    test('CS9e a tab admitted while the key changed follows the next '
        'sign-out', () async {
      // The key is empty: an earlier session of this browser ended.
      origin.values[sessionStorageKey] = '';
      final a = tab()..session.start();
      await flush();
      // Another tab signs in as T while this tab's whoAmI is out.
      final b = tab();
      b.session.entered(personWith(t, id: 8));
      await flush();
      b.api.answerWho(personWith(t, id: 8));
      await flush();
      a.api.answerWho(personWith(t, id: 8));
      await flush();
      expect(a.session.handle, t);

      // T signs out in the other tab, and its sign-out settles before this
      // tab hears of either key.
      a.storage.dropEvents = true;
      b.session.signOut();
      b.api.signOuts.single.reply.complete(SignOutOutcome.signedOut);
      await flush();
      expect(origin.values.containsKey(pendingSignOutKey(t)), isFalse);
      expect(origin.values[sessionStorageKey], '');
      a.storage.dropEvents = false;
      final asked = a.api.whoAmICalls.length;
      a.storage.deliver(sessionStorageKey);
      await flush();
      expect(a.session.handle, isNull);
      expect(a.access, isA<AccessChecking>());
      expect(a.api.whoAmICalls, hasLength(asked + 1));
    });

    test(
      'CS9e an event naming the current handle moves the baseline',
      () async {
        // The key was empty when the page loaded.
        origin.values[sessionStorageKey] = '';
        final a = tab();
        await a.signedInAs(s);
        // The other tab announces S, then an empty key after S's sign-out
        // settled elsewhere: the empty key is news.
        origin.values[sessionStorageKey] = s;
        a.storage.deliver(sessionStorageKey);
        await flush();
        expect(a.session.handle, s);
        origin.values[sessionStorageKey] = '';
        a.storage.deliver(sessionStorageKey);
        await flush();
        expect(a.session.handle, isNull);
        expect(a.api.openWho, 1);
      },
    );
  });

  test('CS9p a sign-out another page settled is not sent again', () async {
    final a = tab();
    await a.signedInAs(s);
    a.session.signOut();
    a.api.signOuts.single.reply.completeError(
      ServerpodClientNetworkException('down'),
    );
    await flush();
    await failFetches(a.api);
    expect((a.access as AccessSignedOut).notice, SessionNotice.notConfirmed);

    // A page loaded meanwhile sends S's key and settles it.
    final c = tab()..session.start();
    await flush();
    c.api.signOuts.single.reply.complete(SignOutOutcome.notSignedIn);
    await flush();
    expect(origin.values.containsKey(pendingSignOutKey(s)), isFalse);

    await clock.advance(const Duration(seconds: 70), settle: flush);
    await failFetches(a.api);
    expect(a.api.signOuts, hasLength(1), reason: 'S is not sent again');
    expect(a.session.rounds.expand((r) => r), [s]);
  });

  test('CS9k a recheck that confirms the session shows its new role', () async {
    final a = tab();
    await a.signedInAs(s);
    var resumed = 0;
    a.session.onResumeLists = () => resumed++;
    final generation = a.session.generation;
    a.session.startingAnswer(generation);
    await clock.advance(const Duration(seconds: 10));
    // The person was raised from viewer to operator meanwhile.
    a.api.answerWho(personWith(s, role: 'operator'));
    await flush();
    expect(resumed, 1);
    expect(a.session.generation, generation);
    expect(a.session.current(generation), isTrue);
    final shown = a.access as AccessSignedIn;
    expect(shown.person.role, 'operator');
    expect(shown.person.sessionHandle, s);
  });
}
