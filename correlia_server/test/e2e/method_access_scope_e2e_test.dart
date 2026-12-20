@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:convert';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/src/access/access_grant.dart';
import 'package:correlia_server/src/incident/incident_operator_repository.dart'
    show OperatorReceiptPath;
import 'package:test/test.dart';

import '../support/incident_fixture.dart';
import '../support/incident_operator_pipeline.dart';
import '../support/incident_pipeline.dart';
import '../support/operator_scope.dart';

// The scope comes from the test fallback the access grant reads in test
// run mode, which every reader and action of the incident family uses as
// it would a check's allow.

/// The three ways a request reaches a stored receipt.
const _paths = [
  OperatorReceiptPath.lookup,
  OperatorReceiptPath.relookup,
  OperatorReceiptPath.insertConflict,
];

/// Expects [answer] to be the bare `not_found` refusal, which names nothing.
void _notFound(Object answer, String reason) {
  expect(answer, isA<IncidentOperatorException>(), reason: reason);
  final fields = (answer as IncidentOperatorException).toJson()
    ..remove('__className__');
  expect(fields, {'code': 'not_found'}, reason: reason);
}

/// The answer of [call], or the error it ended with.
Future<Object> _settle(Future<Object> call) =>
    call.then<Object>((value) => value, onError: (Object error) => error);

