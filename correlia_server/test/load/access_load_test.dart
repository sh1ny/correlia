@Tags(['load'])
library;

import 'dart:async';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/access/access_check.dart';
import 'package:correlia_server/src/access/access_pipeline.dart';
import 'package:correlia_server/src/access/access_pool.dart';
import 'package:correlia_server/src/access/access_pools.dart';
import 'package:correlia_server/src/access/access_sweep.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/people_list.dart';
import 'package:correlia_server/src/access/pg_places.dart';
import 'package:correlia_server/src/access/session_store.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/console/incident_console_reader.dart';
import 'package:correlia_server/src/console/incident_read_budget.dart';
import 'package:correlia_server/src/feed/feed_cursor.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/ingest_schema.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

/// The design load (design, "Scale"): live and removed people.
const _people = 20000;
const _removed = 100000;

/// The people who sign in through the service during the test: one peak
/// hour's sign-ins.
const _signIns = 2000;

/// Sessions ended within the last 30 days: 20,000 sign-ins a day kept 30
/// days.
const _recentlyEnded = 600000;

/// Sessions ended 30 to 31 days ago: one day's deletions for the sweep.
const _deletable = 20000;

/// Live sessions past their 12 idle hours: the sweep expires them.
const _expirable = 2000;

/// Live sessions the reset ends: 20 for each of the 20,000 people.
const _resetLive = 400000;

/// Open console tabs, each with its own session.
const _tabs = 1000;

/// Lookups the test makes: 100 seconds of the design load's 200 a second.
const _lookups = 20000;

/// Calls in flight at once: the most calls of a kind that may wait.
const _inFlight = 64;

/// What the design needs: about 200 lookups a second from 1,000 tabs.
const _neededLookupsPerSecond = 200;

/// Open incidents at the design load, and the active alerts each holds:
/// 10,000 in all.
const _incidents = 500;
const _alertsPerIncident = 20;

/// Incident reads the test makes: 20 seconds of the design load's 100 a
/// second from 1,000 tabs.
const _incidentReads = 2000;

/// What the design needs: about 100 incident reads a second on the two
/// incident-read places, about 20 ms of a place each.
const _neededIncidentReadsPerSecond = 100;

/// The reset at the design load must finish in under 20 s.
const _resetLimit = Duration(seconds: 20);

/// Every key read finishes within 2 s.
const _keyReadLimit = Duration(seconds: 2);

/// The address of the person with index [i].
String _address(int i) => 'user${'$i'.padLeft(5, '0')}@load.test';

