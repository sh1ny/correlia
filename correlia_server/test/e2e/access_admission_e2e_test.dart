@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_client/correlia_client.dart'
    show
        AccessRefused,
        AccessRefusedReason,
        AccessUnavailable,
        AccessUnavailableReason;
import 'package:correlia_server/src/access/access_pool.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/pg_places.dart';
import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';
import 'package:serverpod/serverpod.dart' show OpenMethodStreamResponseType;
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';

/// One call's answer and how long the client waited for it.
typedef _Timed = ({AccessReply reply, Duration took});

Future<_Timed> _timed(Future<AccessReply> call) async {
  final watch = Stopwatch()..start();
  final reply = await call;
  return (reply: reply, took: watch.elapsed);
}

/// A signed-in call as the console makes it.
Future<AccessReply> _call(
  ChildServer api,
  SeededPerson person,
  String endpoint,
  String method, [
  Map<String, Object?> arguments = const {},
]) => accessRpc(
  api,
  endpoint,
  method,
  arguments,
  cookie: sessionCookie(person),
  origin: consoleOrigin(api),
  handle: person.handle,
);

/// The place holds of one test: arm a generation, wait for its holders,
/// release them.
final class _Holds {
  _Holds(this.gate);

  final String gate;

  /// Holds the next acquisitions of the kinds this gate names.
  Future<void> arm(String generation) =>
      signalOperatorGate('$gate.arm', generation);

  /// Stops holding new acquisitions.
  Future<void> disarm() => File('$gate.arm').delete();

  /// Waits until [count] acquisitions of [generation] are held.
  Future<void> held(String generation, int count) => _waitForFiles([
    for (var n = 1; n <= count; n++) '$gate.$generation.held.$n',
  ]);

  /// Lets every holder of [generation] go on.
  Future<void> release(String generation) =>
      signalOperatorGate('$gate.$generation', 'go');
}

/// Waits until every file of [paths] exists, by watching their directory.
Future<void> _waitForFiles(List<String> paths) async {
  final events = StreamIterator(File(paths.first).parent.watch());
  try {
    final waited = Stopwatch()..start();
    while (!paths.every((path) => File(path).existsSync())) {
      if (!await events.moveNext().timeout(
        const Duration(minutes: 1) - waited.elapsed,
      )) {
        fail('Watch ended before $paths existed');
      }
    }
  } finally {
    await events.cancel();
  }
}

/// How many lines of [child]'s output match [pattern].
int _lines(ChildServer child, RegExp pattern) =>
    pattern.allMatches(child.fullLog).length;

/// Takes the row lock of incident [id] on an independent connection until
/// the returned function is called.
Future<Future<void> Function()> _lockIncident(Connection pg, int id) async {
  final locked = Completer<void>();
  final release = Completer<void>();
  final holder = pg.runTx((tx) async {
    await tx.execute(
      Sql.named('SELECT 1 FROM incidents WHERE id = @id FOR UPDATE'),
      parameters: {'id': id},
    );
    locked.complete();
    await release.future;
  });
  await locked.future;
  return () async {
    release.complete();
    await holder;
  };
}

/// The MA20g runs: the key unchanged, or reset before or after a tick's
/// key read.
enum _Ma20g { unchanged, beforeKeyRead, betweenReadAndBatch }

/// One public call the load generator offered.
typedef _Offered = ({Duration at, AccessReply reply, Duration took});

/// Offers public code requests and entries every 20 ms until stopped:
/// enough that both write places stay busy and 64 calls wait.
final class _PublicLoad {
  _PublicLoad(this.api);

  final ChildServer api;
  final _clock = Stopwatch()..start();
  final _calls = <Future<_Offered>>[];
  Timer? _timer;

  Duration get now => _clock.elapsed;

  void start() {
    var n = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 20), (_) {
      final at = _clock.elapsed;
      final request = (n++).isEven;
      _calls.add(
        _timed(
          accessRpc(
            api,
            'signIn',
            request ? 'requestCode' : 'enterCode',
            {
              'address': 'ma20g-$n@example.test',
              if (!request) 'code': '000000',
            },
            origin: consoleOrigin(api),
          ),
        ).then((t) => (at: at, reply: t.reply, took: t.took)),
      );
    });
  }

  Future<List<_Offered>> stop() async {
    _timer?.cancel();
    return Future.wait(_calls);
  }
}

