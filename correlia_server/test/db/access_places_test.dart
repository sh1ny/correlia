@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:correlia_server/src/access/access_pool.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/pg_places.dart';
import 'package:correlia_server/src/ingest/icinga2/stream/database.dart';
import 'package:postgres/postgres.dart' as pg;
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';

Duration _ms(int ms) => Duration(milliseconds: ms);

/// A process clock and deadline timers the test moves by hand.
final class _Clock {
  Duration now = Duration.zero;
  final _timers = <(Duration, void Function(), _Handle)>[];

  Duration call() => now;

  PlaceTimer timer(Duration delay, void Function() fire) {
    final handle = _Handle();
    _timers.add((now + delay, fire, handle));
    return handle;
  }

  void advance(Duration by) {
    now += by;
    for (final (at, fire, handle) in _timers.toList()) {
      if (at <= now && !handle.cancelled) {
        handle.cancelled = true;
        fire();
      }
    }
  }
}

final class _Handle implements PlaceTimer {
  bool cancelled = false;

  @override
  void cancel() => cancelled = true;
}

void main() {
  withServerpod(
    'access places on Correlia connections (D28)',
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
    (sessionBuilder, endpoints) {
      late pg.Connection observer;
      late ConnectionOpener open;
      late _Clock clock;
      late List<(String, int)> events;
      late PgPlaces places;

      setUpAll(() async {
        final pod = sessionBuilder.build().serverpod;
        final endpoint = await StreamDatabaseEndpoint.resolve(pod);
        open = placeOpener(endpoint.endpoint, endpoint.sslMode);
        observer = await open();
        await observer.execute(
          'DROP TABLE IF EXISTS access_places_probe; '
          'CREATE TABLE access_places_probe (id int PRIMARY KEY, note text)',
          queryMode: pg.QueryMode.simple,
        );
      });

      tearDownAll(() async {
        await observer.execute('DROP TABLE IF EXISTS access_places_probe');
        await observer.close();
      });

      setUp(() async {
        await observer.execute('TRUNCATE access_places_probe');
        clock = _Clock();
        events = [];
        places = PgPlaces(
          'test',
          1,
          open,
          timer: clock.timer,
          // The backend's life; each batch's limits are checked apart.
          onEvent: (what, pid) {
            if (!what.startsWith('batch ')) events.add((what, pid));
          },
        );
      });

      tearDown(() async {
        // Ends any connection a test left on its place.
        final pids = {for (final (_, pid) in events) pid};
        for (final pid in pids) {
          await observer.execute(
            'SELECT pg_terminate_backend($pid) '
            'FROM pg_stat_activity WHERE pid = $pid',
          );
        }
      });

      Future<bool> backendGone(int pid) async {
        // Waits on the server, at most 5 s, for the backend to end.
        final row = await observer.execute('''
          SELECT gone FROM (
            -- n in the subquery makes it run again for every row.
            SELECT NOT EXISTS (SELECT 1 FROM pg_stat_activity
              WHERE pid = $pid AND n > 0) AS gone, n
            FROM generate_series(1, 100) n,
              LATERAL (SELECT pg_sleep(0.05)) wait
          ) polled WHERE gone ORDER BY n LIMIT 1
        ''');
        return row.isNotEmpty;
      }

      Future<int> rows() async =>
          (await observer.execute(
                'SELECT count(*)::int FROM access_places_probe',
              )).single[0]!
              as int;

      test(
        'commits, installs limits, decodes results and inlines values',
        () async {
          final deadline = CallDeadline(clock.call, _ms(5000));
          final result = await places.run(deadline, (tx) async {
            await tx.query(
              'INSERT INTO access_places_probe VALUES (@id, @note)',
              {'id': 1, 'note': "it's -- not a comment"},
            );
            return tx.query(
              '''
            SELECT note, '\\x00ff'::bytea, ARRAY[1, 2]::int8[],
              current_setting('statement_timeout'),
              current_setting('lock_timeout'),
              current_setting('idle_in_transaction_session_timeout'),
              current_setting('client_connection_check_interval')
            FROM access_places_probe WHERE id = @id
          ''',
              {'id': 1},
            );
          });
          final committed = result as TxCommitted<List<List<Object?>>>;
          final row = committed.value.single;
          expect(row[0], "it's -- not a comment");
          expect(row[1], Uint8List.fromList([0, 255]));
          expect(row[2], [1, 2]);
          // 5000 ms left, the idle limit of the first batch already in force.
          expect(row.sublist(3), ['3500ms', '3499ms', '500ms', '100ms']);
          expect(await rows(), 1);
          expect(events.map((e) => e.$1), ['open', 'checkout', 'return']);
        },
      );

      test(
        'a lock wait ends at its limit and the connection is discarded',
        () async {
          await observer.execute('BEGIN');
          await observer.execute(
            'INSERT INTO access_places_probe VALUES (2, NULL)',
          );
          try {
            final deadline = CallDeadline(clock.call, _ms(1000));
            final result = await places.run(
              deadline,
              (tx) => tx.query('LOCK TABLE access_places_probe'),
            );
            final error = (result as TxRolledBack).error;
            expect(error, isA<pg.ServerException>());
            expect((error as pg.ServerException).code, '55P03');
          } finally {
            await observer.execute('ROLLBACK');
          }
          // D28: a connection whose transaction a limit ended never
          // returns to the pool, so the next call opens another backend.
          final again = await places.run(
            CallDeadline(clock.call, _ms(1000)),
            (tx) => tx.query('SELECT 1'),
          );
          expect(again, isA<TxCommitted<List<List<Object?>>>>());
          expect(events.map((e) => e.$1), [
            'open',
            'checkout',
            'discard',
            'open',
            'checkout',
            'return',
          ]);
          expect({for (final (_, pid) in events) pid}, hasLength(2));
          expect(await backendGone(events.first.$2), isTrue);
        },
      );

      test(
        'a statement that its limit ends discards the connection, even when '
        'the body goes on',
        () async {
          final deadline = CallDeadline(clock.call, _ms(1000));
          final result = await places.run(deadline, (tx) async {
            try {
              // The statement limit (about 700 ms here) ends it first.
              await tx.query('SELECT pg_sleep(5)');
            } on pg.ServerException catch (error) {
              expect(error.code, '57014');
            }
          });
          expect(result, isA<TxRolledBack<void>>());
          expect(events.map((e) => e.$1), ['open', 'checkout', 'discard']);
          expect(await backendGone(events.first.$2), isTrue);
        },
      );

      test('the deadline discards a connection in a statement', () async {
        // An hour, so neither the statement nor its limit ends on its own
        // however slowly the backend starts.
        final deadline = CallDeadline(clock.call, _ms(3600000));
        final result = places.run(
          deadline,
          (tx) => tx.query('SELECT pg_sleep(3600)'),
        );
        var finished = false;
        unawaited(result.whenComplete(() => finished = true));
        // The statement is on the server once its backend shows it; the
        // check repeats until then, with no bound of its own, unless the
        // call ends first and the checks below show why.
        while (!finished &&
            (await observer.execute('''
          SELECT count(*) FROM pg_stat_activity
          WHERE query LIKE '%pg_sleep(3600)%' AND pid <> pg_backend_pid()
        ''')).single[0] ==
                0) {
          await observer.execute('SELECT pg_sleep(0.05)');
        }
        clock.advance(_ms(3600000));
        final error = (await result as TxRolledBack).error;
        expect(error, isA<DeadlineReached>());
        expect((error as DeadlineReached).stage, 'statement');
        expect(events.map((e) => e.$1), ['open', 'checkout', 'discard']);
        expect(places.discards, 1);
        expect(await backendGone(events.first.$2), isTrue);
      });

      test(
        'a transaction stalled between statements ends at the deadline',
        () async {
          final deadline = CallDeadline(clock.call, _ms(1000));
          final stall = Completer<void>();
          final inserted = Completer<void>();
          final result = places.run(deadline, (tx) async {
            await tx.query('INSERT INTO access_places_probe VALUES (5, NULL)');
            inserted.complete();
            await stall.future;
            await tx.query('INSERT INTO access_places_probe VALUES (6, NULL)');
          });
          await inserted.future;
          clock.advance(_ms(1000));
          final error =
              (await result.timeout(const Duration(seconds: 5)) as TxRolledBack)
                  .error;
          expect((error as DeadlineReached).stage, 'work');
          expect(events.map((e) => e.$1), ['open', 'checkout', 'discard']);
          expect(await backendGone(events.first.$2), isTrue);
          // The late body cannot send its next statement.
          stall.complete();
          await pumpEventQueue();
          expect(await rows(), 0);
        },
      );

      test('a deadline passed before COMMIT rolls back by discard', () async {
        final deadline = CallDeadline(clock.call, _ms(1000));
        final result = await places.run(deadline, (tx) async {
          await tx.query('INSERT INTO access_places_probe VALUES (3, NULL)');
          clock.now += _ms(1000);
        });
        final error = (result as TxRolledBack).error;
        expect((error as DeadlineReached).stage, 'commit');
        expect(events.map((e) => e.$1), ['open', 'checkout', 'discard']);
        expect(await backendGone(events.first.$2), isTrue);
        expect(await rows(), 0);
      });

      test('too little time left sends nothing', () async {
        await places.run(
          CallDeadline(clock.call, _ms(1000)),
          (tx) => tx.query('SELECT 1'),
        );
        final deadline = CallDeadline(clock.call, _ms(4));
        final result = await places.run(deadline, (tx) async {
          await tx.query('INSERT INTO access_places_probe VALUES (4, NULL)');
        });
        final error = (result as TxRolledBack).error;
        expect((error as DeadlineReached).stage, 'limits');
        expect(await rows(), 0);
        // Nothing was begun, so the connection stays in use.
        expect(events.last.$1, 'return');
        expect({for (final (_, pid) in events) pid}, hasLength(1));
      });
    },
  );
}