void main() {
  withServerpod(
    'access at the design load',
    (builder, _) {
      // The incident tables' schema steps run before the sign-in bench
      // replaces the database clock function they create.
      setUpAll(() async {
        final session = builder.build();
        await initializeIngestSchema(session);
        await session.close();
      });

      test(
        'sign-in, lookups, search, the sweep and the reset at the design load',
        () async {
          final bench = await SignInBench.open(builder.build());
          final db = bench.session.db;
          final report = <String>[];
          void record(String line) {
            report.add(line);
            // The load test's numbers are its output.
            // ignore: avoid_print
            print('access load: $line');
          }

          final seeding = Stopwatch()..start();
          final first = await _seed(bench);
          record(
            'fixture: $_people live and $_removed removed people, '
            '$_recentlyEnded sessions ended within 30 days, $_deletable '
            'ended 30 to 31 days ago, $_expirable idle past 12 hours, '
            '${await bench.liveSessions()} live sessions, '
            '${await _count(bench, 'access_event')} access events; '
            'seeded in ${seeding.elapsed.inSeconds} s',
          );

          // Sign-in: one peak hour's 2,000 people request a code and enter
          // it, on the two write places of one api process.
          final writes = await bench.ownPlaces(size: PlaceKind.write.size);
          final queue = FakeMailQueue(capacity: _signIns + 1);
          final service = bench.service(
            queue: queue,
            transact: _perCall(writes, signInDeadline),
          );
          final signInPeople = [
            for (var i = _people - _signIns; i < _people; i++) i,
          ];
          final requestTimes = <Duration>[];
          final requestWatch = Stopwatch()..start();
          final requests = await _run(signInPeople, 8, (i) async {
            final watch = Stopwatch()..start();
            final answer = await service.requestCode(_address(i));
            requestTimes.add(watch.elapsed);
            return answer;
          });
          final requestWall = requestWatch.elapsed;
          expect(requests, everyElement(isA<RequestAnswered>()));
          expect(queue.mails, hasLength(_signIns));
          final codes = {for (final m in queue.mails) m.address: m.code};
          final overBudget = await service.requestCode(_address(0));
          expect(overBudget, isA<RequestAnswered>());
          expect(queue.mails, hasLength(_signIns), reason: 'the hour is spent');
          expect(
            bench.lines,
            contains(startsWith('Sign-in mail limit reached')),
          );

          final entryTimes = <Duration>[];
          final entryWatch = Stopwatch()..start();
          final entries = await _run(signInPeople, 8, (i) async {
            final watch = Stopwatch()..start();
            final answer = await service.enterCode(
              _address(i),
              codes[_address(i)]!,
            );
            entryTimes.add(watch.elapsed);
            return answer;
          });
          final entryWall = entryWatch.elapsed;
          final secrets = [
            for (final answer in entries)
              switch (answer) {
                EntrySignedIn(:final secret) => secret,
                _ => fail('sign-in refused: $answer'),
              },
          ];
          final keyReads = [...requestTimes, ...entryTimes];
          expect(keyReads.reduce(_max), lessThan(_keyReadLimit));
          record(
            '$_signIns code requests in ${requestWall.inMilliseconds} ms '
            '(${_rate(_signIns, requestWall)} a second; '
            '${_spread(requestTimes)}), the next request answered without '
            'mail at the hour limit; $_signIns entries in '
            '${entryWall.inMilliseconds} ms (${_rate(_signIns, entryWall)} a '
            'second; ${_spread(entryTimes)}); the design needs 2,000 an hour',
          );
          expect(await bench.liveSessions(), _resetLive);

          // Lookups: 1,000 tabs' calls on the three lookup places, the first
          // of each session a minute after sign-in, so its last use is due.
          await bench.advance(const Duration(minutes: 2));
          final lookupPlaces = await bench.ownPlaces(
            size: PlaceKind.lookup.size,
          );
          final lookup = bench.lookup(
            transact: _perCall(lookupPlaces, const Duration(seconds: 2)),
          );
          final lookupTimes = <Duration>[];
          final refusals = <String>[];
          final lookupWatch = Stopwatch()..start();
          await _run(List.generate(_lookups, (n) => n), _inFlight, (n) async {
            final watch = Stopwatch()..start();
            final outcome = await bench.call(lookup, secrets[n % _tabs]);
            lookupTimes.add(watch.elapsed);
            if (outcome case Refusal(:final stage, :final reason)) {
              refusals.add('$stage/$reason');
            }
            return outcome;
          });
          final lookupWall = lookupWatch.elapsed;
          expect(refusals, isEmpty, reason: 'no live session is refused');
          final perSecond = _lookups * 1000 ~/ lookupWall.inMilliseconds;
          record(
            '$_lookups lookups of $_tabs tabs with $_inFlight in flight in '
            '${lookupWall.inMilliseconds} ms ($perSecond a second; '
            '${_spread(lookupTimes)}; about '
            '${(lookupWall.inMicroseconds * PlaceKind.lookup.size / _lookups / 1000).toStringAsFixed(2)} '
            'ms of a place each); the design needs about '
            '$_neededLookupsPerSecond a second at about 15 ms a place',
          );
          expect(perSecond, greaterThanOrEqualTo(_neededLookupsPerSecond));
          final touched = await db.unsafeQuery(
            'SELECT count(*) FROM person_session WHERE "endedAt" IS NULL '
            'AND "lastUsedAt" = @now::timestamptz AT TIME ZONE \'UTC\'',
            parameters: QueryParameters.named({'now': bench.now}),
          );
          expect(touched.single[0], _tabs, reason: 'one write per session');

          // Search: sparse address prefixes over the 120,000 people, on the
          // two account-read places.
          final reads = await bench.ownPlaces(size: PlaceKind.accountRead.size);
          final read = _perCall(reads, const Duration(seconds: 2));
          final searchTimes = <Duration>[];
          await _run(List.generate(200, (n) => n), 2, (n) async {
            final query = PeopleQuery.parse(
              peoplePageMax,
              addressPrefix: n.isEven
                  ? 'user${'${n * 97 % 20000}'.padLeft(5, '0')}'
                  : 'gone${'${n * 997 % 100000}'.padLeft(6, '0')}',
            )!;
            final watch = Stopwatch()..start();
            final page = await read<PeoplePageRows>(
              (tx) => readPeoplePage(query, tx.query),
            );
            searchTimes.add(watch.elapsed);
            expect(page, isA<TxCommitted<PeoplePageRows>>());
            return page;
          });
          record('200 address searches: ${_spread(searchTimes)}');

          // The sweep, on the write places: expire the idle sessions and
          // delete one day's ended sessions, in batches of 1,000.
          final batchTimes = <Duration>[];
          var batchWatch = Stopwatch()..start();
          final sweepWatch = Stopwatch()..start();
          final sweep = AccessSweep(
            transact: _perCall(writes, const Duration(seconds: 5)),
            log: bench.lines.add,
            probe: (step) async {
              if (step == SessionStep.sweepBatchCommitted) {
                batchTimes.add(batchWatch.elapsed);
                batchWatch = Stopwatch()..start();
              }
            },
          );
          final swept = await sweep.run();
          final sweepWall = sweepWatch.elapsed;
          expect(swept, isA<SweepFinished>());
          expect(swept.expired, _expirable);
          expect(swept.deleted, _deletable);
          record(
            'sweep: expired ${swept.expired} and deleted ${swept.deleted} in '
            '${batchTimes.length} batches, ${sweepWall.inMilliseconds} ms '
            '(${_spread(batchTimes)} a batch)',
          );
          expect(
            await _count(bench, 'person_session WHERE "endedAt" IS NOT NULL'),
            _recentlyEnded + _expirable,
          );

          // The reset: every one of the 20,000 people at 20 live sessions.
          await _liveSessions(
            bench,
            first: first,
            people: (from: _people - _signIns - _expirable, count: _expirable),
            perPerson: 1,
            serial: 3000000,
          );
          expect(await bench.liveSessions(), _resetLive);
          final resetWatch = Stopwatch()..start();
          final reset = await bench.transact()<ResetOutcome>(
            (tx) async => (await resetAccess(
              tx,
              benchKeys,
              const ResetFlags(),
            )).$1,
          );
          final resetWall = resetWatch.elapsed;
          final ended = switch (reset) {
            TxCommitted(value: ResetDone(:final endedSessions)) =>
              endedSessions,
            _ => fail('the reset did not commit: $reset'),
          };
          expect(ended, _resetLive);
          expect(await bench.liveSessions(), 0);
          record(
            'reset: ended $ended live sessions of $_people people in '
            '${resetWall.inMilliseconds} ms; the limit is '
            '${_resetLimit.inSeconds} s',
          );
          expect(resetWall, lessThan(_resetLimit));

          bench.expectNoSecretsLogged([...secrets, ...codes.values]);
        },
        timeout: const Timeout(Duration(minutes: 30)),
      );

      test(
        'incident reads of 1,000 tabs at the design load',
        () async {
          final session = builder.build();
          addTearDown(session.close);
          void record(String line) {
            // The load test's numbers are its output.
            // ignore: avoid_print
            print('access load: $line');
          }

          // 500 open incidents holding 10,000 active alerts, written by the
          // incident writer as the pipeline writes them.
          final seeding = Stopwatch()..start();
          await IncidentHarness.reset(session);
          final harness = IncidentHarness(session)
            ..publish([incidentRule('load', count: 1)]);
          for (var g = 0; g < _incidents; g++) {
            await harness.applyAll([
              for (var a = 0; a < _alertsPerIncident; a++)
                await harness.firing(
                  'incident$g-alert$a',
                  t: g,
                  severity: EventSeverity.values[g % 3],
                  labels: {'grp': 'g$g'},
                ),
            ]);
          }
          final open = (await session.db.unsafeQuery(
            "SELECT count(*), sum(active_members) FROM incidents "
            "WHERE status = 'open' AND crossed_version IS NOT NULL",
          )).single;
          expect(open[0], _incidents);
          expect(open[1], _incidents * _alertsPerIncident);
          record(
            'incident fixture: $_incidents open incidents holding '
            '${open[1]} active alerts; seeded in '
            '${seeding.elapsed.inSeconds} s',
          );

          // The safety pull of a current tab: a feed read from the
          // snapshot's cursor, on the two incident-read places, read-only
          // and repeatable-read as the console's reads run. The console
          // admits at most two at once and queues none, so two run at once.
          final bench = await SignInBench.open(builder.build());
          final places = await bench.ownPlaces(
            size: PlaceKind.incidentRead.size,
          );
          Future<TxResult<T>> read<T>(
            Future<T> Function(IncidentConsoleReader reader) body,
          ) => places.run(
            CallDeadline(processNow, const Duration(seconds: 2)),
            (tx) async {
              await tx.query(
                'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY',
              );
              return body(IncidentConsoleReader(_Reads(tx), ResourceScope.all));
            },
          );
          final cursor = switch (await read((r) => r.snapshot())) {
            TxCommitted(:final value) => FeedCursor.parse(value.cursor),
            final other => fail('the snapshot did not commit: $other'),
          };
          final times = <Duration>[];
          final wall = Stopwatch()..start();
          await _run(List.generate(_incidentReads, (n) => n), 2, (n) async {
            final watch = Stopwatch()..start();
            final feed = await read((r) => r.feed(cursor, 200));
            times.add(watch.elapsed);
            switch (feed) {
              case TxCommitted(:final value):
                expect(value.window.rows, hasLength(_incidents));
                expect(value.window.openTotal, _incidents);
              case final other:
                fail('incident read $n did not commit: $other');
            }
          });
          final readWall = wall.elapsed;
          final placeMs =
              readWall.inMicroseconds *
              PlaceKind.incidentRead.size /
              _incidentReads /
              1000;
          record(
            '$_incidentReads incident feed reads of the $_incidents-incident '
            'window, 2 at once, in ${readWall.inMilliseconds} ms '
            '(${_rate(_incidentReads, readWall)} a second; ${_spread(times)}; '
            'about ${placeMs.toStringAsFixed(2)} ms of a place each); the '
            'design needs about $_neededIncidentReadsPerSecond a second at '
            'about 20 ms a place',
          );
          expect(
            _incidentReads * 1000 / readWall.inMilliseconds,
            greaterThanOrEqualTo(_neededIncidentReadsPerSecond),
          );
        },
        timeout: const Timeout(Duration(minutes: 30)),
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['load'],
  );
}

/// Transactions on [places], each with its own deadline of [length].
Transact _perCall(PgPlaces places, Duration length) =>
    <T>(Future<T> Function(SqlTx tx) body) =>
        places.run(CallDeadline(processNow, length), body);

/// Runs [work] over [items] with at most [width] in flight; the results
/// keep the items' order.
Future<List<R>> _run<T, R>(
  List<T> items,
  int width,
  Future<R> Function(T item) work,
) async {
  final results = List<R?>.filled(items.length, null);
  var next = 0;
  Future<void> worker() async {
    while (next < items.length) {
      final index = next++;
      results[index] = await work(items[index]);
    }
  }

  await Future.wait([for (var w = 0; w < width; w++) worker()]);
  return results.cast<R>();
}

Duration _max(Duration a, Duration b) => a > b ? a : b;

/// The console reader's statements on an incident-read place.
final class _Reads implements IncidentReadSql {
  _Reads(this._tx);

  final SqlTx _tx;

  @override
  Future<List<SqlRow>> query(
    String query, [
    Map<String, Object?>? parameters,
  ]) async => [
    for (final row in await _tx.query(query, parameters ?? const {}))
      row as SqlRow,
  ];
}

String _rate(int count, Duration wall) =>
    '${count * 1000 ~/ wall.inMilliseconds}';

/// The median, 99th percentile and largest of [times], in milliseconds.
String _spread(List<Duration> times) {
  final sorted = [...times]..sort();
  String ms(Duration d) => (d.inMicroseconds / 1000).toStringAsFixed(1);
  final p50 = sorted[sorted.length ~/ 2];
  final p99 = sorted[(sorted.length * 99 ~/ 100).clamp(0, sorted.length - 1)];
  return 'median ${ms(p50)} ms, p99 ${ms(p99)} ms, most ${ms(sorted.last)} ms';
}

Future<int> _count(SignInBench bench, String from) async =>
    (await bench.session.db.unsafeQuery(
          'SELECT count(*) FROM $from',
        )).single[0]!
        as int;

/// Seeds the design load's people, sessions and events at the bench clock
/// and returns the id of the person with index 0. People have contiguous
/// ids by index; the last [_signIns] hold 19 live sessions, the
/// [_expirable] before them 19 plus one idle past its limit, and every
/// other person 20.
Future<int> _seed(SignInBench bench) async {
  final db = bench.session.db;
  final at = QueryParameters.named({'now': bench.now});
  await db.unsafeExecute('''
    INSERT INTO person ("email","emailKey","emailSort","displayName",
      "nameSort","role","state","invitedAt","lastSignInAt","codeChallenge",
      "codeHourCount")
    SELECT a, a, convert_to(a, 'UTF8'), 'Person ' || i,
      convert_to('person ' || i, 'UTF8'), 'viewer', 'active',
      n - interval '60 days', n - interval '1 hour', 0, 0
    FROM generate_series(0, $_people - 1) i,
      LATERAL (SELECT 'user' || lpad(i::text, 5, '0') || '@load.test' AS a,
        @now::timestamptz AT TIME ZONE 'UTC' AS n) x
    ORDER BY i
    ''', parameters: at);
  final ids = await db.unsafeQuery(
    "SELECT min(id), max(id) FROM person WHERE state = 'active'",
  );
  final [first as int, last as int] = ids.single.toList();
  expect(last - first, _people - 1, reason: 'contiguous ids');
  await db.unsafeExecute('''
    INSERT INTO person ("email","emailKey","emailSort","displayName",
      "nameSort","role","state","invitedAt","codeChallenge","codeHourCount")
    SELECT a, NULL, convert_to(a, 'UTF8'), NULL, '\\x'::bytea, 'viewer',
      'removed', n - interval '90 days', 0, 0
    FROM generate_series(0, $_removed - 1) i,
      LATERAL (SELECT 'gone' || lpad(i::text, 6, '0') || '@load.test' AS a,
        @now::timestamptz AT TIME ZONE 'UTC' AS n) x
    ''', parameters: at);

  // Ended sessions: 600,000 within the last 30 days, 20,000 older.
  for (final (from, count, oldest, newest) in [
    (0, _recentlyEnded, 30 * 24 * 60 - 10, 1),
    (_recentlyEnded, _deletable, 31 * 24 * 60 - 1, 30 * 24 * 60 + 1),
  ]) {
    await db.unsafeExecute('''
      INSERT INTO person_session ("personId", "tokenDigest", handle,
        "createdAt", "lastUsedAt", "endedAt", "endReason", browser)
      SELECT $first + i % $_people,
        decode(md5('t' || i) || md5('u' || i), 'hex'), decode(md5('h' || i), 'hex'),
        e - interval '1 hour', e, e, CASE WHEN i % 2 = 0 THEN 'signed out'
          ELSE 'expired' END, 'Other on Other'
      FROM generate_series($from, $from + $count - 1) i,
        LATERAL (SELECT (@now::timestamptz AT TIME ZONE 'UTC')
          - make_interval(mins => ($newest + (i::bigint * 7919) % ($oldest - $newest))::int)
          AS e) x
      ''', parameters: at);
  }

  // Live sessions: 20 a person, 19 for the people who sign in.
  await _liveSessions(
    bench,
    first: first,
    people: (from: 0, count: _people - _signIns),
    perPerson: 19,
    serial: 1000000,
  );
  await _liveSessions(
    bench,
    first: first,
    people: (from: 0, count: _people - _signIns - _expirable),
    perPerson: 1,
    serial: 2000000,
  );
  await _liveSessions(
    bench,
    first: first,
    people: (from: _people - _signIns, count: _signIns),
    perPerson: 19,
    serial: 2500000,
  );
  await db.unsafeExecute('''
    INSERT INTO person_session ("personId", "tokenDigest", handle,
      "createdAt", "lastUsedAt", "endedAt", "endReason", browser)
    SELECT $first + ${_people - _signIns - _expirable} + i,
      decode(md5('t' || (2900000 + i)) || md5('u' || (2900000 + i)), 'hex'),
      decode(md5('h' || (2900000 + i)), 'hex'),
      n - interval '13 hours', n - interval '13 hours', NULL, NULL,
      'Other on Other'
    FROM generate_series(0, $_expirable - 1) i,
      LATERAL (SELECT @now::timestamptz AT TIME ZONE 'UTC' AS n) x
    ''', parameters: at);

  // The events of those sessions: a sign-in each, and an end for each
  // ended one.
  await db.unsafeSimpleExecute('''
    INSERT INTO access_event ("occurredAt", kind, "actorRef",
      "subjectPersonId", "subjectSessionId", "eventCount", detail)
    SELECT "createdAt", '$signInEventKind', 'person:' || "personId",
      "personId", id, 1, NULL
    FROM person_session;
    INSERT INTO access_event ("occurredAt", kind, "actorRef",
      "subjectPersonId", "subjectSessionId", "eventCount", detail)
    SELECT "endedAt", '$sessionEndedEventKind', 'server', "personId", id, 1,
      "endReason"
    FROM person_session WHERE "endedAt" IS NOT NULL;
    ANALYZE person; ANALYZE person_session; ANALYZE access_event;
  ''');
  return first;
}

/// Inserts [perPerson] live sessions for each person of [people], last used
/// within the last 11 hours, with digests numbered from [serial].
Future<void> _liveSessions(
  SignInBench bench, {
  required int first,
  required ({int from, int count}) people,
  required int perPerson,
  required int serial,
}) => bench.session.db.unsafeExecute(
  '''
  INSERT INTO person_session ("personId", "tokenDigest", handle,
    "createdAt", "lastUsedAt", "endedAt", "endReason", browser)
  SELECT $first + ${people.from} + i % ${people.count},
    decode(md5('t' || ($serial + i)) || md5('u' || ($serial + i)), 'hex'),
    decode(md5('h' || ($serial + i)), 'hex'),
    u - interval '1 hour', u, NULL, NULL, 'Other on Other'
  FROM generate_series(0, ${people.count * perPerson} - 1) i,
    LATERAL (SELECT (@now::timestamptz AT TIME ZONE 'UTC')
      - make_interval(mins => (5 + (i::bigint * 7919) % 655)::int) AS u) x
  ''',
  parameters: QueryParameters.named({'now': bench.now}),
);
