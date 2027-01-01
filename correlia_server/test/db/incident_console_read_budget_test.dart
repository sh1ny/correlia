@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/src/console/incident_console_reader.dart';
import 'package:correlia_server/src/console/incident_read_budget.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/team_fixture.dart';

Matcher _failure(String code) => throwsA(
  isA<IncidentConsoleException>().having((e) => e.code, 'code', code),
);

void main() {
  withServerpod(
    'incident read budget',
    (builder, _) {
      test('cf25_competing_reads_get_a_bounded_busy_result', () async {
        final session = builder.build();
        addTearDown(session.close);
        final budget = IncidentReadBudget(elapsedForTest: () => Duration.zero);
        final admitted = Completer<void>();
        final release = Completer<void>();
        var active = 0;
        Future<bool> read() => budget.run(session, (sql) async {
          if (++active == 2) admitted.complete();
          await release.future;
          return (await sql.query(
                "SELECT current_setting('transaction_read_only')",
              )).single[0] ==
              'on';
        });
        final reads = Future.wait([read(), read()]);
        try {
          await Future.any([admitted.future, reads]);
          await expectLater(read(), _failure('console_read_busy'));
          expect(active, 2);
        } finally {
          release.complete();
          expect(await reads, [true, true]);
        }
        expect(await read(), isTrue);
      });

      for (final (name, text, group)
          in <(String, String?, ConsoleIncidentGroup?)>[
            ('SG11 Quiet and saturated searches', 'db', null),
            ('SG11-G Quiet and busy grouped reads', null, .owner),
          ]) {
        test(name, () async {
          final session = builder.build();
          addTearDown(session.close);
          await IncidentHarness.reset(session);
          final person = teamReader(await addReader(session));
          var elapsed = Duration.zero;
          final budget = IncidentReadBudget(elapsedForTest: () => elapsed);
          final query = ConsoleIncidentQuery(
            status: .all,
            severity: .any,
            sort: .severity,
            q: text,
            group: group,
          );
          final admitted = Completer<void>();
          final release = Completer<void>();
          var active = 0;
          Future<ConsoleIncidentSnapshot> search() => budget.run(
            session,
            (sql) async {
              if (++active == 2) admitted.complete();
              await release.future;
              return IncidentConsoleReader(sql, person).snapshot(query);
            },
          );
          final expired = [
            for (var n = 0; n < 2; n++)
              expectLater(search(), _failure('console_read_failed')),
          ];
          await admitted.future;
          await expectLater(search(), _failure('console_read_busy'));
          expect(active, 2);
          elapsed = const Duration(seconds: 2);
          release.complete();
          await Future.wait(expired);
          elapsed = Duration.zero;
          final found = await search();
          expect(found.matchedOpen, 0);
          expect(found.summaryMatches, isEmpty);
          expect(found.groupCounts, group == null ? isNull : isEmpty);
        });
      }

      test('NF12 Two places and one deadline', () async {
        final session = builder.build();
        addTearDown(session.close);
        await IncidentHarness.reset(session);
        final person = teamReader(await addReader(session));
        var elapsed = Duration.zero;
        final budget = IncidentReadBudget(elapsedForTest: () => elapsed);
        var started = 0;
        Future<Object> held(
          Future<Object> Function(IncidentConsoleReader) read,
          Completer<void> entered,
          Future<void> release,
        ) => budget.run(session, (sql) async {
          started++;
          entered.complete();
          await release;
          return read(IncidentConsoleReader(sql, person));
        });
        Future<Object> menu(IncidentConsoleReader r) =>
            r.choices(.team, 'leak');
        Future<Object> list(IncidentConsoleReader r) => r.snapshot();

        for (final (second, third) in [(list, menu), (menu, list)]) {
          final entered = [Completer<void>(), Completer<void>()];
          final release = Completer<void>();
          started = 0;
          final first = held(list, entered[0], release.future);
          final last = held(second, entered[1], release.future);
          try {
            await Future.wait(entered.map((e) => e.future));
            await expectLater(
              held(third, Completer(), release.future),
              _failure('console_read_busy'),
            );
            expect(started, 2);
          } finally {
            release.complete();
            await Future.wait([first, last]);
          }
        }

        // An expired menu keeps its place until the driver settles.
        final entered = [Completer<void>(), Completer<void>()];
        final releases = [Completer<void>(), Completer<void>()];
        final expired = expectLater(
          held(menu, entered[0], releases[0].future),
          throwsA(
            isA<IncidentConsoleException>()
                .having((e) => e.code, 'code', 'console_read_failed')
                .having((e) => '$e', 'text', isNot(contains('leak'))),
          ),
        );
        final other = held(list, entered[1], releases[1].future);
        await Future.wait(entered.map((e) => e.future));
        elapsed = const Duration(seconds: 2);
        await expectLater(
          held(menu, Completer(), releases[0].future),
          _failure('console_read_busy'),
        );
        releases[0].complete();
        await expired;
        elapsed = Duration.zero;
        final found =
            await held(menu, Completer(), releases[0].future)
                as ConsoleNameResult;
        expect([...found.items, found.more], [false]);
        releases[1].complete();
        await other;
      });

      test('cf26_the_read_deadline_closes_its_transaction', () async {
        final reader = builder.build();
        final writer = builder.build();
        addTearDown(reader.close);
        addTearDown(writer.close);
        var elapsed = Duration.zero;
        final budget = IncidentReadBudget(elapsedForTest: () => elapsed);
        final entered = Completer<void>();
        final returns = Completer<void>();
        await writer.db.unsafeExecute(
          'CREATE TABLE incident_budget_fixture (id integer PRIMARY KEY)',
        );
        final pending = budget.run(reader, (sql) async {
          final rows = await sql.query(
            'SELECT id FROM incident_budget_fixture',
          );
          expect(rows, isEmpty);
          entered.complete();
          await returns.future;
          return (await sql.query(
            'SELECT id FROM incident_budget_fixture',
          )).single[0];
        });
        final rejection = expectLater(pending, _failure('console_read_failed'));
        try {
          await Future.any([entered.future, rejection]);
          await writer.db.unsafeExecute(
            'INSERT INTO incident_budget_fixture VALUES (17)',
          );
          elapsed = const Duration(seconds: 2);
        } finally {
          returns.complete();
          await rejection;
        }
        elapsed = Duration.zero;
        expect(
          await budget.run(
            reader,
            (sql) async => (await sql.query(
              'SELECT id FROM incident_budget_fixture',
            )).single[0],
          ),
          17,
        );
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