void main() {
  test('MA5c a replayed result outside the scope', () async {
    final f = await scopeIncidents(members: 8);
    final [s, b, c, d] = await f.ids();
    var key = 0;
    var instant = 3;
    for (final path in _paths) {
      for (final same in [true, false]) {
        final reason = '${path.name}, ${same ? 'same' : 'changed'} inputs';
        final [first, second, ...] = await alertsOf(f, s);
        final writer = {...await f.request(s, ++key), 'alertId': '$first'};
        final request = {...writer, if (!same) 'alertId': '$second'};
        final met = await meetReceipt(
          f,
          path,
          writer: ('split', writer),
          request: ('split', request),
          scope: Covering((id) => id == s),
          instant: instant,
        );
        instant += 2;
        final n = int.parse(met.written.relatedIncidentId!);
        _notFound(met.answer, reason);
        expect(met.paths.last, path, reason: reason);
        // Control: a scope that holds N too gives the usual answer.
        AccessGrant.fallbackForTest = Covering((id) => id == s || id == n);
        final control = await _settle(f.action('split', request));
        AccessGrant.fallbackForTest = null;
        if (same) {
          expect(
            (control as IncidentActionResult).toJson(),
            met.written.toJson(),
            reason: reason,
          );
        } else {
          expect(
            control,
            isA<IncidentOperatorException>().having(
              (e) => e.code,
              'code',
              'idempotency_conflict',
            ),
            reason: reason,
          );
        }
      }
    }

    // Requests that name an incident outside the scope stop before any
    // receipt lookup.
    final paths = tracePaths(f);
    for (final (name, args, left) in [
      (
        'merge',
        {
          ...await f.request(b, ++key),
          'targetIncidentId': '$c',
          'targetExpectedVersion': '${await f.version(c)}',
        },
        c,
      ),
      (
        'link',
        {
          ...await f.request(c, ++key),
          'relatedIncidentId': '$d',
          'relatedExpectedVersion': '${await f.version(d)}',
        },
        d,
      ),
      ('addNote', {...await f.request(d, ++key), 'body': 'private'}, d),
    ]) {
      AccessGrant.fallbackForTest = Covering((id) => id != left);
      _notFound(await _settle(f.action(name, args)), name);
    }
    expect(paths, isEmpty);
  });

  test('MA5e a reused request id across methods', () async {
    final f = await scopeIncidents(others: ['b', 'c', 'd', 'e', 'f']);
    final ids = await f.ids();
    var instant = 3;
    for (final (i, path) in _paths.indexed) {
      final (a, b) = (ids[2 * i], ids[2 * i + 1]);
      final r = i + 1;
      final merge = {
        ...await f.request(a, r),
        'targetIncidentId': '$b',
        'targetExpectedVersion': '${await f.version(b)}',
      };
      final acknowledge = await f.request(a, r);
      final met = await meetReceipt(
        f,
        path,
        writer: ('merge', merge),
        request: ('acknowledge', acknowledge),
        scope: Covering((id) => id == a),
        instant: instant,
      );
      instant += 2;
      expect(met.written.relatedIncidentId ?? met.written.incidentId, '$b');
      _notFound(met.answer, path.name);
      expect(met.paths.last, path, reason: path.name);
      // Control: with the scope all the stored merge is a conflict.
      expect(
        await _settle(f.action('acknowledge', acknowledge)),
        isA<IncidentOperatorException>().having(
          (e) => e.code,
          'code',
          'idempotency_conflict',
        ),
        reason: path.name,
      );
    }
  });

  test('MA5d a partial scope fails closed', () async {
    final f = await OperatorPipeline.open();
    addTearDown(() => AccessGrant.fallbackForTest = null);
    f.runtime.incidentElapsedForTest = () => Duration.zero;
    await f.p.publish(
      [incidentRule('r', count: 1), incidentRule('s', count: 1)],
      subscribers: const [],
      outputs: const [],
    );
    await f.commit([
      problem('x', 1, labels: {'grp': 'a'}),
    ], 1);
    final [a, b] = await f.ids();
    final [x] = await alertsOf(f, a);
    expect(await alertsOf(f, b), [x]);
    await f.action('link', {
      ...await f.request(a, 1),
      'relatedIncidentId': '$b',
      'relatedExpectedVersion': '${await f.version(b)}',
    });
    final client = f.client;
    final all = await client.incidentConsole.snapshot();
    expect(all.rows, hasLength(2));
    expect((await client.alertConsole.snapshot()).alerts, isNotEmpty);

    AccessGrant.fallbackForTest = Covering((id) => id == a);
    final answers = <String, Object>{};
    final incidents = await client.incidentConsole.snapshot();
    answers['incident snapshot'] = incidents;
    expect(incidents.rows, isEmpty);
    expect(
      (
        incidents.openTotal,
        incidents.endedTotal,
        incidents.hiddenOpen,
        incidents.hiddenResolved,
        incidents.hasRules,
      ),
      (0, 0, 0, 0, all.hasRules),
    );
    final incidentPage = await client.incidentConsole.feed(
      incidents.cursor,
      100,
    );
    answers['incident feed'] = incidentPage;
    expect(incidentPage.entries, isEmpty);
    expect(incidentPage.updates, isEmpty);
    expect(incidentPage.window.rows, isEmpty);
    expect(incidentPage.window.openTotal, 0);
    final alerts = await client.alertConsole.snapshot();
    answers['alert snapshot'] = alerts;
    expect(alerts.alerts, isEmpty);
    expect(alerts.omittedCount, 0);
    final alertPage = await client.alertConsole.feed(alerts.cursor, 100);
    answers['alert feed'] = alertPage;
    expect(alertPage.entries, isEmpty);
    expect(alertPage.alerts, isEmpty);

    final paths = tracePaths(f);
    for (final id in [a, b]) {
      for (final (label, call) in [
        ('members', () => client.incidentConsole.members('$id')),
        (
          'refresh',
          () => client.incidentConsole.refresh(
            '$id',
            ['$x'],
            includeRelated: true,
          ),
        ),
        (
          'listNotes',
          () => client.incidentOperator.listNotes(incidentId: '$id'),
        ),
      ]) {
        final answer = await _settle(call());
        answers['$label $id'] = answer;
        final code = switch (answer) {
          IncidentConsoleException(:final code) => code,
          IncidentOperatorException(:final code) => code,
          _ => '$answer',
        };
        expect(code, 'not_found', reason: '$label $id');
      }
    }
    expect(paths, isEmpty, reason: 'no read reached a receipt');
    for (final MapEntry(:key, :value) in answers.entries) {
      final text = jsonEncode(switch (value) {
        SerializableModel() => value.toJson(),
        _ => '$value',
      });
      for (final id in [a, b, x]) {
        expect(text, isNot(contains('"$id"')), reason: '$key names $id');
      }
    }

    // A, which the scope holds, is acknowledged as usual.
    final version = await f.version(a);
    final acknowledged = await f.action(
      'acknowledge',
      await f.request(a, 2),
    );
    expect(acknowledged.incidentId, '$a');
    expect(acknowledged.version, '${version + 1}');
    // B is not, with storage under pressure and without.
    await storageFull(f, 3);
    _notFound(
      await _settle(f.action('acknowledge', await f.request(b, 3))),
      'B, storage full',
    );
    await storageOff(f);
    _notFound(
      await _settle(f.action('acknowledge', await f.request(b, 4))),
      'B',
    );
  });
}
