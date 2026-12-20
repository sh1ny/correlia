import 'dart:convert';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/console_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'session_app_harness.dart';
import 'session_fakes.dart';
import 'sign_in_fakes.dart';

const s = 's_one';
const t = 's_two';
const notConfirmed =
    'Sign-out is not confirmed yet. Correlia keeps trying, and this browser '
    'does not use that session meanwhile.';
const mayStillBeOpen =
    'Your earlier session may still be open. An admin can end it, or it ends '
    'after 12 hours without use.';

void main() {
  late FakeOrigin origin;
  late FakeClock clock;

  setUp(() {
    origin = FakeOrigin();
    clock = FakeClock(testNow);
  });

  /// Writes a pending sign-out for [handle], as an earlier page did.
  void remember(String handle, {required int writtenAt}) => origin.tab().write(
    pendingSignOutKey(handle),
    jsonEncode({
      'installation': '0123456789abcdef0123456789abcdef',
      'writtenAt': writtenAt,
    }),
  );

  bool remembered(String handle) =>
      origin.values.containsKey(pendingSignOutKey(handle));

  /// Opens a tab and answers its whoAmI with [handle].
  Future<AppTab> signedIn(
    WidgetTester tester,
    String handle, {
    String path = '/incidents',
  }) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester, path: path);
    await tab.answerWho(tester, who(handle));
    return tab;
  }

  /// Closes the page and opens the console again on the same origin.
  Future<AppTab> reload(WidgetTester tester, {String path = '/'}) async {
    await tester.pumpWidget(const SizedBox());
    final tab = AppTab(origin, clock);
    await tab.open(tester, path: path);
    return tab;
  }

  /// Answers every open config fetch, so the next send may go.
  Future<void> answerFetches(WidgetTester tester, AppTab tab) async {
    for (final fetch in tab.session.addressFetches) {
      if (!fetch.reply.isCompleted) fetch.reply.complete();
    }
    await tab.settle(tester);
  }

  Future<void> pressSignOut(WidgetTester tester, AppTab tab) async {
    await tester.tap(find.byKey(const ValueKey('sign-out')));
    await tab.settle(tester);
  }

  testWidgets(
    'CS9i a sign-out that fails while the person types keeps the form',
    (
      tester,
    ) async {
      final tab = await signedIn(tester, s);
      await pressSignOut(tester, tab);
      expect(showsSignIn(), isTrue);
      await typeInto(tester, 'Email address', 'grace@example.org');
      tab.session.signOuts.single.reply.completeError(
        const ServerpodClientNetworkException('down'),
      );
      await tab.settle(tester);
      expect(find.text(notConfirmed), findsOneWidget);
      expect(
        signInTextField(tester, 'Email address').controller!.text,
        'grace@example.org',
      );
    },
  );

  testWidgets('CS8 sign out', (tester) async {
    final tab = await signedIn(tester, s);
    expect(find.text('ada@example.org · Admin'), findsOneWidget);
    expect(tab.showsRows, isTrue);
    await pressSignOut(tester, tab);
    expect(tab.session.signOuts.single.handle, s);
    expect(remembered(s), isTrue);
    expect(tab.showsRows, isFalse);
    expect(showsSignIn(), isTrue);
    expect(tab.reports.last, (uri: '/sign-in', replace: true));
    final reads = tab.listCalls;
    tab.session.signOuts.single.reply.complete(SignOutOutcome.signedOut);
    await tab.settle(tester);
    expect(remembered(s), isFalse);
    await tab.advance(tester, const Duration(minutes: 2));
    expect(tab.listCalls, reads);
    expect(showsSignIn(), isTrue);
    expect(find.text(notConfirmed), findsNothing);
  });

  testWidgets('CS9 sign-out while offline', (tester) async {
    final tab = await signedIn(tester, s);
    await pressSignOut(tester, tab);
    tab.session.signOuts.single.reply.completeError(
      const ServerpodClientNetworkException('down'),
    );
    await tab.settle(tester);
    expect(tab.showsRows, isFalse);
    expect(showsSignIn(), isTrue);
    expect(find.text(notConfirmed), findsOneWidget);
    expect(remembered(s), isTrue);

    // The server is back, and the page is reloaded.
    final again = await reload(tester);
    expect(again.session.signOuts.single.handle, s);
    await again.answerWho(tester, who(s));
    expect(again.listCalls, 0);
    expect(showsSignIn(), isTrue);
    again.session.signOuts.single.reply.complete(SignOutOutcome.signedOut);
    await again.settle(tester);
    expect(remembered(s), isFalse);
    expect(again.listCalls, 0);
    expect(showsSignIn(), isTrue);
  });

  testWidgets('CS9b another account signs in between the check and the '
      'sign-out', (tester) async {
    remember(s, writtenAt: 1);
    final tab = AppTab(origin, clock);
    await tab.open(tester);
    await tab.answerWho(tester, who(s));
    expect(showsSignIn(), isTrue);
    expect(tab.listCalls, 0);
    final send = tab.session.signOuts.single;
    // Another tab signs in as another person before the send is answered.
    origin.tab().write(sessionStorageKey, t);
    await tab.settle(tester);
    send.reply.complete(SignOutOutcome.sessionChanged);
    await tab.settle(tester);
    expect(remembered(s), isFalse);
    expect(tab.session.openWho, 1);
    await tab.answerWho(
      tester,
      who(t, id: 8, email: 'grace@example.org'),
    );
    expect(find.text('grace@example.org · Admin'), findsOneWidget);
    expect(find.text(mayStillBeOpen), findsOneWidget);
    expect(tab.showsRows, isTrue);
    expect(tab.session.signOuts, hasLength(1));
  });

  /// Signs out of S in [a] and answers the send with HTTP 503.
  Future<void> unavailableSignOut(WidgetTester tester, AppTab a) async {
    await pressSignOut(tester, a);
    a.session.signOuts.single.reply.completeError(
      ServerpodClientUnknownHttpException('', 503),
    );
    await answerFetches(tester, a);
    expect(a.showsRows, isFalse);
    expect(showsSignIn(), isTrue);
    expect(find.text(notConfirmed), findsOneWidget);
    expect(remembered(s), isTrue);
  }

  /// Moves the clock until [a] sends again, answering its config fetches.
  Future<SignOutCall> nextSend(WidgetTester tester, AppTab a) async {
    while (a.session.openSignOuts.isEmpty) {
      await answerFetches(tester, a);
      await a.advance(tester, const Duration(seconds: 1));
    }
    return a.session.openSignOuts.single;
  }

  for (final committed in [false, true]) {
    testWidgets('CS9j a sign-out answered 503 whose end '
        '${committed ? 'committed with its acknowledgement lost' : 'rolled '
                  'back'}', (tester) async {
      final a = await signedIn(tester, s);
      await unavailableSignOut(tester, a);
      final retry = await nextSend(tester, a);
      expect(retry.handle, s);
      expect(clock.now.difference(testNow), const Duration(seconds: 10));
      // The server ends S on the retry, or finds it ended by the first send.
      retry.reply.complete(
        committed ? SignOutOutcome.notSignedIn : SignOutOutcome.signedOut,
      );
      await a.settle(tester);
      expect(remembered(s), isFalse);
      expect(find.text(notConfirmed), findsNothing);
      expect(find.text(mayStillBeOpen), findsNothing);
      // The tab leaves the stopped state and asks who is signed in.
      expect(a.session.openWho, 1);
      await a.failWho(tester, ServerpodClientUnauthorized());
      expect(showsSignIn(), isTrue);
      expect(a.listCalls, greaterThan(0));
      final reads = a.listCalls;
      await a.advance(tester, const Duration(minutes: 2));
      expect(a.session.signOuts, hasLength(2));
      expect(a.listCalls, reads);
      expect(origin.values[sessionStorageKey], '');
    });
  }

  testWidgets('CS9j T\'s own sign-out also answers 503 before S\'s retry', (
    tester,
  ) async {
    final a = await signedIn(tester, s);
    await unavailableSignOut(tester, a);
    // Another page loads: it sends S's remembered sign-out too, which
    // the server also answers 503, and shows the code step.
    final tApi = FakeSessionApi();
    final tTab = ConsoleSession(
      api: tApi,
      storage: origin.tab(),
      clock: clock.call,
      timerFactory: clock.timer,
    )..start();
    await a.settle(tester);
    Future<void> answerTFetches() async {
      for (final fetch in tApi.addressFetches) {
        if (!fetch.reply.isCompleted) fetch.reply.complete();
      }
      await a.settle(tester);
    }

    tApi.openSignOuts.single.reply.completeError(
      ServerpodClientUnknownHttpException('', 503),
    );
    tApi.failWho(ServerpodClientUnauthorized());
    await answerTFetches();
    // That page signs in as T, and T signs out there; 503 again.
    tTab.entered(personWith(t, id: 8));
    await a.settle(tester);
    tApi.answerWho(personWith(t, id: 8));
    await a.settle(tester);
    expect(tTab.handle, t);
    tTab.signOut();
    final tSend = tApi.openSignOuts.single;
    expect(tSend.handle, t);
    tSend.reply.completeError(ServerpodClientUnknownHttpException('', 503));
    await answerTFetches();
    expect(remembered(s), isTrue);
    expect(remembered(t), isTrue);
    expect(tTab.access, isA<AccessSignedOut>());
    expect((tTab.access as AccessSignedOut).notice, SessionNotice.notConfirmed);

    // S's retry is bound to S: it is never a sign-out of T.
    final retry = await nextSend(tester, a);
    expect(retry.handle, s);
    retry.reply.complete(SignOutOutcome.notSignedIn);
    await a.settle(tester);
    expect(remembered(s), isFalse);
    expect(remembered(t), isTrue, reason: 'T is still pending');
    // A send of S the other page started before S settled gets its answer;
    // none starts after.
    final sSends = tApi.signOuts.where((c) => c.handle == s).length;
    for (final call in tApi.openSignOuts.toList()) {
      if (call.handle == s) call.reply.complete(SignOutOutcome.notSignedIn);
    }
    await a.settle(tester);
    // A follows the session key: T has a pending sign-out, so A shows the
    // sign-in page and sends nothing for T, which T's own page sends.
    if (a.session.openWho > 0) await a.answerWho(tester, who(t, id: 8));
    expect(showsSignIn(), isTrue);
    expect(a.showsRows, isFalse);

    // T's own retry ends T; the page that took S's key sends it no more.
    SignOutCall? tRetry = tApi.openSignOuts
        .where((c) => c.handle == t)
        .firstOrNull;
    while (tRetry == null) {
      await answerTFetches();
      await answerFetches(tester, a);
      await a.advance(tester, const Duration(seconds: 1));
      expect(tApi.signOuts.where((c) => c.handle == s), hasLength(sSends));
      for (final call in tApi.openSignOuts) {
        if (call.handle == t) tRetry = call;
      }
    }
    tRetry.reply.complete(SignOutOutcome.signedOut);
    await a.settle(tester);
    expect(remembered(t), isFalse);
    expect(a.session.signOuts.map((c) => c.handle), everyElement(s));
    expect(tApi.signOuts.where((c) => c.handle == s), hasLength(sSends));
    tTab.dispose();
  });

  for (final loadedFirst in [true, false]) {
    testWidgets('CS9j a sign-out the server answers unavailable '
        '(${loadedFirst ? 'the new page' : 'A'} settles first)', (
      tester,
    ) async {
      final a = await signedIn(tester, s);
      // Tab B is open beside A for the same session.
      final b = FakeSessionApi();
      final other = ConsoleSession(
        api: b,
        storage: origin.tab(),
        clock: clock.call,
        timerFactory: clock.timer,
      )..start();
      await a.settle(tester);
      b.answerWho(personWith(s));
      await a.settle(tester);

      await pressSignOut(tester, a);
      final sends = <Duration>[];
      final started = clock.now;
      var answered = 0;
      while (clock.now.difference(started) < const Duration(minutes: 1)) {
        for (final call in a.session.openSignOuts.toList()) {
          sends.add(clock.now.difference(started));
          call.reply.completeError(
            ServerpodClientUnknownHttpException('', 503),
          );
          answered++;
        }
        await answerFetches(tester, a);
        await a.advance(tester, const Duration(seconds: 1));
      }
      expect(answered, greaterThan(1));
      expect(sends, [
        Duration.zero,
        const Duration(seconds: 10),
        const Duration(seconds: 30),
      ]);
      expect(b.signOuts, isEmpty);
      expect(remembered(s), isTrue);
      expect(find.text(notConfirmed), findsOneWidget);
      expect(other.access, isA<AccessSignedOut>());

      // A's next retry is in flight when the page reloads.
      while (a.session.openSignOuts.isEmpty) {
        await answerFetches(tester, a);
        await a.advance(tester, const Duration(seconds: 1));
      }
      final retry = a.session.openSignOuts.single;
      expect(clock.now.difference(started), const Duration(seconds: 70));

      // Another page loads beside A, which stays open: it treats a whoAmI
      // that returns S as signed out and sends the remembered sign-out too.
      final c = FakeSessionApi();
      final loaded = ConsoleSession(
        api: c,
        storage: origin.tab(),
        clock: clock.call,
        timerFactory: clock.timer,
      )..start();
      await a.settle(tester);
      c.answerWho(personWith(s));
      await a.settle(tester);
      expect(loaded.access, isA<AccessSignedOut>());
      final loadedSend = c.signOuts.single;
      expect(loadedSend.handle, s);
      expect(retry.reply.isCompleted, isFalse);
      // Both live sends get notSignedIn, in either order: the first removes
      // the key, the second removes nothing and neither writes it again.
      final key = pendingSignOutKey(s);
      final before = origin.changes.length;
      final order = loadedFirst ? [loadedSend, retry] : [retry, loadedSend];
      for (final call in order) {
        call.reply.complete(SignOutOutcome.notSignedIn);
        await a.settle(tester);
        expect(remembered(s), isFalse);
      }
      final changes = origin.changes.sublist(before);
      expect(changes.where((change) => change == 'remove:$key'), hasLength(1));
      expect(changes, isNot(contains('write:$key')));
      expect(find.text(notConfirmed), findsNothing);
      loaded.dispose();
      other.dispose();
    });
  }

  testWidgets('CS9p many pending sign-outs on one page load', (tester) async {
    for (var i = 1; i <= 5; i++) {
      remember('s_ended_$i', writtenAt: i);
    }
    remember(s, writtenAt: 6);
    final tab = AppTab(origin, clock);
    await tab.open(tester);
    await tab.answerWho(tester, who(s));
    expect(tab.listCalls, 0);
    expect(showsSignIn(), isTrue);

    final answers = <SignOutCall Function(SignOutCall)>[
      (call) => call..reply.complete(SignOutOutcome.signedOut),
      (call) => call..reply.complete(SignOutOutcome.notSignedIn),
      (call) => call..reply.complete(SignOutOutcome.sessionChanged),
      (call) =>
          call
            ..reply.completeError(ServerpodClientUnknownHttpException('', 503)),
      (call) =>
          call
            ..reply.completeError(ServerpodClientUnknownHttpException('', 503)),
    ];
    final answeredHandles = <String>[];
    for (final answer in answers) {
      expect(tab.session.openSignOuts.length, lessThanOrEqualTo(2));
      final call = tab.session.openSignOuts.first;
      answeredHandles.add(answer(call).handle);
      await tab.settle(tester);
      // A sessionChanged answer asks who is signed in; it is still S.
      if (tab.session.openWho > 0) await tab.answerWho(tester, who(s));
    }
    expect(tab.session.openSignOuts.length, lessThanOrEqualTo(2));
    final held = tab.session.openSignOuts.firstWhere(
      (call) => !answeredHandles.contains(call.handle),
    );
    await tab.advance(tester, const Duration(seconds: 15));
    expect(held.aborted, isTrue);
    expect(
      {for (final call in tab.session.signOuts) call.handle},
      {for (var i = 1; i <= 5; i++) 's_ended_$i', s},
    );
    expect(remembered(answeredHandles[0]), isFalse);
    expect(remembered(answeredHandles[1]), isFalse);
    expect(remembered(answeredHandles[2]), isFalse);
    expect(remembered(answeredHandles[3]), isTrue);
    expect(remembered(answeredHandles[4]), isTrue);
    expect(remembered(held.handle), isTrue);
    expect(remembered(s), isTrue);
    expect(tab.listCalls, 0);
  });

  testWidgets('CS9q two stalled sends and a live session\'s sign-out', (
    tester,
  ) async {
    // Storage lists S first, but E1 and E2 were written before it.
    remember(s, writtenAt: 30);
    remember('s_e1', writtenAt: 10);
    remember('s_e2', writtenAt: 20);
    final first = AppTab(origin, clock);
    await first.open(tester);
    await first.answerWho(tester, who(s));
    expect(
      [for (final call in first.session.signOuts) call.handle],
      [
        's_e1',
        's_e2',
      ],
    );
    final held = first.session.signOuts.toList();
    await first.advance(tester, const Duration(seconds: 5));
    expect(remembered('s_e1') && remembered('s_e2') && remembered(s), isTrue);

    // Reload 5 seconds after E1 and E2 were sent.
    final again = await reload(tester);
    await again.answerWho(tester, who(s));
    expect(
      [for (final call in again.session.signOuts) call.handle],
      [
        's_e1',
        's_e2',
      ],
    );
    await again.advance(tester, const Duration(seconds: 15));
    expect(again.session.signOuts.take(2).every((c) => c.aborted), isTrue);
    expect(again.session.signOuts.last.handle, s);
    again.session.signOuts.last.reply.complete(SignOutOutcome.signedOut);
    await again.settle(tester);
    expect(remembered(s), isFalse);
    // Late replies to the first page's requests change no key.
    for (final call in held) {
      call.reply.complete(SignOutOutcome.signedOut);
    }
    await again.settle(tester);
    expect(remembered('s_e1') && remembered('s_e2'), isTrue);
    expect(
      [for (final c in again.session.signOuts) c.handle].where((h) => h == s),
      hasLength(1),
    );
    expect(first.listCalls + again.listCalls, 0);
  });

  testWidgets('CS9q the page stays open', (tester) async {
    remember(s, writtenAt: 30);
    remember('s_e1', writtenAt: 10);
    remember('s_e2', writtenAt: 20);
    final tab = AppTab(origin, clock);
    await tab.open(tester);
    await tab.answerWho(tester, who(s));
    await tab.advance(tester, const Duration(seconds: 15));
    expect(tab.session.signOuts.take(2).every((c) => c.aborted), isTrue);
    expect(tab.session.signOuts.last.handle, s);
    tab.session.signOuts.last.reply.complete(SignOutOutcome.signedOut);
    await tab.settle(tester);
    expect(remembered(s), isFalse);
    expect(remembered('s_e1') && remembered('s_e2'), isTrue);
    await answerFetches(tester, tab);
    await tab.advance(tester, const Duration(seconds: 10));
    await answerFetches(tester, tab);
    expect(
      [for (final c in tab.session.signOuts.skip(3)) c.handle],
      containsAll(['s_e1', 's_e2']),
    );
    expect(tab.listCalls, 0);
  });

  testWidgets('CS9r every key gets its turn', (tester) async {
    final ended = [for (var i = 1; i <= 12; i++) 's_e$i'];
    for (final (i, handle) in ended.indexed) {
      remember(handle, writtenAt: i + 1);
    }
    remember(s, writtenAt: 100);
    var tab = AppTab(origin, clock);
    await tab.open(tester);
    await tab.answerWho(tester, who(s));

    /// Runs the clock until this page has made [count] sends, answering
    /// S's at once and letting every other send stall.
    Future<List<String>> runUntil(int count) async {
      for (var step = 0; tab.session.signOuts.length < count; step++) {
        expect(step, lessThan(2000), reason: 'sends stopped');
        expect(tab.session.openSignOuts.length, lessThanOrEqualTo(2));
        for (final call in tab.session.openSignOuts.toList()) {
          if (call.handle == s) call.reply.complete(SignOutOutcome.signedOut);
        }
        await answerFetches(tester, tab);
        await tab.advance(tester, const Duration(seconds: 1));
      }
      return [for (final call in tab.session.signOuts) call.handle];
    }

    /// Every key is sent again within any 24 consecutive sends: no key
    /// waits while others go twice. Round membership itself is checked
    /// on the session in pending_sign_out_test.dart.
    void everyKeyGetsItsTurn(List<String> sends) {
      for (var i = 0; i + 24 <= sends.length; i++) {
        expect(
          sends.sublist(i, i + 24).toSet(),
          containsAll(ended),
          reason: 'window at send $i',
        );
      }
    }

    // Round 1, then several more rounds before the reload.
    final before = await runUntil(13 + 12 * 4);
    expect(before.sublist(0, 13), [...ended, s]);
    expect(remembered(s), isFalse);
    expect(before.skip(13), isNot(contains(s)));
    everyKeyGetsItsTurn(before.sublist(13));

    // After a reload the new page's first round sends every remaining key
    // once, in write-time order, and then keeps giving each its turn.
    tab = await reload(tester);
    await tab.failWho(tester, ServerpodClientUnauthorized());
    final after = await runUntil(12 * 4);
    expect(after.sublist(0, 12), ended);
    everyKeyGetsItsTurn(after);
    expect(ended.every(remembered), isTrue);
  });

  testWidgets('CS9d a remembered sign-out after the session ended', (
    tester,
  ) async {
    remember(s, writtenAt: 1);
    final tab = AppTab(origin, clock);
    await tab.open(tester);
    await tab.failWho(tester, ServerpodClientUnauthorized());
    tab.session.signOuts.single.reply.complete(SignOutOutcome.notSignedIn);
    await tab.settle(tester);
    expect(remembered(s), isFalse);
    expect(showsSignIn(), isTrue);
    expect(find.text(notConfirmed), findsNothing);
    expect(find.text(mayStillBeOpen), findsNothing);
    expect(tab.listCalls, 0);
  });
}