/// The values of the write queue's counter [name] in [log], in order.
List<int> _queueCounter(String log, String name) => [
  for (final m in RegExp(
    'place queue write takes=(\\d+) waits=(\\d+) busy=(\\d+)',
  ).allMatches(log))
    int.parse(
      m[switch (name) {
        'takes' => 1,
        'waits' => 2,
        _ => 3,
      }]!,
    ),
];

/// The write queue's takes and the readiness gate's passes in each counter
/// line of [log], in order.
List<({int takes, int gate})> _gateSamples(String log) => [
  for (final m in RegExp(
    r'place queue write takes=(\d+) waits=\d+ busy=\d+ waiting=\d+ '
    r'gate=(\d+)',
  ).allMatches(log))
    (takes: int.parse(m[1]!), gate: int.parse(m[2]!)),
];

/// Polls [child]'s readiness until it answers 503; null if it never does
/// within [limit].
Future<Duration?> _notReadyWithin(
  ChildServer child,
  Stopwatch since,
  Duration limit,
) async {
  while (since.elapsed < limit + const Duration(seconds: 2)) {
    if (await child.statusOf('/readyz') == 503) return since.elapsed;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return null;
}

/// MA20g: three 10-second ticks under public load, the key unchanged or
/// reset by a flagged reset in the middle tick.
Future<void> _ma20g(OperatorProcess p, _Ma20g run) async {
  final gate = p.environment['TEST_GATE_PATH']!;
  final holds = _Holds('$gate-ma20g');
  final tickGate = '$gate-ma20g-tick';
  final between = run == _Ma20g.betweenReadAndBatch;
  final api = await p.startAccess(
    overrides: {
      'CORRELIA_TEST_PLACE_HOLD': 'write:2:${holds.gate}',
      // Code requests need a mail setting to reach admission; the load's
      // addresses belong to nobody, so no mail is ever sent to this port.
      'CORRELIA_TEST_SIGN_IN_MAIL': jsonEncode({
        'host': '127.0.0.1',
        'port': 9,
        'sender': 'correlia@example.test',
        'security': 'none',
      }),
      'CORRELIA_TEST_PLACE_TRACE': '1',
      'CORRELIA_TEST_STREAM_TRACE': '1',
      'CORRELIA_TEST_KEY_CHECK_TRACE': '1',
      'CORRELIA_TEST_KEY_CHECK_INTERVAL_MS': '10000',
      if (between) 'CORRELIA_TEST_STREAM_TICK_GATE': tickGate,
    },
  );
  final pg = await p.connect();
  final viewer = await seedPerson(pg, 'viewer');
  final stream = await openAccessStream(
    api,
    'alertConsole',
    'wakeUps',
    {'expectedSession': viewer.handle},
    origin: consoleOrigin(api),
    cookie: sessionCookie(viewer),
  );
  addTearDown(stream.close);
  expect(stream.response, OpenMethodStreamResponseType.success);
  Object? end;
  int? endAt;
  final ended = streamEnd(stream).then((e) {
    end = e;
    endAt = api.fullLog.length;
  });

  // The first tick: a matching key read and an allowing batch.
  await api.waitForOutput(
    RegExp('stream check batch: allowed=1'),
    timeout: const Duration(seconds: 30),
  );
  final window = api.fullLog.length;
  final reads = RegExp(r'key check read (\d+) started \d+ (\w+)');
  final firstRead = reads.allMatches(api.fullLog).length;

  // The barrier: both write places held before any call checks out a
  // connection, so no held call has read the key or owns a lock.
  await holds.arm('1');
  final loadLog = api.fullLog.length;
  final load = _PublicLoad(api)..start();
  await holds.held('1', 2);
  final armedAt = api.fullLog.length;
  await api.waitForOutput(
    RegExp('place queue write takes=\\d+ waits=\\d+ busy=[1-9]'),
    timeout: const Duration(seconds: 30),
  );

  Stopwatch? reset;
  Future<void> commitReset() async {
    final places = PgPlaces('reset', 1, p.connect);
    addTearDown(places.close);
    final result = await places.run(
      CallDeadline(() => Duration.zero, const Duration(seconds: 30)),
      (tx) => resetAccess(
        tx,
        AccessKeys.fromSecret(_ma20gSecret, consoleOrigin(api)),
        const ResetFlags(newServiceSecret: true),
      ),
    );
    reset = Stopwatch()..start();
    if (result case TxCommitted(value: (ResetDone(), _))) return;
    fail('the reset did not commit: $result');
  }

  switch (run) {
    case _Ma20g.unchanged:
      break;
    case _Ma20g.beforeKeyRead:
      // Tick 2 is an interval away; its key read must see the reset.
      await commitReset();
      await api.waitForOutput(
        RegExp('key check read ${firstRead + 1} started \\d+ key'),
        timeout: const Duration(seconds: 15),
      );
    case _Ma20g.betweenReadAndBatch:
      final lock = File(tickGate).openSync(mode: FileMode.write);
      try {
        await lock.lock(FileLock.blockingExclusive);
        await api.waitForOutput(
          RegExp('stream tick gate: waiting'),
          onlyNew: true,
          timeout: const Duration(seconds: 15),
        );
        // Tick 2's key read matched; its batch waits behind the gate.
        expect(
          api.fullLog,
          contains(
            RegExp('key check read ${firstRead + 1} started \\d+ match'),
          ),
        );
        await commitReset();
      } finally {
        lock.closeSync();
      }
  }

  Duration? notReady;
  if (reset case final since?) {
    notReady = await _notReadyWithin(api, since, const Duration(seconds: 12));
    expect(notReady, isNotNull, reason: api.output);
    expect(notReady, lessThan(const Duration(seconds: 12)));
    await ended;
    expect(
      end,
      switch (run) {
        _Ma20g.beforeKeyRead => isA<AccessUnavailable>().having(
          (e) => e.reason,
          'reason',
          AccessUnavailableReason.starting,
        ),
        _ => isA<AccessRefused>().having(
          (e) => e.reason,
          'reason',
          AccessRefusedReason.signedOut,
        ),
      },
      reason: api.output,
    );
  }
  final notReadyLog = api.fullLog.length;

  // Three ticks in all.
  await api.waitForOutput(
    RegExp('key check read ${firstRead + 2} started'),
    timeout: const Duration(seconds: 25),
  );
  if (between) {
    // The next tick's key read finds the mismatch.
    expect(
      api.fullLog,
      contains(RegExp('key check read ${firstRead + 2} started \\d+ key')),
    );
  }
  if (run != _Ma20g.unchanged) {
    // Two counter lines after not ready: calls already through the gate
    // have taken their place in the queue by then.
    await api.waitForOutput(RegExp('place queue write'), onlyNew: true);
    await api.waitForOutput(RegExp('place queue write'), onlyNew: true);
  }
  final settled = api.fullLog.length;
  await api.waitForOutput(RegExp('place queue write'), onlyNew: true);
  // Keep offering for a while once not ready, so late calls are seen.
  if ((reset, notReady) case (final since?, final latency?)) {
    final enough =
        load.now - since.elapsed + latency + const Duration(seconds: 3);
    while (load.now < enough) {
      await api.waitForOutput(RegExp('place queue write'), onlyNew: true);
    }
  }
  final offered = await load.stop();
  await api.waitForOutput(RegExp('place queue write'), onlyNew: true);
  final log = api.fullLog;

  // Each key read took the key-check place within its 2-second limit.
  final timings = [
    for (final m in RegExp(
      r'key check timing read \d+ took (\d+)ms',
    ).allMatches(log.substring(window)))
      int.parse(m[1]!),
  ];
  expect(timings, hasLength(greaterThanOrEqualTo(2)));
  for (final ms in timings) {
    expect(ms, lessThan(2000));
  }
  expect(
    reads.allMatches(log).map((m) => m[2]),
    isNot(contains('failed')),
  );
  // No public call used the key-check place: one checkout per key read.
  final windowLog = log.substring(window);
  expect(
    RegExp('place keyCheck checkout').allMatches(windowLog).length,
    reads.allMatches(windowLog).length,
  );
  // Held calls had no connection while the reset ran.
  final heldLog = log.substring(armedAt, endAt ?? log.length);
  expect(RegExp('place write checkout').allMatches(heldLog), isEmpty);
  // No public call observed the new key before the verdict.
  final mismatch = RegExp('Sign-in code (request|entry) refused: key_mismatch');
  if (endAt case final verdict?) {
    expect(mismatch.hasMatch(log.substring(0, verdict)), isFalse);
  }

  expect(offered.map((o) => o.reply.status).toSet(), {503});
  // Ready until the process was seen not ready.
  final readyUntil = reset == null
      ? load.now
      : load.now - reset!.elapsed + notReady!;
  final whileReady = offered.where((o) => o.at < readyUntil).toList();
  final fast = whileReady.where(
    (o) => o.took < const Duration(seconds: 1),
  );
  // The extra calls refused as busy while ready answered at once: the busy
  // counter's growth from the load's start to the loss of readiness.
  int busyAt(int end) => switch (_queueCounter(log.substring(0, end), 'busy')) {
    [] => 0,
    final counts => counts.last,
  };
  final busy =
      busyAt(reset == null ? log.length : notReadyLog) - busyAt(loadLog);
  expect(busy, greaterThan(0));
  expect(fast.length, greaterThanOrEqualTo(busy));
  for (final o in whileReady) {
    expect(o.took, lessThan(const Duration(milliseconds: 6500)));
  }

  // Every take comes from a call that passed the readiness gate, at most
  // one take per call, so the takes never run ahead of the gate count.
  final samples = _gateSamples(log);
  expect(samples, isNotEmpty);
  for (final (:takes, :gate) in samples) {
    expect(takes, lessThanOrEqualTo(gate), reason: '$samples');
  }
  final closed = RegExp(
    r'place unready takes=(\d+) gate=(\d+)',
  ).allMatches(log).toList();

  if (run == _Ma20g.unchanged) {
    expect(await api.statusOf('/readyz'), 200);
    expect(log, isNot(contains('Not ready')));
    expect(closed, isEmpty);
    expect(end, isNull, reason: 'the stream stays open');
  } else {
    // The counters when the gate closed, logged in the same step.
    expect(closed, hasLength(1), reason: api.output);
    final at = closed.single;
    final takesAt = int.parse(at[1]!);
    final gateAt = int.parse(at[2]!);
    final after = _gateSamples(log.substring(at.end));
    expect(after, isNotEmpty);
    for (final (:takes, :gate) in after) {
      // No call passed the gate after it closed.
      expect(gate, gateAt, reason: '$after');
      // Only calls already through it reached the queue: at most one take
      // each for the gateAt - takesAt calls that had not taken yet.
      expect(takes, inInclusiveRange(takesAt, gateAt), reason: '$after');
    }
    // Once not ready, no new call entered the write queue.
    final takes = _queueCounter(log.substring(settled), 'takes');
    expect(takes.toSet(), hasLength(1), reason: '$takes');
    final late = offered.where(
      (o) =>
          o.at >
          load.now - reset!.elapsed + notReady! + const Duration(seconds: 2),
    );
    expect(late, isNotEmpty);
    for (final o in late) {
      expect(o.took, lessThan(const Duration(seconds: 1)));
    }
    expect(notReadyLog, lessThanOrEqualTo(settled));
  }

  await holds.release('1');
  await holds.disarm();
}

const _ma20gSecret = 'access-admission-e2e-other-secret-0123456789';

void main() {
  for (final run in _Ma20g.values) {
    test(
      'MA20g public sign-in traffic does not reach the key-check place '
      '(${run.name})',
      () => withOperatorProcess((p) => _ma20g(p, run)),
    );
  }

  test(
    'MA20 a burst of lookups',
    () => withOperatorProcess((p) async {
      final holds = _Holds('${p.environment['TEST_GATE_PATH']}-ma20');
      final api = await p.startAccess(
        overrides: {
          'CORRELIA_TEST_PLACE_HOLD': 'lookup:3:${holds.gate}',
          'CORRELIA_TEST_PLACE_TRACE': '1',
          'CORRELIA_TEST_STREAM_TRACE': '1',
        },
      );
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      final stream = await openAccessStream(
        api,
        'alertConsole',
        'wakeUps',
        {'expectedSession': viewer.handle},
        origin: consoleOrigin(api),
        cookie: sessionCookie(viewer),
      );
      addTearDown(stream.close);
      expect(stream.response, OpenMethodStreamResponseType.success);

      await holds.arm('1');
      final holders = [
        for (var i = 0; i < 3; i++) _timed(_call(api, viewer, 'me', 'whoAmI')),
      ];
      await holds.held('1', 3);
      final checks = _lines(api, RegExp('streamCheck checkout'));

      final reads = [
        for (var i = 0; i < 200; i++)
          _timed(_call(api, viewer, 'incidentConsole', 'snapshot')),
      ];
      final answered = await Future.wait(reads);
      // The ingest write and the stream check use connections the held
      // lookups cannot take, while the lookups are still held.
      final ingest = Stopwatch()..start();
      await postAlert(api, 'ma20');
      final ingestTook = ingest.elapsed;
      await api.waitForOutput(
        RegExp('stream check batch: allowed=1'),
        onlyNew: true,
        timeout: const Duration(seconds: 15),
      );
      expect(_lines(api, RegExp('streamCheck checkout')), greaterThan(checks));
      expect(File('${holds.gate}.1').existsSync(), isFalse);

      expect(answered.map((a) => a.reply.status).toSet(), {503});
      final atOnce = answered.where(
        (a) => a.took < const Duration(milliseconds: 1500),
      );
      expect(atOnce, hasLength(136));
      expect(_lines(api, RegExp('place lookup busy')), 136);
      expect(_lines(api, RegExp('place lookup late')), 64);
      // Each waiting read answers by its 2-second deadline.
      for (final a in answered) {
        expect(a.took, lessThan(const Duration(milliseconds: 3500)));
      }
      expect(ingestTook, lessThan(const Duration(seconds: 2)));

      await holds.release('1');
      for (final holder in await Future.wait(holders)) {
        expect(holder.reply.status, 503);
      }
      await holds.disarm();
      expect((await _call(api, viewer, 'me', 'whoAmI')).status, 200);
    }),
  );

  test(
    'MA20c the write places and a late connection',
    () => withOperatorProcess((p) async {
      final holds = _Holds('${p.environment['TEST_GATE_PATH']}-ma20c');
      final api = await p.startAccess(
        overrides: {
          'CORRELIA_TEST_PLACE_HOLD': 'write:2:${holds.gate}',
          'CORRELIA_TEST_PLACE_TRACE': '1',
        },
      );
      Future<_Timed> entry() => _timed(
        accessRpc(
          api,
          'signIn',
          'enterCode',
          const {'address': 'nobody@example.test', 'code': '000000'},
          origin: consoleOrigin(api),
        ),
      );

      await holds.arm('1');
      final holders = [entry(), entry()];
      await holds.held('1', 2);
      final checkouts = _lines(api, RegExp('place write checkout'));
      final waiting = [for (var i = 0; i < 64; i++) entry()];
      await api.waitForOutput(RegExp('place hold write 1.2'));
      final extra = await entry();
      expect(extra.reply.status, 503);
      expect(extra.reply.body, isEmpty);
      expect(extra.took, lessThan(const Duration(seconds: 1)));
      expect(_lines(api, RegExp('place write busy')), 1);

      final waited = await Future.wait(waiting);
      for (final a in waited) {
        expect(a.reply.status, 503);
        expect(a.took, lessThan(const Duration(milliseconds: 6500)));
      }
      expect(_lines(api, RegExp('place write late')), 64);
      // No connection was handed to a call past its deadline.
      expect(_lines(api, RegExp('place write checkout')), checkouts);

      await holds.release('1');
      for (final holder in await Future.wait(holders)) {
        expect(holder.reply.status, 503);
      }
      await holds.disarm();
      final after = await entry();
      expect(after.reply.status, isNot(503), reason: after.reply.body);
    }),
  );

  test(
    'MA20h account reads with a busy main pool',
    () => withOperatorProcess((p) async {
      // Run 1 holds reads that have their connections; run 2 holds
      // account reads before they get one.
      final reads = _Holds('${p.environment['TEST_GATE_PATH']}-ma20h-read');
      final heldAccounts = _Holds(
        '${p.environment['TEST_GATE_PATH']}-ma20h-held-account',
      );
      final accounts = _Holds(
        '${p.environment['TEST_GATE_PATH']}-ma20h-account',
      );
      final api = await p.startAccess(
        overrides: {
          'CORRELIA_TEST_PLACE_HOLD':
              'incidentRead:2:${reads.gate}:checkout;'
              'accountRead:2:${heldAccounts.gate}:checkout;'
              'accountRead:2:${accounts.gate}',
          'CORRELIA_TEST_PLACE_TRACE': '1',
        },
      );
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      final admin = await seedPerson(pg, 'admin');

      Future<List<_Timed>> burst() => Future.wait([
        for (var i = 0; i < 50; i++)
          _timed(switch (i % 3) {
            0 => _call(api, admin, 'people', 'list', const {'limit': 50}),
            1 => _call(api, viewer, 'sessions', 'listMine'),
            _ => _call(api, viewer, 'me', 'whoAmI'),
          }),
      ]);

      // Run 1: the held reads go on before their deadline.
      final checkouts = RegExp('place (incidentRead|accountRead) checkout');
      final checkedOut = _lines(api, checkouts);
      await reads.arm('1');
      await heldAccounts.arm('1');
      final readCalls = [
        for (var i = 0; i < 2; i++)
          _timed(_call(api, viewer, 'incidentConsole', 'snapshot')),
      ];
      final accountCalls = [
        for (var i = 0; i < 2; i++) _timed(_call(api, viewer, 'me', 'whoAmI')),
      ];
      await reads.held('1', 2);
      await heldAccounts.held('1', 2);
      // All four hold their database connections.
      expect(_lines(api, checkouts), checkedOut + 4);
      final refused = await burst();
      for (final a in refused) {
        expect(a.reply.status, 503, reason: a.reply.body);
        expect(a.reply.body, isEmpty);
        // Every call passed its lookup.
        expect(a.reply.stage, 'method');
        expect(a.took, lessThan(const Duration(milliseconds: 1500)));
      }
      expect(_lines(api, RegExp('place accountRead busy')), 50);
      // An invitation answers from its own transaction, not from an
      // account read, so the held reads do not turn it into a 503.
      final invited = await _call(api, admin, 'people', 'invite', const {
        'address': 'MA20h@Example.org',
        'role': 'viewer',
      });
      expect(invited.status, 200, reason: invited.body);
      expect(jsonDecode(invited.body), {
        '__className__': 'PersonSummary',
        'personId': isA<int>(),
        'email': 'ma20h@example.org',
        'role': 'viewer',
        'state': 'invited',
        'invitedAt': isA<String>(),
      });
      expect(_lines(api, RegExp('place accountRead busy')), 50);
      final ingest = Stopwatch()..start();
      await postAlert(api, 'ma20h');
      expect(ingest.elapsed, lessThan(const Duration(seconds: 2)));
      await reads.release('1');
      await heldAccounts.release('1');
      for (final a in await Future.wait(readCalls)) {
        expect(a.took, lessThan(const Duration(milliseconds: 3500)));
      }
      for (final a in await Future.wait(accountCalls)) {
        expect(a.reply.status, 200);
        expect(a.took, lessThan(const Duration(milliseconds: 6500)));
      }
      await reads.disarm();
      await heldAccounts.disarm();

      // Run 2: the held account reads pass their deadline first; their
      // slots stay taken until the acquisitions settle.
      await accounts.arm('2');
      final late = [
        for (var i = 0; i < 2; i++) _timed(_call(api, viewer, 'me', 'whoAmI')),
      ];
      await accounts.held('2', 2);
      for (final a in await Future.wait(late)) {
        expect(a.reply.status, 503);
        expect(a.took, lessThan(const Duration(milliseconds: 6500)));
      }
      final between = await _timed(_call(api, viewer, 'me', 'whoAmI'));
      expect(between.reply.status, 503);
      expect(between.took, lessThan(const Duration(milliseconds: 1500)));
      await accounts.disarm();
      final settled = api.waitForOutput(
        RegExp(r'place hold released accountRead 2\.2'),
        onlyNew: true,
      );
      final settledFirst = api.waitForOutput(
        RegExp(r'place hold released accountRead 2\.1'),
        onlyNew: true,
      );
      await accounts.release('2');
      await Future.wait([settled, settledFirst]);
      expect((await _call(api, viewer, 'me', 'whoAmI')).status, 200);
    }),
  );

  test(
    'CF25 competing reads get a bounded busy result',
    () => withOperatorProcess((p) async {
      final reads = _Holds('${p.environment['TEST_GATE_PATH']}-cf25');
      final api = await p.startAccess(
        overrides: {
          'CORRELIA_TEST_PLACE_HOLD': 'incidentRead:2:${reads.gate}',
          'CORRELIA_TEST_PLACE_TRACE': '1',
        },
      );
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      await reads.arm('1');
      final held = [
        for (var i = 0; i < 2; i++)
          _timed(_call(api, viewer, 'incidentConsole', 'snapshot')),
      ];
      await reads.held('1', 2);
      final lookups = _lines(api, RegExp('place lookup checkout'));
      final third = await _call(api, viewer, 'incidentConsole', 'snapshot');
      // The third read passed its access lookup and was refused before it
      // asked the incident reader's pool for a place.
      expect(third.stage, 'method');
      expect(third.status, 400, reason: third.body);
      expect(accessErrorCode(third), 'console_read_busy');
      expect(_lines(api, RegExp('place lookup checkout')), lookups + 1);
      expect(_lines(api, RegExp('place incidentRead busy')), 0);
      expect(_lines(api, RegExp('place incidentRead late')), 0);
      // A read without a session is answered by the access step first.
      final anonymous = await accessRpc(
        api,
        'incidentConsole',
        'snapshot',
        const {},
        origin: consoleOrigin(api),
      );
      expect(anonymous.status, 401);
      expect(anonymous.body, isEmpty);
      await reads.release('1');
      // Neither held read was cancelled.
      for (final a in await Future.wait(held)) {
        expect(a.reply.status, 200, reason: a.reply.body);
      }
      await reads.disarm();
      final fresh = await _call(api, viewer, 'incidentConsole', 'snapshot');
      expect(fresh.status, 200, reason: fresh.body);
    }),
  );

  test(
    "MA20b an operator call's deadline includes the lookup",
    () => withOperatorProcess((p) async {
      final api = await p.startAccess(
        overrides: {
          'CORRELIA_TEST_LOOKUP_ADVANCE_MS': '9000,1500',
          'CORRELIA_TEST_CONSOLE_READ_STALL_MS': '1000',
        },
      );
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final operator = await seedPerson(pg, 'operator');
      final arguments = {
        'incidentId': '$id',
        'expectedVersion': '1',
        'requestId': actionKey(20),
      };
      final activity = await countRows(pg, 'activity');
      final receipts = await countRows(pg, 'incident_operator_requests');
      final unlock = await _lockIncident(pg, id);
      final ack = await _timed(
        _call(api, operator, 'incidentOperator', 'acknowledge', arguments),
      );
      // A second of the ten is left after the 9-second lookup; the
      // 2 seconds of database work do not fit.
      expect(ack.reply.status, 400, reason: ack.reply.body);
      expect(
        accessErrorCode(ack.reply),
        anyOf('operator_busy', 'operator_deadline'),
      );
      expect(ack.took, lessThan(const Duration(seconds: 2)));
      await unlock();
      expect(await countRows(pg, 'activity'), activity);
      expect(await countRows(pg, 'incident_operator_requests'), receipts);

      final read = await _timed(
        _call(api, operator, 'incidentConsole', 'snapshot'),
      );
      expect(read.reply.status, isNot(200));
      expect(read.took, lessThan(const Duration(seconds: 1)));

      final retry = await _call(
        api,
        operator,
        'incidentOperator',
        'acknowledge',
        arguments,
      );
      expect(retry.status, 200, reason: retry.body);
      final again = await _call(
        api,
        operator,
        'incidentOperator',
        'acknowledge',
        arguments,
      );
      expect(again.status, 200, reason: again.body);
      expect(again.body, retry.body);
      expect(await countRows(pg, 'activity'), activity + 1);
      expect(await countRows(pg, 'incident_operator_requests'), receipts + 1);
    }),
  );

  test(
    "MA20d the notes timeout inside the call's deadline",
    () => withOperatorProcess((p) async {
      final api = await p.startAccess(
        overrides: {
          'CORRELIA_TEST_LOOKUP_ADVANCE_MS': '7000',
          'CORRELIA_TEST_NOTES_STALL_MS': '4000',
          'CORRELIA_TEST_PLACE_TRACE': '1',
        },
      );
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final operator = await seedPerson(pg, 'operator');
      final notes = await _timed(
        _call(api, operator, 'incidentOperator', 'listNotes', {
          'incidentId': '$id',
          'limit': 10,
        }),
      );
      expect(notes.reply.status, 400, reason: notes.reply.body);
      printOnFailure('notes answer ${notes.reply.body}\n${api.output}');
      expect(notes.took, lessThan(const Duration(seconds: 4)));
      final ceiling = int.parse(
        RegExp(r'notes ceiling=(\d+)ms').firstMatch(api.fullLog)![1]!,
      );
      final installed = int.parse(
        RegExp(
          r'place operator batch statement=(\d+)ms',
        ).allMatches(api.fullLog).last[1]!,
      );
      printOnFailure('notes ceiling ${ceiling}ms, installed ${installed}ms');
      expect(ceiling, lessThanOrEqualTo(3000));
      expect(installed, lessThan(ceiling));
    }),
  );

  test(
    'MA7 a sign-in that ends the oldest session at the session limit '
    'rechecks that session\'s stream at once',
    () => withOperatorProcess((p) async {
      // Every periodic tick waits at its gate, so only the recheck that
      // the sign-in starts can end the stream.
      final tickGate = '${p.environment['TEST_GATE_PATH']}-ma7-limit-tick';
      final lock = File(tickGate).openSync(mode: FileMode.write);
      addTearDown(lock.closeSync);
      await lock.lock(FileLock.blockingExclusive);
      final api = await p.startAccess(
        overrides: {
          'CORRELIA_TEST_STREAM_TICK_GATE': tickGate,
          'CORRELIA_TEST_STREAM_TRACE': '1',
        },
      );
      final pg = await p.connect();
      final oldest = await seedPerson(pg, 'viewer');
      for (var i = 1; i < 20; i++) {
        await seedSession(pg, oldest.personId);
      }
      final stream = await openAccessStream(
        api,
        'alertConsole',
        'wakeUps',
        {'expectedSession': oldest.handle},
        origin: consoleOrigin(api),
        cookie: sessionCookie(oldest),
      );
      addTearDown(stream.close);
      expect(stream.response, OpenMethodStreamResponseType.success);
      final ended = streamEnd(stream);
      // The stream's session is the least recently used of the twenty.
      await pg.execute(
        Sql.named('''
          UPDATE person_session
          SET "lastUsedAt" = "lastUsedAt" - interval '1 minute'
          WHERE id = @id
        '''),
        parameters: {'id': oldest.sessionId},
      );
      const code = '424242';
      await pg.execute(
        Sql.named('UPDATE person SET "codeChallenge" = 1 WHERE id = @id'),
        parameters: {'id': oldest.personId},
      );
      await pg.execute(
        Sql.named('''
          INSERT INTO sign_in_code ("personId", challenge, "codeHmac",
            "expiresAt", "wrongTries")
          VALUES (@id, 1, @digest,
            (correlia_now() AT TIME ZONE 'UTC') + interval '10 minutes', 0)
        '''),
        parameters: {
          'id': oldest.personId,
          'digest': Uint8List.fromList(
            Hmac(
              sha256,
              derivedAccessKey(),
            ).convert(utf8.encode('sign-in:${oldest.personId}:1:$code')).bytes,
          ),
        },
      );

      final entry = await accessRpc(api, 'signIn', 'enterCode', {
        'address': oldest.email,
        'code': code,
      }, origin: consoleOrigin(api));
      expect(entry.status, 200, reason: entry.body);
      final rows = await pg.execute(
        Sql.named(
          'SELECT "endReason" FROM person_session WHERE id = @id',
        ),
        parameters: {'id': oldest.sessionId},
      );
      expect(rows.single[0], 'limit');
      final end = await ended.timeout(
        const Duration(seconds: 5),
        onTimeout: () => fail('no recheck ended the stream: ${api.output}'),
      );
      expect(
        end,
        isA<AccessRefused>().having(
          (e) => e.reason,
          'reason',
          AccessRefusedReason.signedOut,
        ),
      );
      expect(api.fullLog, isNot(contains('stream tick gate: passed')));
    }),
  );
}
