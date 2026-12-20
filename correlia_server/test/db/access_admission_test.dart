/// MA20e and MA20f: transactions on Correlia's own connections that stall,
/// lose their `COMMIT` or wait for locks end by the call's deadline, and
/// what PostgreSQL then does with the abandoned backend.
///
/// The writes run on `PgPlaces` exactly as the access and operator code
/// runs them, on real `person` rows. The guard rows live in a table of the
/// test's own, so the shared test cluster's first-admin row stays free for
/// the db tests that run beside this one.
@Timeout(Duration(minutes: 6))
library;

import 'dart:async';
import 'dart:io';

import 'package:correlia_server/src/access/access_pool.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/pg_places.dart';
import 'package:correlia_server/src/db/sql_tx.dart';
import 'package:correlia_server/src/ingest/icinga2/stream/database.dart';
import 'package:path/path.dart' as p;
import 'package:postgres/postgres.dart' as pg;
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../support/child_server.dart';
import '../support/pg_wire_proxy.dart';
import '../support/shared_cluster.dart' show socketHostFor;

Duration _ms(int ms) => Duration(milliseconds: ms);

/// The process clock: real time plus an offset a test may move forward,
/// so a batch can be sent with a chosen remainder.
final class _Clock {
  final _watch = Stopwatch()..start();
  var _offset = Duration.zero;
  Duration? _frozen;

  Duration call() => _frozen ?? _watch.elapsed + _offset;

  /// Stops the clock at [value].
  void set(Duration value) => _frozen = value;

  /// Lets the clock run on from where it stopped.
  void resume() {
    if (_frozen case final at?) _offset = at - _watch.elapsed;
    _frozen = null;
  }
}

/// A set of places with its backend records.
final class _Pool {
  _Pool(
    String kind,
    ConnectionOpener open, {
    Future<void>? Function()? holdClose,
    PlaceTimerFactory? timer,
  }) {
    places = PgPlaces(
      kind,
      2,
      open,
      timer: timer,
      onEvent: (what, pid) {
        if (what.startsWith('batch ')) {
          batches.add(what);
        } else {
          events.add((what, pid));
        }
      },
      holdCloseForTest: holdClose,
    );
  }

  late final PgPlaces places;
  final events = <(String, int)>[];
  final batches = <String>[];

  /// The backend the latest call checked out.
  int get pid => events.lastWhere((e) => e.$1 == 'checkout').$2;

  /// Checkouts after the event at [from].
  Iterable<int> checkoutsSince(int from) => [
    for (final (what, pid) in events.skip(from))
      if (what == 'checkout') pid,
  ];
}

/// A deadline timer that never fires: the remainder stays as set.
final class _NoTimer implements PlaceTimer {
  @override
  void cancel() {}
}

/// What the test recorded about a backend just before its fault.
typedef _Before = ({
  int pid,
  String? xid,
  List<String> locks,
  int? rowId,
  String? rowTxid,
});

const _lockText = '''
  locktype || ' ' || coalesce(relation::regclass::text,
    transactionid::text, virtualxid, '') || ' ' || mode''';

/// Inserts a person row of the test's own on [db]; no session is needed.
Future<int> _seedPerson(pg.Connection db) async {
  final email =
      'admission-${DateTime.now().microsecondsSinceEpoch}@example.test';
  return (await db.execute('''
        INSERT INTO person ("email","emailKey","emailSort",
          "displayName","nameSort","role","state","invitedAt",
          "codeChallenge","codeHourCount")
        VALUES ('$email', '$email', '\\x'::bytea, NULL,
          '\\x'::bytea, 'viewer', 'active', now(), 0, 0)
        RETURNING id
      ''')).single[0]!
      as int;
}

/// A cluster of the test's own in `.serverpod/test-statement-log/`, run by
/// a child server for the rest of the test, which writes the cluster's
/// log to `postgres.log` in that root. The root is deleted once the child
/// has stopped its cluster.
Future<({pg.Endpoint endpoint})> _ownCluster() async {
  final serverDir = Directory.current;
  final root = Directory(
    p.join(serverDir.path, '.serverpod', 'test-statement-log'),
  );
  final pgdata = p.join(root.path, 'pgdata');
  final child = await ChildServer.start(serverDir: serverDir, root: root);
  addTearDown(() async {
    if (!child.hasExited) {
      expect(await child.closeStdin(), anyOf(0, 143), reason: child.output);
    }
    final postmasterPid = File(p.join(pgdata, 'postmaster.pid'));
    if (postmasterPid.existsSync()) {
      fail(
        'left ${root.path} for the next run to recover: '
        '${postmasterPid.path} still exists',
      );
    }
    root.deleteSync(recursive: true);
  });
  await child.waitUntilReady();
  // postmaster.pid: pid, data directory, start time, port, socket directory.
  final lines = File(p.join(pgdata, 'postmaster.pid')).readAsLinesSync();
  final port = int.parse(lines[3]);
  final socket = p.normalize(p.join(pgdata, lines[4], '.s.PGSQL.$port'));
  return (
    endpoint: pg.Endpoint(
      host: socketHostFor(socket, workingDirectory: serverDir.path),
      port: port,
      database: 'correlia_test',
      username: 'postgres',
      isUnixSocket: true,
    ),
  );
}

