@Timeout(Duration(minutes: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/src/incident/lock_key.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/test_people.dart';

/// Whether to run the sizes of the change's load protocol instead of small
/// ones that only prove the fixture and its expected results.
final _full = Platform.environment['CORRELIA_TEAM_LOAD'] == 'full';

final _size = _full
    ? (
        teams: 1000,
        people: 20000,
        incidents: 25000,
        firing: 120000,
        alerts: 1019804,
        members: 200,
        entries: 100000,
        samples: 30,
      )
    : (
        teams: 100,
        people: 200,
        incidents: 700,
        firing: 3000,
        alerts: 9000,
        members: 10,
        entries: 2000,
        samples: 2,
      );

/// One of sixty firing alerts keeps firing at the usual level.
const _usualShare = 60;

/// The reader operates this team. The viewer of the note cases only reads it.
const _shared = 't35';

void main() {
  test('Team scope at both firing levels', () async {
    await withOperatorProcess((p) async {
      final api = await p.start();
      final load = _Load(
        p,
        api,
        await p.connect(),
        reader: await p.join(api, 'reader', PersonRole.viewer),
        viewer: await p.join(api, 'viewer', PersonRole.viewer),
      );
      await load.install();
      await load.lists('usual', load.usual);
      await load.details();
      await load.feeds();
      await load.writes();
      await load.consoles(25, 'usual');
      await load.consoles(100, 'usual');
      await load.consoles(100, 'usual', together: true);
      await load.fire(heavy: true);
      await load.lists('heavy', load.heavy);
      await load.consoles(25, 'heavy');
      await load.consoles(100, 'heavy');
    });
  }, tags: 'load');
}

void _report(String name, Map<String, Object?> values) =>
    stdout.writeln(jsonEncode({'case': name, ...values}));

Map<String, Object?> _times(List<int> micros) {
  if (micros.isEmpty) return {'count': 0};
  final sorted = [...micros]..sort();
  double at(double share) {
    final place = share * (sorted.length - 1);
    final low = sorted[place.floor()], high = sorted[place.ceil()];
    return ((low + (high - low) * (place - place.floor())) / 10).round() / 100;
  }

  return {
    'count': sorted.length,
    'p50_ms': at(.5),
    'p95_ms': at(.95),
    'max_ms': at(1),
  };
}

String _code(Object error) => switch (error) {
  IncidentConsoleException(:final code) => code,
  IncidentOperatorException(:final code) => code,
  _ => '${error.runtimeType}',
};

final class _Load {
  _Load(
    this.p,
    this.api,
    this.pg, {
    required this.reader,
    required this.viewer,
  }) : asReader = p.client(api, reader.token),
       asViewer = p.client(api, viewer.token),
       asAdmin = p.client(api, p.adminToken);

  final OperatorProcess p;
  final ChildServer api;
  final Connection pg;
  final TestPerson reader, viewer;
  final Client asReader, asViewer, asAdmin;

  /// The IDs of the firing alerts that the reader may read, by level.
  final heavy = <int>{}, usual = <int>{};

  late final List<int> _targets;
  late final List<int> _members;
  var _request = 0;

  late final Set<int> _teams = {
    for (var n = 17; n < 67; n++) n % _size.teams,
  };

  Future<Object?> _one(String sql) async => (await pg.execute(sql)).single[0];

  /// The ID of firing alert [n]. Resolved alerts lie between any two.
  static int _alert(int n) =>
      1 + (n - 1) * (_size.alerts - 1) ~/ (_size.firing - 1);

  static const _severity =
      "(ARRAY['critical','warning','error','unknown','info'])[1+(n%5)::int]";

  static bool _staysFiring(int n) {
    final j = (n - 1) ~/ _usualShare;
    return (n - 1) % _usualShare == j * 17 % _usualShare;
  }

  /// Works out in Dart, from the same formulas, what the reader may read.
  void _expect(int placements, int placed) {
    final readable = <int, bool>{};
    for (var n = 1; n <= placements; n++) {
      final incident = 1 + n * 23 % _size.incidents;
      if (incident % 11 == 0 || incident % 101 == 0) continue;
      final alert = 1 + n * 41 % placed;
      readable[alert] =
          (readable[alert] ?? false) || _teams.contains(incident % _size.teams);
    }
    for (var n = 1; n <= _size.firing; n++) {
      final own = n % 4 < 2 || _teams.contains(n % _size.teams);
      if (!(readable[n] ?? own)) continue;
      heavy.add(_alert(n));
      if (_staysFiring(n)) usual.add(_alert(n));
    }
  }

  Future<void> install() async {
    final (
      :teams,
      :people,
      :incidents,
      :firing,
      :alerts,
      :members,
      entries: _,
      samples: _,
    ) = _size;
    final placed = firing * 3 ~/ 4 + 1;
    final placements = firing * 100196 ~/ 120000;
    _expect(placements, placed);
    final live = '1+(n-1)*${alerts - 1}/${firing - 1}';
    for (final sql in [
      "INSERT INTO team SELECT 't'||n,'Team '||n FROM generate_series(0,${teams - 1}) n",
      '''CREATE TABLE load_person AS SELECT 1 AS n,'${reader.id}'::uuid AS id
        UNION ALL SELECT 2,'${viewer.id}'
        UNION ALL SELECT n,gen_random_uuid() FROM generate_series(3,$people) n''',
      '''INSERT INTO person(id,"authUserId",email,role,active)
        SELECT id,gen_random_uuid(),'load'||n||'@example.test','viewer',true
        FROM load_person WHERE n>2''',
      '''INSERT INTO team_member SELECT id,'t'||((n*17+j)%$teams),
          CASE WHEN j%2=0 AND n<>2 THEN 'operator' ELSE 'viewer' END
        FROM load_person
        CROSS JOIN LATERAL generate_series(0,CASE WHEN n=1 THEN 49 ELSE 4 END) j''',
      'CREATE TABLE load_live AS SELECT n,$live AS id FROM generate_series(1,$firing::bigint) n',
      '''INSERT INTO alerts(id,tenant,fingerprint,status,severity,summary,"sourceInstance",
          "firingSince","fenceEffectiveSeconds","fenceEffectiveNanos","fenceObservedSeconds",
          "fenceObservedNanos","fenceEventId","lastObservedAt",version,"createdAt","updatedAt",team_id)
        SELECT g,'default',md5(g::text)||md5('f'||g),
          CASE WHEN n IS NULL THEN 'resolved' ELSE 'firing' END,
          CASE WHEN n IS NULL THEN 'info' ELSE $_severity END,repeat('x',64),'source',
          timestamp '2026-01-01'+coalesce(n,0)*interval '1 second',extract(epoch FROM now())::bigint,0,
          extract(epoch FROM now())::bigint,0,gen_random_uuid()::text,now(),1,now(),now(),
          CASE n%4 WHEN 1 THEN 'other' WHEN 2 THEN 't'||n%$teams WHEN 3 THEN 't'||n%$teams END
        FROM generate_series(1,$alerts::bigint) g LEFT JOIN load_live l ON l.id=g''',
      '''CREATE TABLE load_placed AS
        SELECT 1+(n*23)%$incidents AS incident,1+(1+(n*41)%$placed-1)*${alerts - 1}/${firing - 1} AS alert,
          'r'||n%4 AS rule,n%3<>0 AND row_number() OVER (
            PARTITION BY (n*41)%$placed,n%4,n%3<>0 ORDER BY n)=1 AS active,$_severity AS severity,n AS seq
        FROM generate_series(1,$placements::bigint) n
        UNION ALL SELECT 1+(seq*23)%$incidents,g,'r'||seq%4,false,'info',seq FROM (
          SELECT g,$placements+row_number() OVER (ORDER BY g) AS seq
          FROM generate_series(1,$alerts::bigint) g
          WHERE NOT EXISTS (SELECT 1 FROM load_live l WHERE l.id=g)) resolved''',
      '''INSERT INTO incidents(tenant,rule_id,group_digest,lock_key,display_parts,status,admission_open,
          opened_seconds,opened_nanos,snapshot_id,threshold_unit,threshold_count,reopen_seconds,version,
          created_at,updated_at,current_severity,peak_severity,crossed_seconds,crossed_nanos,
          crossed_version,team_id,active_members,active_critical,active_warning,active_error,active_unknown,active_info)
        SELECT 'default','r'||n%4,'load'||n,n,'[]','open',true,extract(epoch FROM now())::bigint-n,0,
          (SELECT "snapshotId" FROM ingest_active_config),'distinct_active_alerts',2,0,2,now(),now(),
          $_severity,$_severity,CASE WHEN n%11<>0 THEN 1 END,CASE WHEN n%11<>0 THEN 0 END,
          CASE WHEN n%11<>0 THEN 2 END,CASE WHEN n%101<>0 THEN 't'||n%$teams END,
          coalesce(a,0),coalesce(c,0),coalesce(w,0),coalesce(e,0),coalesce(u,0),coalesce(i,0)
        FROM generate_series(1,$incidents::bigint) n LEFT JOIN (
          SELECT incident,count(*) AS a,count(*) FILTER (WHERE severity='critical') AS c,
            count(*) FILTER (WHERE severity='warning') AS w,count(*) FILTER (WHERE severity='error') AS e,
            count(*) FILTER (WHERE severity='unknown') AS u,count(*) FILTER (WHERE severity='info') AS i
          FROM load_placed WHERE active GROUP BY incident) m ON incident=n ORDER BY n''',
      '''INSERT INTO incident_alerts(incident_id,alert_id,rule_id,active,severity,first_joined_seconds,
          first_joined_nanos,last_joined_seconds,last_joined_nanos,left_seconds,left_nanos,join_seq,
          first_placement_version)
        SELECT incident,alert,rule,active,severity,1,0,1,0,CASE WHEN NOT active THEN 2 END,
          CASE WHEN NOT active THEN 0 END,nextval('incident_join_seq'),1
        FROM load_placed ORDER BY seq ON CONFLICT DO NOTHING''',
      "SELECT setval('alerts_id_seq',$alerts)",
    ]) {
      await pg.execute(sql);
    }
    _targets = [
      for (var n = 0; n < 2 * _size.samples + 4; n++) await _target(n),
    ];
    // The reader sees these alerts already, so the extra placements that make
    // up the largest incident change no expected result.
    _members = usual.take(members).toList();
    await pg.execute(
      Sql.named(
        '''WITH added AS (INSERT INTO incident_alerts(incident_id,alert_id,rule_id,active,severity,
          first_joined_seconds,first_joined_nanos,last_joined_seconds,last_joined_nanos,join_seq,
          first_placement_version)
        SELECT @id,m,'load',true,'warning',1,0,1,0,nextval('incident_join_seq'),1
        FROM unnest(@members::bigint[]) m)
        UPDATE incidents SET active_members=$members,active_warning=$members WHERE id=@id''',
      ),
      parameters: {
        'id': _targets.first,
        'members': TypedValue(Type.bigIntegerArray, _members),
      },
    );
    await pg.execute(
      '''INSERT INTO incident_notes
      SELECT ${_targets[1]},n,'person:${reader.id}',now(),repeat('n',200) FROM generate_series(1,120) n''',
    );
    await fire(heavy: false);
    expect(await _one('SELECT count(*) FROM team_member'), people * 5 + 45);
    expect(
      await _one('SELECT count(*) FROM incident_alerts'),
      _full ? 1000000 + members : greaterThan(alerts - firing),
    );
    _report('fixture', {
      'size': '$_size',
      'readable_usual': usual.length,
      'readable_heavy': heavy.length,
      'postgres': await _one('SELECT version()'),
      'processors': Platform.numberOfProcessors,
    });
    if (_full) expect((heavy.length, usual.length), (24073, 403));
  }

  /// Adds a crossed incident of the shared team without members.
  Future<int> _target(int n) async {
    final key = groupLockKey(
      tenant: 'default',
      ruleId: 'load',
      groupDigest: 'target$n',
    );
    return await _one(
          '''INSERT INTO incidents(tenant,rule_id,group_digest,lock_key,display_parts,status,
          admission_open,opened_seconds,opened_nanos,snapshot_id,threshold_unit,threshold_count,
          reopen_seconds,version,created_at,updated_at,current_severity,peak_severity,crossed_seconds,
          crossed_nanos,crossed_version,team_id)
        VALUES ('default','load','target$n',$key,'[]','open',true,1,0,
          (SELECT "snapshotId" FROM ingest_active_config),'distinct_active_alerts',2,0,1,now(),now(),
          'warning','warning',1,0,1,'$_shared') RETURNING id''',
        )
        as int;
  }

  /// Changes in place which alerts fire and keeps the rest of their history.
  Future<void> fire({required bool heavy}) async {
    await pg.execute('''UPDATE alerts a SET version=version+1,status=
        CASE WHEN $heavy OR (n-1)%$_usualShare=((n-1)/$_usualShare*17)%$_usualShare
          THEN 'firing' ELSE 'resolved' END
      FROM load_live l WHERE l.id=a.id''');
    await pg.execute('VACUUM (ANALYZE)');
    final count = _size.firing ~/ (heavy ? 1 : _usualShare);
    expect(
      await _one("SELECT count(*) FROM alerts WHERE status='firing'"),
      count,
    );
  }

  /// Warms [call] once, times it and returns the last answer.
  Future<T?> _sample<T>(
    String name,
    Future<T> Function() call, {
    int? times,
  }) async {
    final micros = <int>[], errors = <String, int>{};
    T? last;
    for (var n = -1; n < (times ?? _size.samples); n++) {
      final watch = Stopwatch()..start();
      try {
        last = await call();
        if (n >= 0) micros.add(watch.elapsedMicroseconds);
      } on Exception catch (error) {
        errors.update(_code(error), (n) => n + 1, ifAbsent: () => 1);
      }
    }
    _report(name, {
      ..._times(micros),
      'errors': errors,
      'bytes': ?_bytes(last),
    });
    return last;
  }

  static int? _bytes(Object? answer) => switch (answer) {
    final SerializableModel model =>
      utf8.encode(jsonEncode(model.toJson())).length,
    _ => null,
  };

  /// Times both snapshots and checks them against the independent result.
  Future<void> lists(String level, Set<int> expected) async {
    final alerts = (await _sample(
      'alert snapshot, $level, reader',
      asReader.alertConsole.snapshot,
    ))!;
    expect(alerts.alerts.length + alerts.omittedCount, expected.length);
    expect(expected, containsAll([for (final row in alerts.alerts) row.id]));
    expect(alerts.omittedCount, level == 'usual' ? 0 : isPositive);
    final all = (await _sample(
      'alert snapshot, $level, admin',
      asAdmin.alertConsole.snapshot,
    ))!;
    expect(
      all.alerts.length + all.omittedCount,
      _size.firing ~/ (level == 'usual' ? _usualShare : 1),
    );
    for (final (name, client, condition) in [
      (
        'reader',
        asReader,
        "(team_id IS NULL OR team_id IN (SELECT team_id "
            "FROM team_member WHERE person_id='${reader.id}'))",
      ),
      ('admin', asAdmin, 'true'),
    ]) {
      final incidents = (await _sample(
        'incident snapshot, $level, $name',
        client.incidentConsole.snapshot,
      ))!;
      expect(
        incidents.openTotal,
        await _one(
          'SELECT count(*) FROM incidents WHERE $condition '
          "AND crossed_version IS NOT NULL AND status='open'",
        ),
      );
    }
  }

  /// Times the pages of one incident for a team operator.
  Future<void> details() async {
    final console = asReader.incidentConsole;
    final id = '${_targets.first}';
    final first = (await _sample(
      'members, first page',
      () => console.members(id),
    ))!;
    expect(first.total, _size.members);
    expect(first.rows, hasLength(_size.members.clamp(0, 50)));
    if (first.nextCursor case final next?) {
      final later = (await _sample(
        'members, later page',
        () => console.members(id, cursor: next),
      ))!;
      expect(later.rows, hasLength(_size.members - 50));
    }
    final refreshed = await _sample(
      'refresh',
      () => console.refresh(id, [
        for (final m in _members) '$m',
      ], includeRelated: true),
    );
    expect(refreshed!.rows, hasLength(_size.members));
    final notes = await _sample(
      'notes',
      () => asReader.incidentOperator.listNotes(incidentId: '${_targets[1]}'),
    );
    expect(notes!.nextVersion, isNotNull);
  }

  /// Adds [count] entries, one for each row of [source] in turn, and waits
  /// until the feeds may show them unless [held].
  Future<void> _entries(
    String source,
    int count, {
    String incidentKind = 'opened',
    bool held = false,
  }) async {
    // The places are worked out first, so that the join can hash on them.
    await pg.execute(
      '''WITH source AS MATERIALIZED (
        SELECT row_number() OVER (PARTITION BY kind ORDER BY id)-1 AS place,kind,id FROM ($source) s
      ), wanted AS MATERIALIZED (
        SELECT g,kind,(g/2)%size AS place FROM generate_series(1,$count) g
        JOIN (SELECT kind,count(*) AS size FROM source GROUP BY kind) sizes
          ON kind=CASE WHEN g%2=0 THEN 'alert' ELSE 'incident' END
      ) INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
      SELECT now(),kind,id,1,CASE kind WHEN 'alert' THEN 'firing' ELSE '$incidentKind' END,'pipeline'
      FROM wanted JOIN source USING (kind,place) ORDER BY g''',
    );
    if (held) return;
    final done = await _one('SELECT pg_current_xact_id()::text');
    while (await _one(
          "SELECT pg_snapshot_xmin(pg_current_snapshot())<='$done'::xid8",
        ) ==
        true) {}
  }

  /// Times both feeds over readable, hidden and held entries.
  Future<void> feeds() async {
    final incidents = asReader.incidentConsole, alerts = asReader.alertConsole;
    Future<String> now() async => (await alerts.snapshot()).cursor;
    const everything =
        "SELECT 'alert' AS kind,id FROM load_live UNION ALL SELECT 'incident',id FROM incidents";
    final mine =
        "SELECT team_id FROM team_member WHERE person_id='${reader.id}'";
    // Alerts of the same incidents are hidden as well: only one incident
    // outside the reader's teams placed them.
    final hidden =
        '''SELECT 'incident' AS kind,id FROM incidents
        WHERE crossed_version IS NOT NULL AND team_id NOT IN ($mine)
      UNION ALL SELECT 'alert',ia.alert_id FROM incident_alerts ia JOIN incidents i ON i.id=ia.incident_id
        JOIN load_live l ON l.id=ia.alert_id
        WHERE i.crossed_version IS NOT NULL AND i.team_id IS NOT NULL
        GROUP BY ia.alert_id HAVING NOT bool_or(i.team_id IN ($mine))''';
    final visible =
        "SELECT 'incident' AS kind,${_targets[2]}::bigint AS id "
        "UNION ALL SELECT 'alert',${_members.first}";

    var cursor = await now();
    await _entries(everything, _size.entries);
    for (final (name, client) in [('reader', asReader), ('admin', asAdmin)]) {
      final page = await _sample(
        'incident feed, ordinary, $name',
        () => client.incidentConsole.feed(cursor, 200),
      );
      expect((page!.entries.length, page.more), (200, true));
      final feed = await _sample(
        'alert feed, ordinary, $name',
        () => client.alertConsole.feed(cursor, 200),
      );
      expect((feed!.entries.length, feed.more), (200, true));
    }

    cursor = await now();
    await _entries(hidden, _size.entries);
    await _entries(visible, 10);
    final late = await _sample(
      'incident feed, hidden prefix',
      () => incidents.feed(cursor, 200),
    );
    final slow = await _sample(
      'alert feed, hidden prefix',
      () => alerts.feed(cursor, 200),
    );
    // Slow is allowed here. A page that did answer must be the right one.
    if (late != null) expect((late.entries.length, late.more), (5, false));
    if (slow != null) expect((slow.entries.length, slow.more), (10, false));
    cursor = slow?.nextCursor ?? await now();
    final jumped = await _sample(
      'incident feed, after the jump',
      () => incidents.feed(cursor, 200),
    );
    expect(jumped!.entries, isEmpty);
    final passed = await _sample(
      'alert feed, after the jump',
      () => alerts.feed(cursor, 200),
    );
    expect(passed!.entries, isEmpty);
    await _sample('incident snapshot, recovery', incidents.snapshot);

    final blocker = await p.connect();
    await blocker.execute('BEGIN');
    await blocker.execute('SELECT pg_current_xact_id()');
    cursor = await now();
    await _entries(hidden, _size.entries, held: true);
    var place = cursor;
    final silent = await _sample('incident feed, held range', () async {
      final page = await incidents.feed(place, 200);
      place = page.window.cursor;
      return page;
    });
    if (silent != null) {
      expect((silent.entries.length, silent.heldBack), (0, false));
    }
    place = cursor;
    final quiet = await _sample('alert feed, held range', () async {
      final page = await alerts.feed(place, 200);
      place = page.nextCursor;
      return page;
    });
    expect((quiet!.entries.length, quiet.heldBack), (0, false));
    await _entries(visible, 10, held: true);
    expect((await incidents.feed(place, 200)).heldBack, isTrue);
    expect((await alerts.feed(place, 200)).heldBack, isTrue);
    await blocker.execute('ROLLBACK');
    await _entries(visible, 2);
    final (released, freed) = (
      await incidents.feed(place, 200),
      await alerts.feed(place, 200),
    );
    expect((released.entries.length, released.heldBack), (6, false));
    expect((freed.entries.length, freed.heldBack), (12, false));

    final team =
        "SELECT 'incident' AS kind,id FROM incidents "
        "WHERE team_id='$_shared' AND crossed_version IS NOT NULL";
    for (final kind in ['opened', 'note_added']) {
      cursor = await now();
      await _entries(team, _size.entries, incidentKind: kind);
      for (final (name, client) in [
        ('viewer', asViewer),
        ('team operator', asReader),
        ('admin', asAdmin),
      ]) {
        final page = await _sample(
          'alert feed, $kind, $name',
          () => client.alertConsole.feed(cursor, 200),
        );
        final readable = kind == 'opened' || client != asViewer;
        expect(page!.entries, hasLength(readable ? 200 : 0));
        final list = await _sample(
          'incident feed, $kind, $name',
          () => client.incidentConsole.feed(cursor, 200),
        );
        expect(list!.entries, hasLength(kind == 'opened' ? 200 : 0));
      }
    }
  }

  /// Times single actions and merges by a team operator.
  Future<void> writes() async {
    final operator = asReader.incidentOperator;
    final single = _targets.skip(_size.samples + 3).iterator;
    final merged = _targets.skip(2).iterator;
    await _sample('acknowledge', () {
      single.moveNext();
      return operator.acknowledge(
        incidentId: '${single.current}',
        expectedVersion: '1',
        requestId: actionKey(++_request),
      );
    });
    var (from, version) = ('${_targets.first}', '1');
    final last = await _sample('merge', () async {
      merged.moveNext();
      final result = await operator.merge(
        incidentId: from,
        expectedVersion: version,
        targetIncidentId: '${merged.current}',
        targetExpectedVersion: '1',
        requestId: actionKey(++_request),
      );
      (from, version) = ('${merged.current}', result.relatedVersion!);
      return result;
    });
    expect(last!.relatedIncidentId, from);
    expect(
      await _one('SELECT active_members FROM incidents WHERE id=$from'),
      _size.members,
    );
    expect(
      await _one(
        "SELECT count(*) FROM incidents WHERE owner_ref='person:${reader.id}'",
      ),
      _size.samples + 1,
    );
  }

  /// Lets [count] consoles work for a minute as the browser console does.
  Future<void> consoles(
    int count,
    String level, {
    bool together = false,
  }) async {
    if (!_full) count = count ~/ 25;
    final interval = Duration(milliseconds: _full ? 10000 : 100);
    final partial = level == 'heavy';
    final start = await asReader.incidentConsole.snapshot();
    final lanes = <_Lane>[], signals = <StreamSubscription<FeedWakeUp>>[];
    var wakes = 0;
    final before = await _activity();
    final ticks = <Future<void>>[];
    for (var n = 0; n < count; n++) {
      final client = p.client(api, reader.token);
      for (var stream = 0; stream < 2; stream++) {
        signals.add(client.alertConsole.wakeUps().listen((_) => wakes++));
      }
      final offset = together ? Duration.zero : interval * (n / count);
      var alertCursor = start.cursor, incidentCursor = start.cursor;
      final alerts = _Lane('alerts', (tick) async {
        if (partial || tick % 3 == 0) {
          alertCursor = (await client.alertConsole.snapshot()).cursor;
        } else {
          alertCursor = (await client.alertConsole.feed(
            alertCursor,
            200,
          )).nextCursor;
        }
      });
      final incidents = _Lane('incidents', (_) async {
        incidentCursor = (await client.incidentConsole.feed(
          incidentCursor,
          200,
        )).window.cursor;
      });
      lanes.addAll([alerts, incidents]);
      for (var tick = 0; tick < 6; tick++) {
        for (final lane in [alerts, incidents]) {
          ticks.add(
            Future.delayed(offset + interval * tick, () => lane.pull(tick)),
          );
        }
      }
    }
    await Future.wait(ticks);
    for (final signal in signals) {
      await signal.cancel();
    }
    final after = await _activity();
    for (final name in ['alerts', 'incidents']) {
      final mine = lanes.where((lane) => lane.name == name);
      final errors = <String, int>{};
      for (final code in mine.expand((lane) => lane.errors)) {
        errors.update(code, (n) => n + 1, ifAbsent: () => 1);
      }
      final micros = [for (final lane in mine) ...lane.micros];
      final missed = mine.fold(0, (sum, lane) => sum + lane.missed);
      final failed = mine.fold(0, (sum, lane) => sum + lane.errors.length);
      expect(micros.length + missed + failed, count * 6);
      _report(
        '$count consoles, $level${together ? ', together' : ''}, $name',
        {
          ..._times(micros),
          'scheduled': count * 6,
          'missed_ticks': missed,
          'busy_refusals': mine.fold<int>(0, (sum, lane) => sum + lane.refused),
          'errors': errors,
          'longest_stale_ms': [
            for (final lane in mine) lane.stale.inMilliseconds,
          ].reduce((a, b) => a > b ? a : b),
          'wakes_all_lanes': wakes,
          'database': {
            for (final key in after.keys)
              key: ((after[key]! - before[key]!) * 100).round() / 100,
          },
        },
      );
    }
    await _sample(
      'incident snapshot, after the consoles',
      asReader.incidentConsole.snapshot,
      times: 1,
    );
  }

  Future<Map<String, double>> _activity() async {
    final row = (await pg.execute(
      'SELECT xact_commit::float8,active_time::float8,blks_hit::float8,blks_read::float8,temp_bytes::float8 '
      'FROM pg_stat_database WHERE datname=current_database()',
    )).single.toColumnMap();
    return row.map((key, value) => MapEntry(key, value! as double));
  }
}

/// One list of one console. It never has two calls under way.
final class _Lane {
  _Lane(this.name, this._pull);

  final String name;
  final Future<void> Function(int tick) _pull;
  final micros = <int>[], errors = <String>[];
  final _clock = Stopwatch()..start();
  Duration _read = Duration.zero;

  /// The longest time between two answers.
  Duration stale = Duration.zero;
  var missed = 0, refused = 0, _busy = false;

  Future<void> pull(int tick) async {
    if (_busy) {
      missed++;
      return;
    }
    _busy = true;
    final watch = Stopwatch()..start();
    try {
      while (true) {
        try {
          await _pull(tick);
          break;
        } on IncidentConsoleException catch (error) {
          if (error.code != 'console_read_busy') rethrow;
          // The browser console asks again after the same delay.
          refused++;
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
      micros.add(watch.elapsedMicroseconds);
      final gap = _clock.elapsed - _read;
      if (gap > stale) stale = gap;
      _read = _clock.elapsed;
    } on Exception catch (error) {
      errors.add(_code(error));
    } finally {
      _busy = false;
    }
  }
}
