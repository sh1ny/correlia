@Timeout(Duration(minutes: 12))
library;

import 'dart:async';
import 'dart:convert';

import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fairness.dart';

const _target = 10;

typedef _Record = Map<String, Object?>;

// A fresh session for each production loop iteration. Observe the actual
// claim result, lock calls and transaction acknowledgement, not a poll of
// raw_inbox or an estimate based on which worker was expected to claim.
final class _Session extends InternalSession {
  _Session(Session source, this.measure, this.worker)
    : super(server: source.server, enableLogging: false);
  final _Run measure;
  final int worker;
  late final _Meter _db = _Meter(super.db, measure, worker);
  @override
  Database get db => _db;
}

final class _Meter implements Database {
  _Meter(this.inner, this.measure, this.worker);
  final Database inner;
  final _Run measure;
  final int worker;
  String? claimed;
  int start = 0, waited = 0, aborted = 0;
  bool done = false;

  @override
  Future<T> transaction<T>(
    TransactionFunction<T> run, {
    TransactionSettings? settings,
  }) async {
    final value = await inner.transaction(run, settings: settings);
    final ack = measure.us;
    if (claimed case final id?) {
      final record = measure.rows[id]!;
      final attempt = <String, Object?>{
        'worker': worker,
        'claim_us': start,
        'ack_us': ack,
        'group_wait_us': waited,
        if (aborted != 0) 'aborted_lock_call_us': aborted,
      };
      record.attempts.add(attempt);
      if (done) {
        record.commit = ack;
        if (record.wide) measure.wideDone++;
      } else {
        final row = (await inner.unsafeQuery(
          'SELECT status,next_attempt_at,attempt_count FROM raw_inbox WHERE raw_id=@id::uuid',
          parameters: QueryParameters.named({'id': id}),
        )).single;
        attempt.addAll({
          'status': row[0],
          'due_us': (row[1] as DateTime?)
              ?.difference(measure.epoch)
              .inMicroseconds,
          'charged': row[2],
        });
        if (row[0] == 'failed') measure.fail('parked ${record.name}');
      }
      measure.progress();
    }
    return value;
  }

  @override
  Future<DatabaseResult> unsafeQuery(
    String query, {
    int? timeoutInSeconds,
    Transaction? transaction,
    QueryParameters? parameters,
  }) async {
    final lock = query.contains('correlia_lock_groups(');
    final begin = lock ? measure.us : 0;
    try {
      final result = await inner.unsafeQuery(
        query,
        parameters: parameters,
        transaction: transaction,
        timeoutInSeconds: timeoutInSeconds,
      );
      if (query.contains("nextval('pipeline_raw_attempt_revision')") &&
          result.isNotEmpty) {
        claimed = result.single[1]! as String;
        start = measure.us;
      }
      if (lock) waited += result.single[0]! as int;
      return result;
    } catch (_) {
      if (lock) aborted += measure.us - begin;
      rethrow;
    }
  }

  @override
  Future<int> unsafeExecute(
    String query, {
    int? timeoutInSeconds,
    Transaction? transaction,
    QueryParameters? parameters,
  }) async {
    final result = await inner.unsafeExecute(
      query,
      parameters: parameters,
      transaction: transaction,
      timeoutInSeconds: timeoutInSeconds,
    );
    if (query.contains("SET status='done'")) done = true;
    return result;
  }

  @override
  Future<int> unsafeSimpleExecute(
    String query, {
    int? timeoutInSeconds,
    Transaction? transaction,
  }) => inner.unsafeSimpleExecute(
    query,
    transaction: transaction,
    timeoutInSeconds: timeoutInSeconds,
  );

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Row {
  _Row(this.wide, this.name);
  final bool wide;
  final String name;
  final attempts = <_Record>[];
  int stored = 0, commit = 0;
  _Record json() => {
    'name': name,
    'stored_us': stored,
    'commit_us': commit,
    'latency_us': commit - stored,
    'attempts': attempts,
  };
}

enum _Shape { distinct, competing, grouped }

final class _Run {
  _Run(this.session, this.workers, this.shape);
  final _Shape shape;
  final Session session;
  final int workers;
  final rows = <String, _Row>{};
  final epoch = DateTime.now().toUtc();
  final timer = Stopwatch()..start();
  int get us => timer.elapsedMicroseconds;
  DateTime clock() => DateTime.now().toUtc();
  int wideDone = 0;
  final ten = Completer<void>();
  final drained = Completer<void>();
  bool producing = true;
  String? error;

