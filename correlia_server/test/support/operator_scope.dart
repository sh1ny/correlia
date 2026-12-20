/// In-process incident fixtures under a set scope (IO4, MA5c to MA5e).
library;

import 'dart:async';

import 'package:correlia_client/correlia_client.dart' show IncidentActionResult;
import 'package:correlia_server/src/access/access_check.dart';
import 'package:correlia_server/src/access/access_grant.dart';
import 'package:correlia_server/src/incident/incident_operator_repository.dart'
    show OperatorReceiptPath;
import 'package:correlia_server/src/incident/incident_writer.dart'
    show IncidentOperatorPhase;
import 'package:test/test.dart';

import 'incident_fixture.dart';
import 'incident_operator_pipeline.dart';
import 'incident_pipeline.dart';

/// A scope that covers the incidents [covers] accepts and is never all.
final class Covering implements ResourceScope {
  /// A scope that covers what [covers] accepts.
  const Covering(this._covers);

  final bool Function(int id) _covers;

  @override
  bool get isAll => false;

  @override
  bool covers(int incidentId) => _covers(incidentId);
}

/// Incidents of one rule, a and then [others] in opening order; a holds
/// [members] firing alerts so it can be split that many times less one.
Future<OperatorPipeline> scopeIncidents({
  int members = 2,
  List<String> others = const ['b', 'c', 'd'],
}) async {
  final f = await OperatorPipeline.open();
  addTearDown(() => AccessGrant.fallbackForTest = null);
  f.runtime.incidentElapsedForTest = () => Duration.zero;
  await f.p.publish(
    [incidentRule('r', count: 10)],
    subscribers: const [],
    outputs: const [],
  );
  await f.commit([
    for (var n = 1; n <= members; n++) problem('a-$n', 1, labels: {'grp': 'a'}),
    for (final group in others) problem('$group-1', 1, labels: {'grp': group}),
  ], 1);
  expect(await f.ids(), hasLength(1 + others.length));
  return f;
}

/// The firing alerts of [incident], in id order.
Future<List<int>> alertsOf(OperatorPipeline f, int incident) async => [
  for (final row in await f.p.rows(
    'SELECT alert_id FROM incident_alerts WHERE incident_id=$incident '
    'AND active ORDER BY alert_id',
  ))
    row['alert_id'] as int,
];

/// Records the receipt paths every incident action takes.
List<OperatorReceiptPath> tracePaths(
  OperatorPipeline f, [
  Future<void> Function(OperatorReceiptPath path)? also,
]) {
  final paths = <OperatorReceiptPath>[];
  f.runtime.receiptProbeForTest = (path) async {
    paths.add(path);
    await also?.call(path);
  };
  return paths;
}

/// The storage budget [storageFull] fills.
const storageLimit = 1048576;

/// Fills the storage budget at [instant] seconds.
Future<void> storageFull(OperatorPipeline f, int instant) async {
  await f.session.db.unsafeSimpleExecute('''
    UPDATE pipeline_queue_policy
      SET disk_budget_bytes=$storageLimit,disk_watermark_percent=100;
    UPDATE storage_fixture SET bytes=$storageLimit;
  ''');
  await f.instant(instant);
}

/// Lifts the storage budget.
Future<void> storageOff(OperatorPipeline f) => f.session.db.unsafeSimpleExecute(
  'UPDATE pipeline_queue_policy SET disk_budget_bytes=NULL',
);

/// Every stored operator receipt.
Future<List<Fields>> receiptRows(OperatorPipeline f) => f.p.rows(
  'SELECT actor_ref,request_id::text,result::text '
  'FROM incident_operator_requests ORDER BY actor_ref,request_id',
);

/// Waits until a request's receipt insert waits on another's reservation.
Future<void> insertWait(OperatorPipeline f) async {
  while (true) {
    final rows = await f.session.db.unsafeQuery('''
      SELECT EXISTS (SELECT 1 FROM pg_stat_activity
        WHERE datname=current_database() AND pid<>pg_backend_pid()
          AND wait_event_type='Lock'
          AND query LIKE '%INSERT INTO incident_operator_requests%')
    ''');
    if (rows.single[0] == true) return;
  }
}

/// What a request of the same actor and request id as [writer] meets
/// when it reaches [writer]'s committed receipt on [path], asked under
/// [scope]: [writer]'s result, the request's answer (its result or its
/// error) and the receipt paths the request reached.
///
/// [path] is [OperatorReceiptPath.lookup] (the writer committed first),
/// [OperatorReceiptPath.relookup] (the writer commits after the request's
/// first lookup missed, before its storage sample; storage is full at
/// [instant] and [instant] + 1 seconds) or
/// [OperatorReceiptPath.insertConflict] (the request meets the writer's
/// pending reservation, which then commits).
Future<
  ({
    IncidentActionResult written,
    Object answer,
    List<OperatorReceiptPath> paths,
  })
>
meetReceipt(
  OperatorPipeline f,
  OperatorReceiptPath path, {
  required (String, Map<String, Object?>) writer,
  required (String, Map<String, Object?>) request,
  required ResourceScope scope,
  int instant = 3,
}) async {
  AccessGrant.fallbackForTest = null;
  Future<Object> ask() {
    AccessGrant.fallbackForTest = scope;
    return f
        .action(request.$1, request.$2)
        .then<Object>((result) => result, onError: (Object error) => error);
  }

  IncidentActionResult? written;
  late final Object answer;
  late final List<OperatorReceiptPath> paths;
  switch (path) {
    case OperatorReceiptPath.lookup:
      written = await f.action(writer.$1, writer.$2);
      paths = tracePaths(f);
      answer = await ask();
    case OperatorReceiptPath.relookup:
      var started = false;
      paths = tracePaths(f, (reached) async {
        // The writer's own receipt calls come through here too.
        if (reached != OperatorReceiptPath.sample || started) return;
        started = true;
        AccessGrant.fallbackForTest = null;
        await storageOff(f);
        written = await f.action(writer.$1, writer.$2);
        await storageFull(f, instant + 1);
        AccessGrant.fallbackForTest = scope;
      });
      await storageFull(f, instant);
      answer = await ask();
      await storageOff(f);
    case OperatorReceiptPath.insertConflict:
      final reserved = Completer<void>();
      final release = Completer<void>();
      f.runtime.incidentPhaseForTest = (phase, _) async {
        if (phase != IncidentOperatorPhase.discovered) return;
        f.runtime.incidentPhaseForTest = null;
        reserved.complete();
        await release.future;
      };
      final first = f.action(writer.$1, writer.$2);
      await reserved.future;
      paths = tracePaths(f);
      final second = ask();
      await insertWait(f);
      release.complete();
      written = await first;
      answer = await second;
    case OperatorReceiptPath.sample:
      throw ArgumentError.value(path, 'path', 'no receipt is met there');
  }
  f.runtime.receiptProbeForTest = null;
  AccessGrant.fallbackForTest = null;
  final committed = written;
  if (committed == null) {
    throw StateError('the writer never ran on $path: $answer after $paths');
  }
  return (written: committed, answer: answer, paths: paths);
}
