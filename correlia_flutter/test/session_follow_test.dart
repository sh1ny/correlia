import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/console_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'incident_console_fakes.dart';
import 'session_app_harness.dart';
import 'session_fakes.dart';

const s = 's_one';
const t = 's_two';
const notConfirmed =
    'Sign-out is not confirmed yet. Correlia keeps trying, and this browser '
    'does not use that session meanwhile.';
const denied = 'Your account cannot use the console';

/// Another tab of the same origin, without a page: only its session.
final class OtherTab {
  OtherTab(FakeOrigin origin, FakeClock clock) : storage = origin.tab() {
    session = ConsoleSession(
      api: api,
      storage: storage,
      clock: clock.call,
      timerFactory: clock.timer,
    );
  }

  final FakeTabStorage storage;
  final api = FakeSessionApi();
  late final ConsoleSession session;

  Future<void> signedInAs(WidgetTester tester, String handle) async {
    session.start();
    await tester.pump();
    api.answerWho(personWith(handle));
    await tester.pump();
  }

  /// Signs in through the page as [handle], as `entered` does.
  void enters(String handle) => session.entered(personWith(handle, id: 8));
}

SignedInPerson grace() => who(t, id: 8, email: 'grace@example.org');

void main() {
  late FakeOrigin origin;
  late FakeClock clock;

  setUp(() {
    origin = FakeOrigin();
    clock = FakeClock(testNow);
  });

  Future<AppTab> signedIn(
    WidgetTester tester,
    String handle, {
    String path = '/incidents',
  }) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester, path: path);
    await tab.answerWho(tester, who(handle));
    expect(tab.showsRows, isTrue);
    return tab;
  }

  /// Starts a fresh browser for the next run of a scenario.
  Future<void> freshBrowser(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    origin = FakeOrigin();
    clock = FakeClock(testNow);
  }

  testWidgets('CS9g refusals that are not a sign-out', (tester) async {
    // A read gets HTTP 403.
    var tab = await signedIn(tester, s);
    tab.incidents.details.add(() async => throw ServerpodClientForbidden());
    await tester.tap(find.byKey(const ValueKey('incident-1')));
    await tab.settle(tester);
    expect(find.text(denied), findsOneWidget);
    expect(showsSignIn(), isFalse);
    expect(tab.session.whoAmICalls, hasLength(1));
    expect(tab.session.closedStreams, 0);

    // A stream ends with AccessRefused(forbidden).
    await freshBrowser(tester);
    tab = await signedIn(tester, s);
    tab.incidents.streams.single.addError(
      AccessRefused(reason: AccessRefusedReason.forbidden),
    );
    await tab.settle(tester);
    expect(find.text(denied), findsOneWidget);
    expect(showsSignIn(), isFalse);
    expect(tab.session.whoAmICalls, hasLength(1));

    // A read gets HTTP 503: the list stays and retries as today.
    await freshBrowser(tester);
    tab = await signedIn(tester, s, path: '/alerts');
    tab.alerts.failure = ServerpodClientUnknownHttpException('', 503);
    tab.alerts.streams.single.add(FeedWakeUp());
    await tab.settle(tester);
    final failed = tab.alerts.cursors.length;
    expect(find.text('Disk full'), findsOneWidget);
    await tab.advance(tester, const Duration(seconds: 10));
    expect(tab.alerts.cursors.length, failed + 1);
    expect(showsSignIn(), isFalse);
    expect(find.text(denied), findsNothing);
    expect(tab.session.whoAmICalls, hasLength(1));

    // A stream ends with AccessUnavailable(busy): live updates only.
    await freshBrowser(tester);
    tab = await signedIn(tester, s, path: '/alerts');
    tab.alerts.streams.single.addError(
      AccessUnavailable(reason: AccessUnavailableReason.busy),
    );
    await tab.settle(tester);
    expect(find.text('Disk full'), findsOneWidget);
    expect(find.textContaining('Reconnecting'), findsWidgets);
    final reopened = <Duration>[];
    final started = clock.now;
    for (var second = 0; second < 135; second++) {
      final before = tab.alerts.streams.length;
      await tab.advance(tester, const Duration(seconds: 1));
      if (tab.alerts.streams.length > before) {
        reopened.add(clock.now.difference(started));
        tab.alerts.streams.last.addError(
          AccessUnavailable(reason: AccessUnavailableReason.busy),
        );
        await tab.settle(tester);
      }
    }
    expect(reopened, const [
      Duration(seconds: 10),
      Duration(seconds: 30),
      Duration(seconds: 70),
      Duration(seconds: 130),
    ]);
    // The 10-second safety reads went on meanwhile.
    expect(tab.alerts.cursors.length, greaterThanOrEqualTo(12));
    expect(showsSignIn(), isFalse);
    expect(tab.session.whoAmICalls, hasLength(1));
  });

  group('CS9k a stream ends because the server is starting', () {
    for (final open in [true, false]) {
      for (final after in ['S live', 'S ended', 'T in place']) {
        final run = '${open ? 'the open' : 'an open stream'} ends; $after';
        testWidgets(run, (tester) async {
          final tab = await signedIn(tester, s, path: '/alerts');
          final reads = tab.listCalls;
          final starting = AccessUnavailable(
            reason: AccessUnavailableReason.starting,
          );
          if (open) {
            // The stream's open itself fails: a reopen after a busy end.
            tab.alerts.streams.single.addError(
              AccessUnavailable(reason: AccessUnavailableReason.busy),
            );
            await tab.settle(tester);
            await tab.advance(tester, const Duration(seconds: 10));
            tab.alerts.streams.last.addError(starting);
          } else {
            tab.alerts.streams.single.addError(starting);
          }
          await tab.settle(tester);
          final streams = tab.alerts.streams.length;
          final quiet = tab.listCalls;
          expect(tab.session.whoAmICalls, hasLength(1));
          await tab.advance(tester, const Duration(seconds: 9));
          expect(tab.listCalls, quiet, reason: 'no read before whoAmI');
          expect(tab.session.whoAmICalls, hasLength(1));
          await tab.advance(tester, const Duration(seconds: 1));
          expect(tab.session.whoAmICalls, hasLength(2));
          // Not ready yet: the next check comes 20 seconds later.
          await tab.failWho(
            tester,
            AccessUnavailable(reason: AccessUnavailableReason.starting),
          );
          await tab.advance(tester, const Duration(seconds: 19));
          expect(tab.session.whoAmICalls, hasLength(2));
          await tab.advance(tester, const Duration(seconds: 1));
          expect(tab.session.whoAmICalls, hasLength(3));
          expect(tab.listCalls, quiet);
          switch (after) {
            case 'S live':
              await tab.answerWho(tester, who(s));
              expect(tab.alerts.streams.length, streams + 1);
              expect(tab.incidents.streams.length, greaterThan(1));
              expect(tab.alerts.cursors.length, greaterThan(0));
              expect(find.text('Disk full'), findsOneWidget);
              expect(tab.session.closedStreams, 0);
            case 'S ended':
              await tab.failWho(tester, ServerpodClientUnauthorized());
              expect(showsSignIn(), isTrue);
              expect(tab.showsRows, isFalse);
            case _:
              tab.alerts.initial = AlertSnapshot(
                alerts: [alertView(2, summary: 'Grace alert')],
                omittedCount: 0,
                cursor: 'v1.2.0',
              );
              await tab.answerWho(tester, grace());
              expect(tab.session.closedStreams, 1);
              expect(find.text('Disk full'), findsNothing);
              expect(find.text('Grace alert'), findsOneWidget);
          }
          expect(reads, lessThanOrEqualTo(tab.listCalls));
        });
      }
    }
  });

  testWidgets('CS9k the shown list waits when the other list\'s stream ends '
      'first', (tester) async {
    final tab = await signedIn(tester, s, path: '/alerts');
    expect(find.text('Live'), findsWidgets);
    // A read of the shown list is out when the other list's stream ends.
    final held = Completer<FeedPage>();
    tab.alerts.pending = held;
    tab.alerts.streams.single.add(FeedWakeUp());
    await tab.settle(tester);
    expect(tab.alerts.cursors, hasLength(1), reason: 'read in flight');
    tab.incidents.streams.single.addError(
      AccessUnavailable(reason: AccessUnavailableReason.starting),
    );
    await tab.settle(tester);
    expect(find.text('Live'), findsNothing);
    expect(find.textContaining('Reconnecting'), findsWidgets);
    await tab.advance(tester, const Duration(seconds: 10));
    expect(tab.session.whoAmICalls, hasLength(2));
    expect(tab.session.openWho, 1);

    // The read answers with a change while whoAmI is still out: it
    // changes neither the rows nor the connection state.
    held.complete(page([alertView(2, summary: 'Late alert')]));
    await tab.settle(tester);
    expect(find.text('Late alert'), findsNothing);
    expect(find.text('Disk full'), findsOneWidget);
    expect(find.text('Live'), findsNothing);
    expect(find.textContaining('Reconnecting'), findsWidgets);

    tab.alerts.pending = null;
    await tab.answerWho(tester, who(s));
    expect(find.text('Live'), findsWidgets);
  });

  testWidgets('CS9k a replaced session starts with an empty alert filter', (
    tester,
  ) async {
    final tab = await signedIn(tester, s, path: '/alerts');
    await tester.enterText(find.byType(TextField), 'disk');
    await tester.pump();
    tab.alerts.initial = AlertSnapshot(
      alerts: [
        alertView(1),
        alertView(2, summary: 'Grace alert'),
      ],
      omittedCount: 0,
      cursor: 'v1.2.0',
    );
    tab.alerts.streams.single.addError(
      AccessUnavailable(reason: AccessUnavailableReason.starting),
    );
    await tab.settle(tester);
    await tab.advance(tester, const Duration(seconds: 10));
    await tab.answerWho(tester, grace());
    expect(find.text('Grace alert'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text ?? '',
      isEmpty,
    );
  });

  group('CS9e another tab signs out', () {
    for (final first in ['storage event', 'stream end', 'read 401']) {
      for (final keyPresent in [true, false]) {
        final run =
            '$first first, ${keyPresent ? 'key present' : 'key removed'}';
        testWidgets(run, (tester) async {
          final other = OtherTab(origin, clock);
          await other.signedInAs(tester, s);
          final tab = await signedIn(tester, s, path: '/alerts');
          final inFlight = Completer<FeedPage>();
          tab.alerts.pending = inFlight;
          tab.alerts.streams.single.add(FeedWakeUp());
          await tab.settle(tester);
          expect(tab.alerts.cursors, hasLength(1), reason: 'read in flight');
          tab.storage.dropEvents = true;
          other.session.signOut();
          await tab.settle(tester);
          if (!keyPresent) {
            other.api.signOuts.single.reply.complete(SignOutOutcome.signedOut);
            await tab.settle(tester);
            expect(origin.values, isNot(contains(pendingSignOutKey(s))));
          }
          final reads = tab.listCalls;
          final indications = <Future<void> Function()>[
            () async {
              tab.storage.deliver(sessionStorageKey);
              tab.storage.deliver(pendingSignOutKey(s));
            },
            () async => tab.alerts.streams.single.addError(
              ServerpodClientUnauthorized(),
            ),
            () async => inFlight.completeError(ServerpodClientUnauthorized()),
          ];
          final order = switch (first) {
            'storage event' => [0, 1, 2],
            'stream end' => [1, 0, 2],
            _ => [2, 0, 1],
          };
          await indications[order.first]();
          await tab.settle(tester);
          expect(tab.showsRows, isFalse);
          for (final next in order.skip(1)) {
            await indications[next]();
            await tab.settle(tester);
          }
          expect(tab.listCalls, reads, reason: 'nothing starts after');
          if (keyPresent) {
            expect(tab.session.whoAmICalls, hasLength(1));
            expect(find.text(notConfirmed), findsOneWidget);
          } else {
            expect(tab.session.whoAmICalls, hasLength(2));
            await tab.failWho(tester, ServerpodClientUnauthorized());
          }
          expect(showsSignIn(), isTrue);
          expect(tab.session.signOuts, isEmpty);
          await tab.advance(tester, const Duration(seconds: 6));
          expect(tab.listCalls, reads);
          expect(tab.session.whoAmICalls, hasLength(keyPresent ? 1 : 2));
          expect(tab.session.signOuts, isEmpty);
        });
      }
    }

    testWidgets('the storage event is dropped', (tester) async {
      final other = OtherTab(origin, clock);
      await other.signedInAs(tester, s);
      final tab = await signedIn(tester, s, path: '/alerts');
      tab.storage.dropEvents = true;
      other.session.signOut();
      await tab.settle(tester);
      expect(tab.showsRows, isTrue);
      await tab.advance(tester, const Duration(seconds: 2));
      expect(tab.showsRows, isFalse);
      expect(showsSignIn(), isTrue);
      expect(tab.session.whoAmICalls, hasLength(1));
      expect(tab.session.signOuts, isEmpty);
    });
  });

  group('CS9c a late identity answer', () {
    for (final first in ['401', 'storage event']) {
      testWidgets('the $first arrives first', (tester) async {
        final tab = AppTab(origin, clock);
        tab.incidents.initial = window([incident('7')]);
        final late = Completer<ConsoleIncidentSnapshot>();
        tab.incidents.nextSnapshot = () => late.future;
        await tab.open(tester);
        // Another tab signs in as someone else before whoAmI answers.
        tab.storage.dropEvents = true;
        OtherTab(origin, clock).enters(t);
        await tab.answerWho(tester, who(s));
        final streams = tab.incidents.streams.length;
        if (first == '401') {
          late.completeError(ServerpodClientUnauthorized());
        } else {
          tab.storage.deliver(sessionStorageKey);
          await tab.settle(tester);
          late.complete(window([incident('7')]));
        }
        await tab.settle(tester);
        expect(find.byKey(const ValueKey('incident-7')), findsNothing);
        expect(tab.session.whoAmICalls, hasLength(2));
        tab.incidents.nextSnapshot = null;
        tab.incidents.initial = window([incident('8')]);
        await tab.answerWho(tester, grace());
        expect(tab.session.closedStreams, greaterThanOrEqualTo(1));
        expect(tab.incidents.streams.length, greaterThan(streams));
        expect(find.byKey(const ValueKey('incident-8')), findsOneWidget);
        expect(find.byKey(const ValueKey('incident-7')), findsNothing);
      });
    }
  });

  testWidgets('CS9i an offline sign-out with another tab open', (
    tester,
  ) async {
    final other = OtherTab(origin, clock);
    await other.signedInAs(tester, s);
    final tab = await signedIn(tester, s);
    other.session.signOut();
    other.api.signOuts.single.reply.completeError(
      const ServerpodClientNetworkException('down'),
    );
    await tab.settle(tester);
    // The other tab clears, stops and says sign-out is not confirmed.
    expect(tab.showsRows, isFalse);
    expect(showsSignIn(), isTrue);
    expect(find.text(notConfirmed), findsOneWidget);
    final reads = tab.listCalls;
    expect(tab.session.whoAmICalls, hasLength(1));

    // Another person signs in as T in a third tab before the retry.
    tab.incidents.initial = window([incident('8')]);
    OtherTab(origin, clock).enters(t);
    await tab.settle(tester);
    expect(tab.session.whoAmICalls, hasLength(2));
    await tab.answerWho(tester, grace());
    expect(find.text('grace@example.org · Admin'), findsOneWidget);
    expect(find.byKey(const ValueKey('incident-8')), findsOneWidget);
    expect(tab.listCalls, greaterThan(reads));

    // The signing-out tab's retry answers session_changed; T stays.
    for (final fetch in other.api.addressFetches) {
      if (!fetch.reply.isCompleted) fetch.reply.complete();
    }
    await tab.advance(tester, const Duration(seconds: 10));
    other.api.openSignOuts.single.reply.complete(
      SignOutOutcome.sessionChanged,
    );
    await tab.settle(tester);
    expect(origin.values, isNot(contains(pendingSignOutKey(s))));
    expect(find.text('grace@example.org · Admin'), findsOneWidget);
    expect(tab.session.whoAmICalls, hasLength(2));
    expect(tab.session.signOuts, isEmpty);
    other.session.dispose();
  });

  testWidgets('CS9i the stopped tab polls the session key', (tester) async {
    final other = OtherTab(origin, clock);
    await other.signedInAs(tester, s);
    final tab = await signedIn(tester, s);
    other.session.signOut();
    await tab.settle(tester);
    expect(showsSignIn(), isTrue);
    tab.storage.dropEvents = true;
    OtherTab(origin, clock).enters(t);
    await tab.settle(tester);
    expect(tab.session.whoAmICalls, hasLength(1));
    await tab.advance(tester, const Duration(seconds: 2));
    expect(tab.session.whoAmICalls, hasLength(2));
    await tab.answerWho(tester, grace());
    await tab.advance(tester, const Duration(seconds: 6));
    expect(find.text('grace@example.org · Admin'), findsOneWidget);
    expect(tab.session.whoAmICalls, hasLength(2));
    expect(tab.session.signOuts, isEmpty);
    other.session.dispose();
  });

  testWidgets('CS9i a tab with typed text stays on its step', (tester) async {
    final other = OtherTab(origin, clock);
    await other.signedInAs(tester, s);
    final tab = await signedIn(tester, s);
    other.session.signOut();
    await tab.settle(tester);
    await tester.enterText(find.byType(TextField).first, 'grace@exa');
    await tab.settle(tester);
    OtherTab(origin, clock).enters(t);
    await tab.advance(tester, const Duration(seconds: 6));
    expect(tab.session.whoAmICalls, hasLength(1));
    expect(find.text('grace@exa'), findsOneWidget);
    expect(showsSignIn(), isTrue);
    other.session.dispose();
  });

  testWidgets('CS9i the retry ends S with no other sign-in', (tester) async {
    final other = OtherTab(origin, clock);
    await other.signedInAs(tester, s);
    final tab = await signedIn(tester, s);
    other.session.signOut();
    other.api.signOuts.single.reply.completeError(
      const ServerpodClientNetworkException('down'),
    );
    await tab.settle(tester);
    expect(find.text(notConfirmed), findsOneWidget);
    for (final fetch in other.api.addressFetches) {
      if (!fetch.reply.isCompleted) fetch.reply.complete();
    }
    await tab.advance(tester, const Duration(seconds: 10));
    other.api.openSignOuts.single.reply.complete(SignOutOutcome.signedOut);
    await tab.settle(tester);
    expect(tab.session.whoAmICalls, hasLength(2));
    await tab.failWho(tester, ServerpodClientUnauthorized());
    expect(showsSignIn(), isTrue);
    expect(find.text(notConfirmed), findsNothing);
    expect(tab.session.signOuts, isEmpty);
    other.session.dispose();
  });

  testWidgets('CS9f a tab that missed the other tab\'s sign-in', (
    tester,
  ) async {
    final tab = await signedIn(tester, s);
    final streams = tab.incidents.streams.length;
    tab.storage.dropEvents = true;
    OtherTab(origin, clock).enters(t);
    await tab.settle(tester);
    expect(tab.showsRows, isTrue);
    tab.incidents.nextSnapshot = () async =>
        throw ServerpodClientUnauthorized();
    tab.incidents.streams.single.add(FeedWakeUp());
    tab.incidents.pages.add(() async => throw ServerpodClientUnauthorized());
    await tab.settle(tester);
    // The wake-up's read goes after its 500 ms gather, before the
    // 2-second storage check could notice the new session.
    await tab.advance(tester, const Duration(milliseconds: 600));
    expect(tab.incidents.feeds, isNotEmpty);
    expect(tab.showsRows, isFalse);
    expect(tab.session.whoAmICalls, hasLength(2));
    tab.incidents.nextSnapshot = null;
    tab.incidents.initial = window([incident('8')]);
    await tab.answerWho(tester, grace());
    expect(tab.session.closedStreams, 1);
    expect(tab.incidents.streams.length, greaterThan(streams));
    expect(find.byKey(const ValueKey('incident-8')), findsOneWidget);
    expect(find.text('grace@example.org · Admin'), findsOneWidget);
  });

  testWidgets('SI18j a missed notification', (tester) async {
    final tab = await signedIn(tester, s, path: '/alerts');
    await tester.tap(find.byKey(const ValueKey('tab-incidents')));
    await tab.settle(tester);
    tab.storage.dropEvents = true;
    OtherTab(origin, clock).enters(t);
    // An incident read of the old generation is delayed.
    final delayed = Completer<ConsoleIncidentFeed>();
    tab.incidents.pages.add(() => delayed.future);
    final oldIncidents = tab.incidents.streams.single;
    oldIncidents.add(FeedWakeUp());
    await tab.settle(tester);
    await tab.advance(tester, const Duration(milliseconds: 600));
    expect(tab.incidents.feeds, hasLength(1), reason: 'the read is in flight');
    // Until the 401, A may still show the V data it held.
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
    // A's next alert read is answered HTTP 401.
    tab.alerts.failure = ServerpodClientUnauthorized();
    final oldAlerts = tab.alerts.streams.single;
    oldAlerts.add(FeedWakeUp());
    await tab.settle(tester);
    final reads = tab.listCalls;
    expect(tab.alerts.cursors, isNotEmpty, reason: 'the 401 read went out');
    expect(tab.session.whoAmICalls, hasLength(2));
    expect(tab.showsRows, isFalse);
    // The delayed reply and a queued wake-up put nothing back.
    delayed.complete(changes(window([incident('1'), incident('5')])));
    oldIncidents.add(FeedWakeUp());
    oldAlerts.add(FeedWakeUp());
    await tab.settle(tester);
    expect(tab.showsRows, isFalse);
    await tab.advance(tester, const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('incident-5')), findsNothing);
    expect(tab.listCalls, reads);
    expect(tab.incidents.feeds, hasLength(1));
  });
}
