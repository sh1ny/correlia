@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';

import 'package:correlia_server/src/console/incident_console_reader.dart';
import 'package:correlia_server/src/console/incident_read_budget.dart';
import 'package:correlia_server/src/feed/feed_cursor.dart';
import 'package:correlia_server/src/feed/feed_reader.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/people/team_access.dart';
import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../support/team_fixture.dart';

Future<int> _alert(
  Session session,
  String name, {
  String severity = 'warning',
}) async {
  final rows = await session.db.unsafeQuery('''
INSERT INTO alerts (tenant, fingerprint, status, severity, summary, "sourceInstance", "firingSince",
 "fenceEffectiveSeconds", "fenceEffectiveNanos", "fenceObservedSeconds", "fenceObservedNanos",
 "fenceEventId", "lastObservedAt", version, "createdAt", "updatedAt")
VALUES ('test', @name, 'firing', @severity, @name, 'test', now(), 0, 0, 0, 0,
 '00000000-0000-4000-8000-000000000001', now(), 1, now(), now()) RETURNING id
''', parameters: QueryParameters.named({'name': name, 'severity': severity}));
  return rows.single[0] as int;
}

Future<void> _activity(
  Session session,
  int id, {
  Transaction? transaction,
  int version = 1,
}) async {
  await session.db.unsafeExecute(
    '''
INSERT INTO activity (occurred_at, entity_kind, entity_id, entity_version, change_kind, actor_kind)
VALUES (now(), 'alert', @id, @version, 'created', 'pipeline')
''',
    parameters: QueryParameters.named({'id': id, 'version': version}),
    transaction: transaction,
  );
}

/// Adds an incident that reached its threshold, of [team] or of none.
Future<int> _incident(Session session, [String? team]) async {
  final rows = await session.db.unsafeQuery('''
INSERT INTO incidents(tenant,rule_id,group_digest,lock_key,display_parts,status,
  admission_open,opened_seconds,opened_nanos,snapshot_id,threshold_unit,
  threshold_count,reopen_seconds,version,crossed_version,crossed_seconds,
  crossed_nanos,created_at,updated_at)
VALUES ('default','r',gen_random_uuid()::text,1,'[]','open',true,0,0,'legacy',
  'observations',1,0,1,1,0,0,now(),now()) RETURNING id''');
  final id = rows.single[0] as int;
  if (team != null) await session.db.unsafeExecute(teamIncident(id, team));
  return id;
}

/// Adds a viewer of the red team.
Future<PersonRow> _member(Session session) async {
  final person = await addReader(session);
  await session.db.unsafeExecute(teamGrant(person.id!, 'red', 'viewer'));
  return person;
}

/// One page of either feed: the versions of its entries and its paging facts.
typedef _Page = ({String ids, bool more, bool held, String cursor});

/// The feed of alerts or of incidents, with one [shown] and one [hidden] row.
final class _Feed {
  _Feed._(this.kind, this.shown, this.hidden, this.page);

  final String kind;
  final int shown;
  final int hidden;
  final Future<_Page> Function(TeamReader, String cursor, int limit) page;

  /// Both feeds of [session]. The hidden rows belong to the red team.
  static Future<List<_Feed>> both(Session session) async {
    final alert = await _alert(session, 'hidden');
    await session.db.unsafeExecute(
      "INSERT INTO team VALUES ('red','Red') ON CONFLICT DO NOTHING",
    );
    await session.db.unsafeExecute(
      "UPDATE alerts SET team_id='red' WHERE id=$alert",
    );
    return [
      _Feed._('alert', await _alert(session, 'shown'), alert, (
        caller,
        cursor,
        limit,
      ) async {
        final page = await FeedReader(session).feed(caller, cursor, limit);
        return (
          ids: page.entries.map((e) => e.entityVersion).join(' '),
          more: page.more,
          held: page.heldBack,
          cursor: page.nextCursor,
        );
      }),
      _Feed._(
        'incident',
        await _incident(session),
        await _incident(session, 'red'),
        (caller, cursor, limit) async {
          final page =
              await IncidentReadBudget(
                elapsedForTest: () => Duration.zero,
              ).run(
                session,
                (sql) => IncidentConsoleReader(
                  sql,
                  caller,
                ).feed(FeedCursor.parse(cursor), limit),
              );
          return (
            ids: page.entries.map((e) => e.incidentVersion).join(' '),
            more: page.more,
            held: page.heldBack,
            cursor: page.window.cursor,
          );
        },
      ),
    ];
  }