  void progress() {
    if (wideDone >= _target && !ten.isCompleted) ten.complete();
    if (!producing &&
        !drained.isCompleted &&
        rows.values.every((r) => r.commit != 0)) {
      drained.complete();
    }
  }

  void fail(String reason) {
    error = reason;
    if (!ten.isCompleted) ten.complete();
    if (!drained.isCompleted) drained.complete();
  }

  Future<void> put(bool wide, int n) async {
    final id = const Uuid().v4();
    final tag = '${wide ? 'wide' : 'small'}-$n';
    final row = rows[id] = _Row(wide, tag);
    await storeFairness(
      session,
      clock(),
      id,
      tag,
      wide: wide,
      second: wide && shape == _Shape.competing && n.isOdd,
      grouped: wide && shape == _Shape.grouped,
    );
    row.stored = us;
  }

  Future<void> run() async {
    await publishFairness(session, clock, competing: shape == _Shape.competing);
    // Even when every worker has claimed a wide row, there is another one
    // waiting up to and including the tenth commit. No dedicated small lane.
    for (var i = 0; i < _target + workers; i++) {
      await put(true, i);
    }
    final loops = [
      for (var i = 0; i < workers; i++)
        PipelineSubsystem(
          openSession: () async => _Session(session, this, i),
        ),
    ];
    for (final loop in loops) {
      await loop.start();
    }
    try {
      final origin = timer.elapsed;
      for (var n = 0; !ten.isCompleted; n++) {
        final delay = origin + Duration(seconds: n) - timer.elapsed;
        if (delay > Duration.zero) {
          await Future.any([ten.future, Future<void>.delayed(delay)]);
        }
        if (!ten.isCompleted) await put(false, n);
      }
      producing = false;
      progress();
      await drained.future;
    } finally {
      await Future.wait(loops.map((w) => w.stop()));
    }
    final wide = rows.values.where((r) => r.wide).toList();
    final small = rows.values.where((r) => !r.wide).toList();
    final actual = (await session.db.unsafeQuery(
      '''SELECT status, count(*) AS rows,
      sum((outcome_json::jsonb->>'incident_opened')::int) AS opened FROM raw_inbox GROUP BY status''',
    )).map((r) => r.toColumnMap()).toList();
    final commits = wide.map((r) => r.commit).where((t) => t > 0).toList()
      ..sort();
    final begin = wide
        .map((r) => r.attempts.first['claim_us']! as int)
        .reduce((a, b) => a < b ? a : b);
    final latencies =
        small
            .where((r) => r.commit != 0)
            .map((r) => r.commit - r.stored)
            .toList()
          ..sort();
    // ignore: avoid_print
    print(
      jsonEncode({
        'shape': shape.name,
        'workers': workers,
        'summary': {
          if (latencies.isNotEmpty) 'max_small_us': latencies.last,
          'over_10s': latencies.where((t) => t > 10000000).length,
          if (commits.length >= _target)
            'wide_batches_per_minute':
                60000000 * _target / (commits[_target - 1] - begin),
          if (commits.isNotEmpty)
            'all_wide_batches_per_minute':
                60000000 * commits.length / (commits.last - begin),
        },
        'epoch': epoch.toIso8601String(),
        'final': actual,
        'wide': [for (final row in wide) row.json()],
        'small': [for (final row in small) row.json()],
        'retries': [for (final loop in loops) loop.counters.retryReasons],
      }),
    );
    expect(error, isNull);
    expect(small, isNotEmpty);
    expect(actual.single, {
      'status': 'done',
      'rows': rows.length,
      'opened':
          ((shape == _Shape.grouped ? 13 : 1000) * wide.length + small.length) *
          32,
    });
    expect(
      rows.values.every((r) => r.attempts.isNotEmpty && r.commit > r.stored),
      isTrue,
    );
  }
}

void main() {
  withServerpod(
    'independent progress',
    (builder, _) {
      for (final (workers, shape) in [
        (1, _Shape.distinct),
        (2, _Shape.distinct),
        (1, _Shape.competing),
        (1, _Shape.grouped),
      ]) {
        test('$workers workers with a ${shape.name} backlog', () async {
          final s = builder.build();
          addTearDown(s.close);
          await _Run(s, workers, shape).run();
        });
      }
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['load'],
  );
}
