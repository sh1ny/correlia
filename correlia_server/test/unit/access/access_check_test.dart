import 'package:correlia_server/src/access/access.dart';
import 'package:correlia_server/src/access/access_pool.dart' show CallDeadline;
import 'package:correlia_server/src/access/access_pools.dart'
    show CallDeadlines;
import 'package:correlia_server/src/console/console_access_policy.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:test/test.dart';

/// A session lookup double that records what the pipeline asked of it.
final class _Lookup implements SessionLookup {
  _Lookup(this.result);

  final SessionLookupResult result;
  final finds = <String>[];
  final touches = <int>[];

  /// The deadline each touch ran under: what was left of it when it began.
  final touchWindows = <Duration?>[];

  @override
  Future<SessionLookupResult> find(String cookieSecret) async {
    finds.add(cookieSecret);
    return result;
  }

  @override
  Future<void> touch(FoundSession session) async {
    touches.add(session.sessionId);
    touchWindows.add(CallDeadlines.current?.remaining);
  }
}

final class _Machines implements MachineCredentials {
  const _Machines();

  @override
  MachineCaller? resolve(String bearer) => switch (bearer) {
    'incident-token' => const MachineCaller('alpha', MachineScope.incident),
    'queue-token' => const MachineCaller('runner', MachineScope.deadLetter),
    _ => null,
  };
}

/// Refuses every caller.
final class _RefuseAll implements AccessCheck {
  const _RefuseAll();

  @override
  AccessDecision decide(
    Caller caller,
    AccessAction action,
    AccessResource resource,
  ) => const Refused('test_refuses_all');
}

/// Allows every caller with one fixed scope.
final class _AllowWith implements AccessCheck {
  const _AllowWith(this.scope);

  final ResourceScope scope;

  @override
  AccessDecision decide(
    Caller caller,
    AccessAction action,
    AccessResource resource,
  ) => Allowed(scope);
}

/// A set scope, defined in the test tree only, as change 2's teams will be.
final class _SetScope implements ResourceScope {
  const _SetScope(this.ids);

  final Set<int> ids;

  @override
  bool get isAll => false;

  @override
  bool covers(int incidentId) => ids.contains(incidentId);
}

FoundSession _found(String role, {int person = 7, bool due = true}) =>
    FoundSession(
      personId: person,
      sessionId: person * 10,
      handle: 'handle-$person',
      storedRole: role,
      touchDue: due,
    );

CallFacts _facts(
  String method, {
  String? cookie,
  String? bearer,
  String? handle,
  ProcessRole role = ProcessRole.api,
  bool ready = true,
  bool local = true,
}) => CallFacts(
  method: method,
  role: role,
  ready: ready,
  authorization: bearer == null
      ? const NoAuthorization()
      : BearerAuthorization(bearer),
  cookieSecret: cookie,
  sessionHeader: handle,
  localAllowed: local,
);

Future<AccessOutcome> _judge(
  String method, {
  String? cookie,
  String? bearer,
  SessionLookupResult lookup = const NoSession('no_cookie'),
  AccessCheck check = const RuleAccessCheck(),
  _Lookup? recorder,
}) => judgeCall(
  _facts(method, cookie: cookie, bearer: bearer),
  lookup: recorder ?? _Lookup(lookup),
  machines: const _Machines(),
  check: check,
);