  /// Writes one entry per version in one transaction. A negative version marks
  /// an entry about the hidden row.
  Future<void> write(
    Session session,
    Iterable<int> versions, {
    Transaction? transaction,
  }) => session.db.unsafeExecute(
    '''
INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
SELECT now(),@kind,CASE WHEN v>0 THEN $shown ELSE $hidden END,abs(v),'opened','pipeline'
FROM unnest(@versions::int[]) WITH ORDINALITY u(v,n) ORDER BY n''',
    parameters: QueryParameters.named({
      'kind': kind,
      'versions': versions.toList(),
    }),
    transaction: transaction,
  );
}

Future<void> _awaitReadable(Session session) async {
  // xmin covers the entire cluster, including other tests' isolated databases.
  // Only the test's timeout ends this wait.
  while (true) {
    final rows = await session.db.unsafeQuery('''
SELECT NOT EXISTS (
  SELECT 1 FROM activity
  WHERE txid >= pg_snapshot_xmin(pg_current_snapshot())
)
''');
    if (rows.single[0] as bool) return;
  }
}

void main() {
  withServerpod(
    'change feed',
    (builder, _) {
      late TeamReader caller;

      setUp(() async {
        final session = builder.build();
        await initializeIngestSchema(session);
        await session.db.unsafeExecute('DELETE FROM activity');
        await session.db.unsafeExecute('DELETE FROM alerts');
        caller = teamReader(await addReader(session));
      });

      test('ui_3a_late_committing_transaction_never_skipped', () async {
        final a = builder.build();
        final b = builder.build();
        final reader = FeedReader(builder.build());
        final firstId = await _alert(a, 'a');
        final secondId = await _alert(b, 'b');
        final initial = await reader.snapshot(caller);
        final written = Completer<void>();
        final release = Completer<void>();
        final pending = a.db.transaction((tx) async {
          await _activity(a, firstId, transaction: tx);
          written.complete();
          await release.future;
        });
        try {
          await written.future;
          await _activity(b, secondId);
          final before = await reader.feed(caller, initial.cursor, 100);
          expect(before.entries, isEmpty);
          expect(before.heldBack, isTrue);
        } finally {
          release.complete();
          await pending;
        }
        await _awaitReadable(b);
        final after = await reader.feed(caller, initial.cursor, 100);
        expect(after.entries.map((e) => e.entityId), [firstId, secondId]);
        expect(
          (await reader.feed(caller, after.nextCursor, 100)).entries,
          isEmpty,
        );
      });

      test('page_limit', () async {
        final session = builder.build();
        final reader = FeedReader(session);
        final cursor = (await reader.snapshot(caller)).cursor;
        final ids = <int>[];
        for (var i = 0; i < 3; i++) {
          final id = await _alert(session, 'page$i');
          ids.add(id);
          await _activity(session, id);
        }
        await _awaitReadable(session);
        final first = await reader.feed(caller, cursor, 2);
        expect(first.entries.map((e) => e.entityId), ids.take(2));
        expect(first.more, isTrue);
        final second = await reader.feed(caller, first.nextCursor, 2);
        expect(second.entries.map((e) => e.entityId), ids.skip(2));
        expect(second.more, isFalse);
      });

      test('malformed_cursor', () async {
        final reader = FeedReader(builder.build());
        await expectLater(
          reader.feed(caller, 'bad', 10),
          throwsA(isA<InvalidCursorException>()),
        );
        await expectLater(
          reader.feed(caller, 'v1.18446744073709551615.0', 10),
          throwsA(isA<InvalidCursorException>()),
        );
      });

      test('snapshot_cursor_on_empty_ledger', () async {
        final session = builder.build();
        final reader = FeedReader(session);
        final snapshot = await reader.snapshot(caller);
        await session.db.unsafeExecute('SELECT pg_current_xact_id()');
        final page = await reader.feed(caller, snapshot.cursor, 10);
        expect(page.entries, isEmpty);
        expect(
          (await reader.feed(caller, page.nextCursor, 10)).entries,
          isEmpty,
        );
      });

      test('change_committed_during_snapshot', () async {
        final session = builder.build();
        final reader = FeedReader(builder.build());
        final id = await _alert(session, 'during');
        final written = Completer<void>();
        final release = Completer<void>();
        final pending = session.db.transaction((tx) async {
          await session.db.unsafeExecute(
            "UPDATE alerts SET status = 'resolved', version = 2 WHERE id = @id",
            parameters: QueryParameters.named({'id': id}),
            transaction: tx,
          );
          await _activity(session, id, transaction: tx);
          written.complete();
          await release.future;
        });
        late String cursor;
        try {
          await written.future;
          cursor = (await reader.snapshot(caller)).cursor;
        } finally {
          release.complete();
          await pending;
        }
        await _awaitReadable(session);
        expect(
          (await reader.feed(
            caller,
            cursor,
            10,
          )).entries.map((e) => e.entityId),
          [
            id,
          ],
        );
      });

      test('repeated_change_in_snapshot_and_feed', () async {
        final blocker = builder.build();
        final writer = builder.build();
        final reader = FeedReader(builder.build());
        final started = Completer<void>();
        final release = Completer<void>();
        final pending = blocker.db.transaction((tx) async {
          await blocker.db.unsafeQuery(
            'SELECT pg_current_xact_id()',
            transaction: tx,
          );
          started.complete();
          await release.future;
        });
        late String cursor;
        late int id;
        try {
          await started.future;
          id = await _alert(writer, 'repeat');
          await _activity(writer, id);
          final snapshot = await reader.snapshot(caller);
          expect(snapshot.alerts.single.version, 1);
          cursor = snapshot.cursor;
          await writer.db.unsafeExecute(
            'UPDATE alerts SET status = \'resolved\', version = 2 WHERE id = @id',
            parameters: QueryParameters.named({'id': id}),
          );
          await _activity(writer, id, version: 2);
        } finally {
          release.complete();
          await pending;
        }
        await _awaitReadable(writer);
        final page = await reader.feed(caller, cursor, 10);
        expect(page.entries.map((e) => e.entityVersion), [1, 2]);
        expect(page.alerts.single.status, 'resolved');
        expect(page.alerts.single.version, 2);
      });

      test('snapshot_bound_exceeded', () async {
        final session = builder.build();
        for (var i = 0; i < 501; i++) {
          await _alert(
            session,
            'bound$i',
            severity: i == 500 ? 'critical' : 'warning',
          );
        }
        final snapshot = await FeedReader(session).snapshot(caller);
        expect(snapshot.alerts, hasLength(500));
        expect(snapshot.omittedCount, 1);
        expect(snapshot.alerts.first.severity, 'critical');
      });

      test('LV3 Hidden gaps and a full final page', () async {
        final session = builder.build();
        for (final feed in await _Feed.both(session)) {
          Future<_Page> page(String cursor, int limit) =>
              feed.page(caller, cursor, limit);
          await session.db.unsafeExecute('DELETE FROM activity');
          await feed.write(session, [-1, 2, -3, 4]);
          await feed.write(session, [-5]);
          await feed.write(session, [6, -7]);
          await _awaitReadable(session);
          final [last, end] = (await session.db.unsafeQuery(
            'SELECT max(txid)::text,max(id) FILTER(WHERE entity_version=6)::text '
            'FROM activity',
          )).single.map((value) => BigInt.parse(value as String)).toList();

          // The smallest limit is one. Every page continues after its last
          // entry, whether or not there is another.
          var cursor = 'v1.0.0';
          for (final (version, more) in [(2, true), (4, true), (6, false)]) {
            final one = await page(cursor, 0);
            expect((one.ids, one.more, one.held), ('$version', more, false));
            expect((await page(cursor, 1)).cursor, one.cursor);
            cursor = one.cursor;
          }
          final full = await page('v1.0.0', 3);
          expect((full.ids, full.more), ('2 4 6', false));
          expect(full.cursor, cursor);
          expect(cursor, 'v1.$last.$end');

          // A page with room left goes past the hidden rest.
          final team = teamReader(await _member(session));
          for (final after in [cursor, 'v1.0.0']) {
            final short = await page(after, 200);
            expect(short.ids, after == cursor ? '' : '2 4 6');
            expect((short.more, short.held), (false, false));
            final next = FeedCursor.parse(short.cursor);
            expect(next.txid, greaterThan(last));
            expect(next.id, BigInt.zero);
            // Even a person who may read them gets none of what was passed.
            expect((await feed.page(team, short.cursor, 200)).ids, isEmpty);
          }
          expect((await feed.page(team, 'v1.0.0', 200)).ids, '1 2 3 4 5 6 7');

          await session.db.unsafeExecute(
            'DELETE FROM activity WHERE entity_id=${feed.shown}',
          );
          final none = await page('v1.0.0', 1);
          expect((none.ids, none.more, none.held), ('', false, false));
          expect(FeedCursor.parse(none.cursor).txid, greaterThan(last));

          await feed.write(session, [
            for (var n = 1; n <= 1001; n++) ...[-n, n],
          ]);
          await _awaitReadable(session);
          final most = await page(none.cursor, 1001);
          expect(most.ids, [for (var n = 1; n <= 1000; n++) n].join(' '));
          expect(most.more, isTrue);
          expect((await page(most.cursor, 1001)).ids, '1001');
        }
      });

      test('LV4 A blocker and a quiet team', () async {
        final session = builder.build();
        final blocker = builder.build();
        for (final feed in await _Feed.both(session)) {
          await session.db.unsafeExecute('DELETE FROM activity');
          final started = Completer<BigInt>();
          final release = Completer<void>();
          final pending = blocker.db.transaction((tx) async {
            final rows = await blocker.db.unsafeQuery(
              'SELECT pg_current_xact_id()::text',
              transaction: tx,
            );
            started.complete(BigInt.parse(rows.single[0] as String));
            await release.future;
            await feed.write(blocker, [-1, 2], transaction: tx);
          });
          late String cursor;
          try {
            final held = await started.future;
            await feed.write(session, [-3]);
            for (final waits in [false, true]) {
              if (waits) await feed.write(session, [4, -5]);
              final page = await feed.page(caller, 'v1.0.0', 200);
              expect((page.ids, page.more), ('', false));
              expect(page.held, waits);
              cursor = page.cursor;
              expect(FeedCursor.parse(cursor).txid, lessThanOrEqualTo(held));
            }
          } finally {
            release.complete();
            await pending;
          }
          await _awaitReadable(session);
          final after = await feed.page(caller, cursor, 200);
          expect((after.ids, after.more, after.held), ('2 4', false, false));
          expect((await feed.page(caller, after.cursor, 200)).ids, isEmpty);
        }
        expect(FeedWakeUp().toJson().keys, ['__className__']);
      });

      test('LV9 Stable across calls and processes', () async {
        final session = builder.build();
        final person = await addReader(session);
        final other = await addReader(session);
        await _activity(session, await _alert(session, 'listed'));
        await _awaitReadable(session);

        /// The stamp on which all serialized list replies to [reader] agree.
        Future<Object?> stamp(PersonRow reader) async {
          final caller = teamReader(reader);
          final alerts = FeedReader(session);
          Future<T> incidents<T>(
            Future<T> Function(IncidentConsoleReader) read,
          ) => IncidentReadBudget(elapsedForTest: () => Duration.zero).run(
            session,
            (sql) => read(IncidentConsoleReader(sql, caller)),
          );
          final full = await alerts.snapshot(caller);
          final stamps = {
            for (final reply in [
              full.toJson(),
              (await alerts.feed(caller, 'v1.0.0', 10)).toJson(),
              (await alerts.feed(caller, full.cursor, 10)).toJson(),
              (await incidents((r) => r.snapshot())).toJson(),
              (await incidents(
                (r) => r.feed(FeedCursor.parse('v1.0.0'), 10),
              )).window.toJson(),
            ])
              reply['accessStamp'],
          };
          expect(stamps, hasLength(1));
          return stamps.single;
        }

        String expected(PersonRow person, String role, String teams) => sha256
            .convert(utf8.encode('["${person.id}","$role",[$teams]]'))
            .toString()
            .substring(0, 32);
        Future<void> become(Map<String, String> roles) async {
          await session.db.unsafeExecute('DELETE FROM team_member');
          for (final MapEntry(key: team, value: role) in roles.entries) {
            await session.db.unsafeExecute(teamGrant(person.id!, team, role));
          }
        }

        final none = await stamp(person);
        expect(none, expected(person, 'viewer', ''));
        expect(await stamp(other), isNot(none));

        // Byte order puts the hyphen first. Most language orders skip it.
        await become({'ab': 'viewer', 'a-c': 'operator', 'B': 'viewer'});
        final teams = await stamp(person);
        expect(
          teams,
          expected(
            person,
            'viewer',
            '["B","viewer"],["a-c","operator"],["ab","viewer"]',
          ),
        );
        await become({'B': 'viewer', 'a-c': 'operator', 'ab': 'viewer'});
        await session.db.unsafeExecute("UPDATE team SET name='renamed'");
        await session.db.unsafeExecute(teamGrant(other.id!, 'new', 'viewer'));
        await session.db.unsafeExecute('DELETE FROM alerts');
        expect(await stamp(person), teams);

        final seen = {none, teams};
        await become({'a-c': 'operator', 'ab': 'viewer'});
        expect(seen.add(await stamp(person)), isTrue);
        await become({'a-c': 'viewer', 'ab': 'viewer'});
        expect(seen.add(await stamp(person)), isTrue);
        await session.db.unsafeExecute(
          "UPDATE person SET role='incidentOperator' WHERE id='${person.id}'",
        );
        expect(seen.add(await stamp(person)), isTrue);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