void main() {
  withServerpod(
    'access admission on Correlia connections (MA20e, MA20f)',
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
    (sessionBuilder, endpoints) {
      late pg.Endpoint endpoint;
      late pg.SslMode sslMode;
      late ConnectionOpener open;
      late pg.Connection observer;
      late _Clock clock;
      int? personId;
      final activityRows = <int>[];
      final holders = <pg.Connection>[];

      setUpAll(() async {
        await initializeIngestSchema(sessionBuilder.build());
        final pod = sessionBuilder.build().serverpod;
        final resolved = await StreamDatabaseEndpoint.resolve(pod);
        endpoint = resolved.endpoint;
        sslMode = resolved.sslMode;
        open = placeOpener(endpoint, sslMode);
        observer = await open();
        await observer.execute(
          'DROP TABLE IF EXISTS access_admission_guard; '
          'CREATE TABLE access_admission_guard '
          '(slot int PRIMARY KEY, generation int NOT NULL); '
          'DROP TABLE IF EXISTS access_admission_action; '
          'CREATE TABLE access_admission_action (id int PRIMARY KEY)',
          queryMode: pg.QueryMode.simple,
        );
        personId = await _seedPerson(observer);
      });

      tearDownAll(() async {
        await observer.execute(
          'DROP TABLE IF EXISTS access_admission_guard; '
          'DROP TABLE IF EXISTS access_admission_action; '
          'DELETE FROM person WHERE id = $personId',
          queryMode: pg.QueryMode.simple,
        );
        await observer.close();
      });

      setUp(() async {
        clock = _Clock();
        await observer.execute(
          'TRUNCATE access_admission_guard, access_admission_action; '
          'INSERT INTO access_admission_guard VALUES (1, 0), (2, 0)',
          queryMode: pg.QueryMode.simple,
        );
      });

      tearDown(() async {
        for (final holder in holders) {
          await holder.close(force: true);
        }
        holders.clear();
        if (activityRows.isNotEmpty) {
          await observer.execute(
            'DELETE FROM activity WHERE id IN (${activityRows.join(',')})',
          );
          activityRows.clear();
        }
      });

      Future<int> codeHourCount() async =>
          (await observer.execute(
                'SELECT "codeHourCount" FROM person '
                'WHERE id = $personId',
              )).single[0]!
              as int;

      Future<List<int>> generations() async => [
        for (final row in await observer.execute(
          'SELECT generation FROM access_admission_guard ORDER BY slot',
        ))
          row[0]! as int,
      ];

      /// An independent connection holding [sql]'s locks until [release].
      Future<({int pid, Future<void> Function() commit})> hold(
        String sql,
      ) async {
        final holder = await open();
        holders.add(holder);
        await holder.execute('BEGIN');
        await holder.execute(sql);
        final pid =
            (await holder.execute('SELECT pg_backend_pid()')).single[0]! as int;
        return (
          pid: pid,
          commit: () async {
            await holder.execute('COMMIT');
          },
        );
      }

      /// Polls the server until [condition] holds; each probe waits 20 ms
      /// on the server before the next.
      Future<void> until(String condition) async {
        for (var i = 0; i < 1500; i++) {
          final row = await observer.execute(
            'SELECT ($condition), pg_sleep(0.02)',
          );
          if (row.single[0] == true) return;
        }
        fail('never: $condition');
      }

      Future<_Before> before(int pid) async {
        final xid =
            (await observer.execute(
                  'SELECT backend_xid::text FROM pg_stat_activity '
                  'WHERE pid = $pid',
                )).single[0]
                as String?;
        final locks = [
          for (final row in await observer.execute(
            'SELECT $_lockText FROM pg_locks '
            'WHERE pid = $pid AND granted ORDER BY 1',
          ))
            row[0]! as String,
        ];
        if (xid == null) {
          return (
            pid: pid,
            xid: null,
            locks: locks,
            rowId: null,
            rowTxid: null,
          );
        }
        // An independent commit while the transaction is open.
        final row = (await observer.execute('''
          INSERT INTO activity (occurred_at, entity_kind, entity_id,
            entity_version, change_kind, actor_kind)
          VALUES (now(), 'alert', -1, 1, 'created', 'pipeline')
          RETURNING id, txid::text
        ''')).single;
        final rowId = row[0]! as int;
        activityRows.add(rowId);
        final rowTxid = row[1]! as String;
        final held =
            (await observer.execute(
                  "SELECT '$rowTxid'::xid8 >= "
                  'pg_snapshot_xmin(pg_current_snapshot())',
                )).single[0]
                as bool;
        expect(held, isTrue, reason: 'the open transaction holds it back');
        return (
          pid: pid,
          xid: xid,
          locks: locks,
          rowId: rowId,
          rowTxid: rowTxid,
        );
      }

      /// Reports apart, with no time bound, when the transaction ended,
      /// when the backend ended or went idle outside a transaction, when
      /// each lock recorded before the fault was released and when the
      /// watermark passed the independent row.
      Future<Map<String, String>> after(String run, _Before b) async {
        final watch = Stopwatch()..start();
        final seen = <String, String>{
          if (b.locks.isEmpty) 'locks': 'not applicable',
          for (final lock in b.locks) 'lock $lock': 'pending',
          'watermark': b.rowTxid == null ? 'not applicable' : 'pending',
          'transaction end': b.xid == null && b.locks.isEmpty
              ? 'not applicable'
              : 'pending',
          'backend': 'pending',
        };
        for (var i = 0; i < 1500 && seen.containsValue('pending'); i++) {
          final row = (await observer.execute('''
            SELECT
              NOT EXISTS (SELECT 1 FROM pg_stat_activity
                WHERE pid = ${b.pid} AND xact_start IS NOT NULL),
              coalesce((SELECT state FROM pg_stat_activity
                WHERE pid = ${b.pid}), 'gone'),
              ARRAY(SELECT $_lockText FROM pg_locks
                WHERE pid = ${b.pid} AND granted),
              ${b.rowTxid == null ? 'NULL::bool' : "pg_snapshot_xmin(pg_current_snapshot()) > '${b.rowTxid}'::xid8"}
          ''')).single;
          final at = '+${watch.elapsedMilliseconds}ms';
          void mark(String key, bool done) {
            if (seen[key] == 'pending' && done) seen[key] = at;
          }

          mark('transaction end', row[0]! as bool);
          final state = row[1]! as String;
          if (seen['backend'] == 'pending' &&
              (state == 'gone' || state == 'idle')) {
            seen['backend'] = '$state $at';
          }
          final held = (row[2]! as List).cast<String>().toSet();
          for (final lock in b.locks) {
            mark('lock $lock', !held.contains(lock));
          }
          mark('watermark', row[3] == true);
          if (seen.containsValue('pending')) {
            await observer.execute('SELECT pg_sleep(0.02)');
          }
        }
        // A report, not a bound: each observation stands on its own.
        stdout.writeln('$run (pid ${b.pid}, xid ${b.xid}): $seen');
        expect(seen.values, isNot(contains('pending')), reason: run);
        return seen;
      }

      /// Runs the next call on [pool] and shows the abandoned [pid] is
      /// never checked out again.
      /// Takes both of [pool]'s places at once, so the slot that held the
      /// abandoned backend [pid] is checked out too, and shows neither
      /// serves it.
      Future<void> neverReused(_Pool pool, int pid) async {
        final from = pool.events.length;
        final bothIn = Completer<void>();
        final release = Completer<void>();
        var inside = 0;
        Future<TxResult<int>> take() => pool.places.run(
          CallDeadline(clock.call, _ms(5000)),
          (tx) async {
            final rows = await tx.query('SELECT pg_backend_pid()');
            if (++inside == 2) bothIn.complete();
            await release.future;
            return rows.single[0]! as int;
          },
        );
        final calls = [take(), take()];
        await bothIn.future;
        release.complete();
        final served = [
          for (final result in await Future.wait(calls))
            (result as TxCommitted<int>).value,
        ];
        expect(served.toSet(), hasLength(2), reason: 'both places served');
        expect(served, isNot(contains(pid)));
        expect(pool.checkoutsSince(from), hasLength(2));
        expect(pool.checkoutsSince(from), isNot(contains(pid)));
      }

      /// The caller's answer and how long it took from the deadline's start.
      Future<(TxResult<T>, Duration)> timed<T>(
        Duration length,
        Future<TxResult<T>> Function(CallDeadline deadline) call,
      ) async {
        final deadline = CallDeadline(clock.call, length);
        final start = clock();
        final result = await call(deadline);
        return (result, clock() - start);
      }

      void answeredBy(Duration took, Duration length) =>
          // The deadline timer and the discard take a few ms.
          expect(took, lessThan(length + _ms(250)));

      String personLock() =>
          'SELECT id FROM person WHERE id = $personId FOR UPDATE';
      String personWrite([String extra = '']) =>
          'UPDATE person SET "codeHourCount" = "codeHourCount" + 1 '
          'WHERE id = $personId$extra';

      group('MA20e stalls and commits on both pools', () {
        test(
          'an admin write holding the guard stalls past the deadline',
          () async {
            final pool = _Pool('write', open);
            final stalled = Completer<void>();
            final reached = Completer<void>();
            final count = await codeHourCount();
            final call = timed(_ms(2000), (deadline) {
              return pool.places.run(deadline, (tx) async {
                await tx.query(
                  'SELECT generation FROM access_admission_guard '
                  'WHERE slot = 1 FOR UPDATE',
                );
                await tx.query(personWrite());
                reached.complete();
                await stalled.future;
                return 0;
              });
            });
            await reached.future;
            final b = await before(pool.pid);
            expect(b.xid, isNotNull);
            final (result, took) = await call;
            answeredBy(took, _ms(2000));
            expect((result as TxRolledBack).error, isA<DeadlineReached>());
            await after('MA20e admin stall', b);
            expect(await codeHourCount(), count);
            await neverReused(pool, b.pid);
            stalled.complete();
          },
        );

        test('a session write stalls holding its person row', () async {
          final pool = _Pool('write', open);
          final stalled = Completer<void>();
          final reached = Completer<void>();
          final count = await codeHourCount();
          final call = timed(_ms(2000), (deadline) {
            return pool.places.run(deadline, (tx) async {
              await tx.query(personLock());
              await tx.query(personWrite());
              reached.complete();
              await stalled.future;
              return 0;
            });
          });
          await reached.future;
          final b = await before(pool.pid);
          final (result, took) = await call;
          answeredBy(took, _ms(2000));
          expect((result as TxRolledBack).error, isA<DeadlineReached>());
          await after('MA20e session stall', b);
          expect(await codeHourCount(), count);
          await neverReused(pool, b.pid);
          stalled.complete();
        });

        test('a COMMIT that applies while its answer is withheld', () async {
          final proxy = await PgWireProxy.start(endpoint);
          addTearDown(proxy.close);
          final pool = _Pool('write', placeOpener(proxy.endpoint, sslMode));
          final ack = Completer<void>();
          final rule = WithholdReply('COMMIT', ack.future);
          proxy.rules.add(rule);
          final count = await codeHourCount();
          final reached = Completer<void>();
          final proceed = Completer<void>();
          final call = timed(_ms(2000), (deadline) {
            return pool.places.run(deadline, (tx) async {
              await tx.query(personLock());
              await tx.query(personWrite());
              reached.complete();
              await proceed.future;
              return 0;
            });
          });
          await reached.future;
          final b = await before(pool.pid);
          proceed.complete();
          final (result, took) = await call;
          answeredBy(took, _ms(2000));
          expect(result, isA<TxUnknown<int>>());
          expect(rule.forwarded.isCompleted, isTrue);
          await after('MA20e commit applied', b);
          // The whole write is stored.
          expect(await codeHourCount(), count + 1);
          ack.complete();
          await neverReused(pool, b.pid);
        });

        test('a COMMIT the proxy drops before PostgreSQL', () async {
          final proxy = await PgWireProxy.start(endpoint);
          addTearDown(proxy.close);
          final pool = _Pool('write', placeOpener(proxy.endpoint, sslMode));
          final rule = DropQuery('COMMIT');
          proxy.rules.add(rule);
          final count = await codeHourCount();
          final reached = Completer<void>();
          final proceed = Completer<void>();
          final call = timed(_ms(2000), (deadline) {
            return pool.places.run(deadline, (tx) async {
              await tx.query(personLock());
              await tx.query(personWrite());
              reached.complete();
              await proceed.future;
              return 0;
            });
          });
          await reached.future;
          final b = await before(pool.pid);
          proceed.complete();
          final (result, took) = await call;
          answeredBy(took, _ms(2000));
          // COMMIT never reached the server, whose idle limit (a fifth of
          // the remainder) ends the transaction before the deadline.
          final error = (result as TxRolledBack<int>).error;
          expect((error as pg.ServerException).code, '25P03');
          expect(rule.dropped.isCompleted, isTrue);
          await after('MA20e commit dropped', b);
          expect(await codeHourCount(), count);
          await neverReused(pool, b.pid);
        });

        test('a read-only incident read stalls inside a statement', () async {
          final pool = _Pool('incidentRead', open);
          final call = timed(_ms(2000), (deadline) {
            return pool.places.run(
              deadline,
              (tx) => tx.query(
                'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY; '
                'SELECT (SELECT count(*) FROM activity), pg_sleep(30)',
              ),
            );
          });
          await until('''EXISTS (SELECT 1 FROM pg_stat_activity
            WHERE query LIKE '%pg_sleep(30)%' AND state = 'active'
              AND pid <> pg_backend_pid())''');
          final b = await before(pool.pid);
          expect(b.xid, isNull, reason: 'a read-only read has no xid');
          final (result, took) = await call;
          answeredBy(took, _ms(2000));
          // The statement limit, below the remainder, ends it first.
          final error = (result as TxRolledBack).error;
          expect((error as pg.ServerException).code, '57014');
          final seen = await after('MA20e incident read', b);
          expect(seen['watermark'], 'not applicable');
          await neverReused(pool, b.pid);
        });

        test('an operator action whose COMMIT is in flight', () async {
          final proxy = await PgWireProxy.start(endpoint);
          addTearDown(proxy.close);
          final pool = _Pool('operator', placeOpener(proxy.endpoint, sslMode));
          final release = Completer<void>();
          // The server has the COMMIT; its answer is still on the way.
          final rule = WithholdReply('COMMIT', release.future);
          proxy.rules.add(rule);
          final reached = Completer<void>();
          final proceed = Completer<void>();
          final call = timed(_ms(2000), (deadline) {
            return pool.places.run(deadline, (tx) async {
              await tx.query('INSERT INTO access_admission_action VALUES (1)');
              await tx.query('INSERT INTO access_admission_action VALUES (2)');
              reached.complete();
              await proceed.future;
              return 0;
            });
          });
          await reached.future;
          final b = await before(pool.pid);
          proceed.complete();
          await rule.forwarded.future;
          final (result, took) = await call;
          answeredBy(took, _ms(2000));
          expect(result, isA<TxUnknown<int>>());
          release.complete();
          await after('MA20e operator commit in flight', b);
          // All of the action or none of it.
          final stored =
              (await observer.execute(
                    'SELECT count(*)::int FROM access_admission_action',
                  )).single[0]!
                  as int;
          expect(stored, anyOf(0, 2));
          stdout.writeln('MA20e operator commit in flight: $stored rows');
          await neverReused(pool, b.pid);
        });
      });

      group('MA20f the lock cutoff and its boundary', () {
        const guardOne =
            'SELECT generation FROM access_admission_guard '
            'WHERE slot = 1 FOR UPDATE';

        /// The admin write: the guard, the caller's person row, the
        /// re-check and the change; answers the generation it re-checked.
        Future<int> write(
          SqlTx tx, {
          String guard = guardOne,
          String recheckExtra = '',
        }) async {
          await tx.query(guard);
          await tx.query(personLock());
          final again = await tx.query(
            'SELECT generation FROM access_admission_guard '
            'WHERE slot = 1$recheckExtra',
          );
          await tx.query(personWrite());
          return again.single[0]! as int;
        }

        Future<void> refusedThenRetried(
          _Pool pool,
          TxResult<int> result,
          Set<String> codes,
        ) async {
          final error = (result as TxRolledBack).error;
          expect(error, isA<pg.ServerException>());
          expect(codes, contains((error as pg.ServerException).code));
          final retry = await pool.places.run(
            CallDeadline(clock.call, _ms(2500)),
            (tx) => write(tx),
          );
          expect(retry, isA<TxCommitted<int>>());
        }

        test(
          'run 1: the holder commits early and the write re-checks',
          () async {
            final pool = _Pool('write', open);
            final count = await codeHourCount();
            final holder = await hold(
              'UPDATE access_admission_guard SET generation = 7 WHERE slot = 1',
            );
            final call = pool.places.run(
              CallDeadline(clock.call, _ms(2500)),
              (tx) => write(tx),
            );
            await until(
              "EXISTS (SELECT 1 FROM pg_stat_activity "
              "WHERE wait_event_type = 'Lock' "
              "AND ${holder.pid} = ANY(pg_blocking_pids(pid)))",
            );
            await holder.commit();
            final result = await call;
            // It answers by what the holder left.
            expect((result as TxCommitted<int>).value, 7);
            expect(await codeHourCount(), count + 1);
          },
        );

        test(
          'run 2: the lock limit ends the wait (lock_not_available)',
          () async {
            final pool = _Pool('write', open);
            final count = await codeHourCount();
            final holder = await hold(guardOne);
            final deadline = CallDeadline(clock.call, _ms(2500));
            final result = await pool.places.run(
              deadline,
              (tx) => write(tx),
              // A second below the statement limit.
              lockAllowance: () =>
                  batchLimits(deadline.remaining)!.statement - _ms(1000),
            );
            await holder.commit();
            final limits = RegExp(
              r'statement=(\d+)ms lock=(\d+)ms',
            ).firstMatch(pool.batches.first)!;
            final gap = int.parse(limits[1]!) - int.parse(limits[2]!);
            expect(gap, inInclusiveRange(999, 1001));
            expect(await codeHourCount(), count);
            await refusedThenRetried(pool, result, {'55P03'});
          },
        );

        test('run 3: the statement limit ends a late lock wait '
            '(query_canceled)', () async {
          final pool = _Pool('write', open);
          final count = await codeHourCount();
          final holder = await hold(guardOne);
          final result = await pool.places.run(
            CallDeadline(clock.call, _ms(2500)),
            (tx) => write(
              tx,
              // 200 ms of server work before it asks for the guard.
              guard:
                  'SELECT generation FROM access_admission_guard '
                  'WHERE slot = 1 AND pg_sleep(0.2) IS NOT NULL FOR UPDATE',
            ),
          );
          await holder.commit();
          expect(await codeHourCount(), count);
          expect(await generations(), [0, 0]);
          await refusedThenRetried(pool, result, {'57014'});
        });

        test(
          'run 4: two holders, the second released after the cutoff',
          () async {
            final pool = _Pool('write', open);
            final count = await codeHourCount();
            final first = await hold(guardOne);
            final second = await hold(
              'SELECT 1 FROM access_admission_guard WHERE slot = 2 FOR UPDATE',
            );
            final call = pool.places.run(
              CallDeadline(clock.call, _ms(2500)),
              (tx) => write(
                tx,
                guard:
                    'SELECT generation FROM access_admission_guard '
                    'WHERE slot IN (1, 2) ORDER BY slot FOR UPDATE',
              ),
            );
            await until(
              "EXISTS (SELECT 1 FROM pg_stat_activity "
              "WHERE ${first.pid} = ANY(pg_blocking_pids(pid)))",
            );
            await first.commit();
            final result = await call;
            await second.commit();
            expect(await codeHourCount(), count);
            await refusedThenRetried(pool, result, {'55P03', '57014'});
          },
        );

        test('run 5: both holders released early', () async {
          final pool = _Pool('write', open);
          final count = await codeHourCount();
          final first = await hold(
            'UPDATE access_admission_guard SET generation = 3 WHERE slot = 1',
          );
          final second = await hold(
            'SELECT 1 FROM access_admission_guard WHERE slot = 2 FOR UPDATE',
          );
          final call = pool.places.run(
            CallDeadline(clock.call, _ms(2500)),
            (tx) => write(
              tx,
              guard:
                  'SELECT generation FROM access_admission_guard '
                  'WHERE slot IN (1, 2) ORDER BY slot FOR UPDATE',
            ),
          );
          await until(
            "EXISTS (SELECT 1 FROM pg_stat_activity "
            "WHERE ${first.pid} = ANY(pg_blocking_pids(pid)))",
          );
          await first.commit();
          await until(
            "EXISTS (SELECT 1 FROM pg_stat_activity "
            "WHERE ${second.pid} = ANY(pg_blocking_pids(pid)))",
          );
          await second.commit();
          final result = await call;
          expect((result as TxCommitted<int>).value, 3);
          expect(await codeHourCount(), count + 1);
        });

        test('run 6: the person row is held past the cutoff', () async {
          final pool = _Pool('write', open);
          final count = await codeHourCount();
          final guard = await hold(guardOne);
          final row = await hold(personLock());
          final call = pool.places.run(
            CallDeadline(clock.call, _ms(2500)),
            (tx) => write(tx),
          );
          await until(
            "EXISTS (SELECT 1 FROM pg_stat_activity "
            "WHERE ${guard.pid} = ANY(pg_blocking_pids(pid)))",
          );
          await guard.commit();
          final result = await call;
          await row.commit();
          expect(await codeHourCount(), count);
          await refusedThenRetried(pool, result, {'55P03', '57014'});
        });

        test('run 7: the re-check needs more than the remainder', () async {
          final pool = _Pool('write', open);
          final count = await codeHourCount();
          final result = await pool.places.run(
            CallDeadline(clock.call, _ms(2500)),
            (tx) => write(tx, recheckExtra: ' AND pg_sleep(3) IS NOT NULL'),
          );
          expect(await codeHourCount(), count);
          await refusedThenRetried(pool, result, {'57014'});
        });

        test('a stall while the limits are being installed', () async {
          final proxy = await PgWireProxy.start(endpoint);
          addTearDown(proxy.close);
          final pool = _Pool('write', placeOpener(proxy.endpoint, sslMode));
          final release = Completer<void>();
          final rule = HoldQuery('SET LOCAL idle', release.future);
          proxy.rules.add(rule);
          final count = await codeHourCount();
          final call = timed(
            _ms(2000),
            (deadline) => pool.places.run(deadline, (tx) => write(tx)),
          );
          await rule.received.future;
          final b = await before(pool.pid);
          expect(b.xid, isNull);
          final (result, took) = await call;
          answeredBy(took, _ms(2000));
          expect((result as TxRolledBack).error, isA<DeadlineReached>());
          final seen = await after('MA20f stall installing limits', b);
          // The backend is gone: the held batch now has nowhere to go.
          release.complete();
          await pumpEventQueue();
          expect(seen['transaction end'], 'not applicable');
          expect(seen['watermark'], 'not applicable');
          expect(rule.released.isCompleted, isFalse, reason: 'never sent');
          expect(await codeHourCount(), count);
          await neverReused(pool, b.pid);
        });

        for (final (name, afterLong) in [
          ('before its long statement', false),
          ('after its long statement', true),
        ]) {
          test('a stall $name', () async {
            final pool = _Pool('write', open);
            final stalled = Completer<void>();
            final reached = Completer<void>();
            final count = await codeHourCount();
            final call = timed(_ms(2500), (deadline) {
              return pool.places.run(deadline, (tx) async {
                await tx.query(guardOne);
                await tx.query(personLock());
                if (afterLong) {
                  await tx.query(personWrite(' AND pg_sleep(0.2) IS NOT NULL'));
                }
                reached.complete();
                await stalled.future;
                return 0;
              });
            });
            await reached.future;
            final b = await before(pool.pid);
            expect(b.xid, isNotNull);
            final (result, took) = await call;
            answeredBy(took, _ms(2500));
            expect((result as TxRolledBack).error, isA<DeadlineReached>());
            await after('MA20f stall $name', b);
            expect(await codeHourCount(), count);
            await neverReused(pool, b.pid);
            stalled.complete();
          });
        }

        Future<void> delayedBatch() async {
          final dataDirectory =
              (await observer.execute(
                    "SELECT current_setting('data_directory')",
                  )).single[0]!
                  as String;
          final log = File(
            '${Directory(dataDirectory).parent.path}/postgres.log',
          );
          expect(log.existsSync(), isTrue, reason: log.path);
          await observer.execute(
            "ALTER SYSTEM SET log_line_prefix = '%m [%p] xid=%x '",
          );
          // Not reset afterwards: the cluster is this test's own and goes
          // with its root, and a teardown would run once `observer` names
          // the shared cluster again.
          await observer.execute('SELECT pg_reload_conf()');
          await until("current_setting('log_line_prefix') LIKE '%xid=%'");
          final logFrom = log.lengthSync();

          final proxy = await PgWireProxy.start(endpoint);
          addTearDown(proxy.close);
          final pool = _Pool('write', placeOpener(proxy.endpoint, sslMode));
          final release = Completer<void>();
          final rule = HoldQuery('delayed-batch', release.future);
          proxy.rules.add(rule);
          final firstDone = Completer<void>();
          final count = await codeHourCount();
          final deadline = CallDeadline(clock.call, _ms(5000));
          final start = clock();
          final call = pool.places.run(deadline, (tx) async {
            // Sent with 4.5 s left; a test hook raises only the server's
            // idle limit, which the budget never reads.
            clock.set(deadline.at - _ms(4500));
            await tx.query(
              'SELECT id, '
              "set_config('idle_in_transaction_session_timeout', '5s', true), "
              "set_config('log_statement', 'all', true) "
              'FROM person WHERE id = $personId FOR UPDATE',
            );
            firstDone.complete();
            // The second batch is prepared and sent with 4.0 s left; the
            // clock runs on once it is on its way.
            clock.set(deadline.at - _ms(4000));
            final sent = tx.query(
              personWrite(' AND pg_sleep(1) IS NOT NULL /* delayed-batch */'),
            );
            clock.resume();
            await sent;
            return 0;
          });
          await firstDone.future;
          final b = await before(pool.pid);
          expect(b.xid, isNotNull);
          await rule.received.future;
          // The proxy lets it go 300 ms before the deadline.
          Timer(deadline.remaining - _ms(300), release.complete);
          final result = await call;
          final took = clock() - start;
          answeredBy(took, _ms(5000));
          expect((result as TxRolledBack).error, isA<DeadlineReached>());
          expect(pool.batches, [
            'batch statement=3500ms lock=3499ms idle=500ms',
            // 4.0 - 0.5 - 2 x 0.5 = 2.5 s.
            'batch statement=2500ms lock=2499ms idle=500ms',
          ]);
          final received = await rule.received.future;
          final released = await rule.released.future;
          stdout.writeln(
            'MA20f delayed batch: received by the proxy at $received, '
            'released at $released',
          );
          await after('MA20f delayed batch', b);
          expect(await codeHourCount(), count);
          // The statement log ties the batch to the backend and transaction
          // that took the person row.
          final lines = log
              .readAsStringSync()
              .substring(logFrom)
              .split('\n')
              .where(
                (l) => l.contains('statement: ') && l.contains('delayed-batch'),
              )
              .toList();
          expect(lines, hasLength(1));
          expect(lines.single, contains('[${b.pid}] xid=${b.xid} '));
          await neverReused(pool, b.pid);
        }

        test('a delayed batch reaches the same open transaction', () async {
          // The shared cluster's log is written only while the test process
          // that started it runs, so this run uses a cluster of its own,
          // started by a child server that keeps its log for the whole test.
          final own = await _ownCluster();
          final shared = (observer, endpoint, sslMode, open, personId);
          endpoint = own.endpoint;
          sslMode = pg.SslMode.disable;
          open = placeOpener(endpoint, sslMode);
          observer = await open();
          try {
            personId = await _seedPerson(observer);
            await delayedBatch();
          } finally {
            // Its activity rows went with its cluster.
            activityRows.clear();
            await observer.close(force: true);
            (observer, endpoint, sslMode, open, personId) = shared;
          }
        });

        test(
          'control: the close is held back and PostgreSQL ends it',
          () async {
            final closeHeld = Completer<void>();
            final pool = _Pool(
              'write',
              open,
              holdClose: () => closeHeld.future,
            );
            final stalled = Completer<void>();
            final reached = Completer<void>();
            final count = await codeHourCount();
            final call = timed(_ms(2000), (deadline) {
              return pool.places.run(deadline, (tx) async {
                await tx.query(guardOne);
                await tx.query(personWrite());
                reached.complete();
                await stalled.future;
                return 0;
              });
            });
            await reached.future;
            final b = await before(pool.pid);
            final (result, took) = await call;
            answeredBy(took, _ms(2000));
            expect((result as TxRolledBack).error, isA<DeadlineReached>());
            // The connection is still open: the server's own limits end it.
            await after('MA20f control (close held)', b);
            expect(await codeHourCount(), count);
            closeHeld.complete();
            await neverReused(pool, b.pid);
            stalled.complete();
          },
        );

        test(
          'the boundary: the smallest remainder that gives every limit',
          () async {
            // The smallest remainder, in microseconds, with limits.
            var low = 0;
            var high = 1000000;
            while (low + 1 < high) {
              final mid = (low + high) ~/ 2;
              if (batchLimits(Duration(microseconds: mid)) == null) {
                low = mid;
              } else {
                high = mid;
              }
            }
            final at = Duration(microseconds: high);
            final under = Duration(microseconds: low);
            expect(batchLimits(at)!.lock, greaterThanOrEqualTo(_ms(1)));
            expect(batchLimits(under), isNull);

            // A frozen clock keeps the remainder exact.
            final frozen = Duration.zero;
            Duration still() => frozen;
            final pool = _Pool(
              'write',
              open,
              timer: (_, _) => _NoTimer(),
            );
            final ran = await pool.places.run(
              CallDeadline(still, at),
              (tx) => tx.query(personWrite()),
            );
            stdout.writeln('MA20f boundary run: ${ran.runtimeType}');
            expect(pool.batches, hasLength(1));
            expect(pool.batches.single, contains('lock='));
            final lock = RegExp(
              r'lock=(\d+)ms',
            ).firstMatch(pool.batches.single)!;
            expect(int.parse(lock[1]!), greaterThanOrEqualTo(1));

            final before = pool.batches.length;
            final refused = await pool.places.run(
              CallDeadline(still, under),
              (tx) => tx.query(personWrite()),
            );
            final error = (refused as TxRolledBack).error;
            expect(error, isA<DeadlineReached>());
            expect((error as DeadlineReached).stage, 'limits');
            // Nothing was sent.
            expect(pool.batches, hasLength(before));
          },
        );
      });
    },
  );
}