void main() {
  test('MA15 a rule is met or not', () async {
    final callers = {
      'viewer': (cookie: 'v', bearer: null, lookup: _found('viewer')),
      'operator': (cookie: 'o', bearer: null, lookup: _found('operator')),
      'admin': (cookie: 'a', bearer: null, lookup: _found('admin')),
      'machine': (
        cookie: null,
        bearer: 'incident-token',
        lookup: const NoSession('no_cookie') as SessionLookupResult,
      ),
    };
    final answers = <String, List<String>>{};
    for (final method in [
      'alertConsole.snapshot',
      'people.list',
      'incidentOperator.acknowledge',
    ]) {
      for (final MapEntry(key: name, value: c) in callers.entries) {
        final outcome = await _judge(
          method,
          cookie: c.cookie,
          bearer: c.bearer,
          lookup: c.lookup,
        );
        if (outcome is Proceed) (answers[method] ??= []).add(name);
      }
    }
    expect(answers, {
      'alertConsole.snapshot': ['viewer', 'operator', 'admin'],
      'people.list': ['admin'],
      'incidentOperator.acknowledge': ['operator', 'admin', 'machine'],
    });
  });

  test('CF2 an absent request context', () async {
    // With no request, the guard has no authorization header, no session
    // header and no cookie of its own; the session's key is the only
    // secret, and an internal session has none.
    for (final mode in ['development', 'test', 'production']) {
      expect(ConsoleAccessPolicy.allows(mode, ProcessRole.api, null), isFalse);
    }
    for (final method in [
      'incidentConsole.snapshot',
      'incidentConsole.feed',
      'incidentConsole.members',
      'incidentConsole.refresh',
      'alertConsole.snapshot',
      'alertConsole.feed',
    ]) {
      final lookup = _Lookup(_found('admin'));
      final outcome = await judgeCall(
        _facts(method, local: false),
        lookup: lookup,
        machines: const _Machines(),
        check: const RuleAccessCheck(),
      );
      expect(
        outcome,
        isA<Refusal>().having(
          (r) => r.answer,
          'answer',
          AccessAnswer.unauthorized,
        ),
        reason: method,
      );
      expect(lookup.finds, isEmpty, reason: method);
    }
  });

  test('MA6 a machine credential is not a session', () async {
    final lookup = _Lookup(_found('admin'));
    final outcome = await _judge(
      'people.list',
      bearer: 'incident-token',
      cookie: 'a',
      recorder: lookup,
    );
    expect(outcome, isA<Refusal>());
    expect((outcome as Refusal).answer, AccessAnswer.unauthorized);
    expect(lookup.finds, isEmpty, reason: 'the header chose the path');
    // The person path takes no machine either.
    expect(
      (await _judge('me.whoAmI', bearer: 'queue-token')) as Refusal,
      isA<Refusal>().having(
        (r) => r.answer,
        'answer',
        AccessAnswer.unauthorized,
      ),
    );
  });

  group('D3 a due use is recorded only with time to spare', () {
    /// Judges an allowed call under a call deadline with [left] remaining
    /// on a clock that stands still.
    Future<(AccessOutcome, _Lookup)> judgeWith(Duration left) async {
      final lookup = _Lookup(_found('viewer'));
      const now = Duration(minutes: 3);
      final outcome = await CallDeadlines.run(
        CallDeadline(() => now, left),
        () => judgeCall(
          _facts('me.whoAmI', cookie: 'v'),
          lookup: lookup,
          machines: const _Machines(),
          check: const RuleAccessCheck(),
        ),
      );
      return (outcome, lookup);
    }

    test(
      'with under 500 ms left the call runs and no use is written',
      () async {
        for (final left in const [
          Duration(milliseconds: 499),
          Duration(milliseconds: 100),
        ]) {
          final (outcome, lookup) = await judgeWith(left);
          expect(outcome, isA<Proceed>(), reason: '$left');
          expect(lookup.touches, isEmpty, reason: '$left');
        }
      },
    );

    test('with 500 ms or more left the write has its own 250 ms', () async {
      for (final left in const [
        Duration(milliseconds: 500),
        Duration(seconds: 5),
      ]) {
        final (outcome, lookup) = await judgeWith(left);
        expect(outcome, isA<Proceed>(), reason: '$left');
        expect(lookup.touches, [70], reason: '$left');
        expect(lookup.touchWindows, [
          const Duration(milliseconds: 250),
        ], reason: '$left');
      }
    });
  });

  test('MA5 a check that refuses everything', () async {
    final refused = <String>[];
    final allowed = <String>[];
    for (final MapEntry(key: method, value: rule) in methodAccess.entries) {
      final lookup = _Lookup(_found('admin'));
      final outcome = await judgeCall(
        _facts(
          method,
          cookie: 'a',
          bearer: switch (rule) {
            MachineRule(scope: MachineScope.deadLetter) => 'queue-token',
            PersonOrMachineRule() => 'incident-token',
            _ => null,
          },
        ),
        lookup: lookup,
        machines: const _Machines(),
        check: const _RefuseAll(),
      );
      (outcome is Proceed ? allowed : refused).add(method);
      expect(lookup.touches, isEmpty, reason: '$method recorded a use');
    }
    expect(allowed.toSet(), {
      'signIn.requestCode',
      'signIn.enterCode',
      'signIn.signOut',
      'firstAdmin.requestCode',
      'firstAdmin.enterCode',
    });
    expect(refused, hasLength(methodAccess.length - 5));
  });

  test('MA5b a check that allows nothing in scope', () async {
    final outcome = await _judge(
      'incidentConsole.snapshot',
      cookie: 'a',
      lookup: _found('admin'),
      check: const _AllowWith(ResourceScope.none),
    );
    final scope = (outcome as Proceed).scope;
    expect(scope.isAll, isFalse);
    expect(readsAsEmpty(scope), isTrue);
    expect(inputCovered(scope, [1]), isFalse);
    expect(readsAsEmpty(ResourceScope.all), isFalse);
    expect(inputCovered(ResourceScope.all, [1, 2]), isTrue);
  });

  test('MA5d a partial scope fails closed', () {
    const scope = _SetScope({1});
    expect(readsAsEmpty(scope), isTrue, reason: 'reads answer as under none');
    expect(inputCovered(scope, [1]), isTrue);
    expect(inputCovered(scope, [2]), isFalse);
    expect(inputCovered(scope, [1, 2]), isFalse);
  });

  test('MA5c a replayed result outside the scope', () {
    const scope = _SetScope({1});
    // A split of S=1 whose stored result names the new incident N=2.
    for (final hashMatches in [true, false]) {
      expect(
        judgeReceipt(scope, named: const [1, 2], hashMatches: hashMatches),
        ReceiptVerdict.notFound,
      );
    }
    expect(
      judgeReceipt(scope, named: const [1], hashMatches: true),
      ReceiptVerdict.replay,
    );
    expect(
      judgeReceipt(scope, named: const [1], hashMatches: false),
      ReceiptVerdict.conflict,
    );
    // Merges, links and notes with an uncovered input stop before a lookup.
    expect(inputCovered(scope, [1, 3]), isFalse);
  });

  test('MA5e a reused request id across methods', () {
    const scope = _SetScope({1});
    // The merge of A=1 into B=2 is stored under R; an acknowledgement of A
    // with R meets it on each receipt path and must not learn B or conflict.
    for (final hashMatches in [true, false]) {
      expect(
        judgeReceipt(scope, named: const [1, 2], hashMatches: hashMatches),
        ReceiptVerdict.notFound,
      );
    }
  });
}
