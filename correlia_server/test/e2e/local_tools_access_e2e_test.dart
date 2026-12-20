@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/output_process.dart';
import '../support/person_access.dart';

const _simulate = {'eventId': '1'};
final _preview = {'sourceId': outputSource, 'sample': '{}'};

/// Whether [reply] is the console access error (D31).
Matcher get _consoleDenied => isA<AccessReply>()
    .having((r) => r.status, 'status', isNot(200))
    .having(accessErrorCode, 'code', 'ConsoleAccessDeniedException');

/// Whether [reply] is the filter's empty 403.
Matcher get _filtered => isA<AccessReply>()
    .having((r) => r.status, 'status', 403)
    .having((r) => r.body, 'body', isEmpty)
    .having((r) => r.stage, 'stage', 'filter');

/// Whether [reply] reached the tool: it ran and gave its own answer.
Matcher get _evaluated =>
    isA<AccessReply>().having((r) => r.stage, 'stage', 'method');

/// Whether [reply] is a successful simulation of a stored event: the tool
/// ran, answered 200 and read the event's stored labels. A development-mode
/// process sends no stage trace, so the method's own result is the evidence.
Matcher get _simulated => isA<AccessReply>()
    .having((r) => r.status, 'status', 200)
    .having(
      (r) => (jsonDecode(r.body) as Map)['__className__'],
      'result class',
      'RuleSimulationResult',
    )
    .having((r) => (jsonDecode(r.body) as Map)['error'], 'error', isNull)
    .having(
      (r) => (jsonDecode(r.body) as Map)['storedLabels'],
      'storedLabels',
      isA<List<Object?>>(),
    );

/// Starts a development-mode `all` process on [p]'s database, has it store
/// one alert, and returns it with that event's simulation input.
Future<(ChildServer, Map<String, String>)> _developmentWithEvent(
  OperatorProcess p,
) async {
  final delivered = Completer<void>();
  p.receiver.listen((request) async {
    await request.drain<void>();
    request.response.statusCode = HttpStatus.ok;
    await request.response.close();
    if (!delivered.isCompleted) delivered.complete();
  });
  final all = await p.startAccess(role: 'all', mode: 'development');
  expect(all.output, contains('Run mode: development'));
  await postAlert(all, 'ma13');
  await delivered.future.timeout(const Duration(seconds: 60));
  final pg = await p.connect();
  final [id, observed] = (await pg.execute(
    'SELECT event_id::text, observed_at FROM events '
    'ORDER BY observed_at DESC LIMIT 1',
  )).single.toList();
  return (
    all,
    {
      'eventId': id! as String,
      'observedAt': (observed! as DateTime).toUtc().toIso8601String(),
    },
  );
}

/// Starts a production-mode api process on [p]'s database; the database's
/// console process must have stopped first (D29).
Future<ChildServer> _production(OperatorProcess p) async {
  final production = await ChildServer.startOnSharedCluster(
    serverDir: Directory.current,
    database: p.database,
    args: const ['--mode', 'production', '--process-role', 'api'],
    vmArgs: const ['-Dcorrelia.testHooks=true'],
    environment: {
      // Production refuses the test's loopback output; this process
      // needs no ingest config to answer a call.
      for (final MapEntry(:key, :value) in p.environment.entries)
        if (!key.startsWith('CORRELIA_INGEST_')) key: value,
      ...accessEnvironment,
      'SERVERPOD_API_SERVER_PUBLIC_HOST': 'localhost',
      'SERVERPOD_DATABASE_REQUIRE_SSL': 'false',
      // The shared cluster trusts its own socket; production config
      // still requires a value.
      'SERVERPOD_PASSWORD_database': 'socket-trust',
    },
  );
  p.children.add(production);
  await production.waitForReadyEvent();
  return production;
}

/// A simulation on [child] from loopback with its console Origin, as a
/// signed-in [person] when given.
Future<AccessReply> _simulateOn(
  ChildServer child, {
  SeededPerson? person,
  String? origin,
  String? host,
}) => accessRpc(
  child,
  'ruleSimulator',
  'simulate',
  _simulate,
  origin: origin ?? consoleOrigin(child),
  hostHeader: host,
  cookie: person == null ? null : sessionCookie(person),
  handle: person?.handle,
);

void main() {
  test(
    'Refused outside the local console policy',
    () => withOperatorProcess((p) async {
      final dev = await p.startAccess();
      final pg = await p.connect();
      final admin = await seedPerson(pg, 'admin');
      // The control: in development on an api process it evaluates.
      expect(await _simulateOn(dev, person: admin), _evaluated);
      final worker = await p.startAccess(role: 'worker');
      for (final person in [null, admin]) {
        final reply = await _simulateOn(worker, person: person);
        expect(reply, _consoleDenied, reason: '$person');
        expect(reply.stage, isNot('method'));
      }
      await dev.stop();
      final production = await _production(p);
      for (final person in [null, admin]) {
        final reply = await _simulateOn(production, person: person);
        expect(reply, _consoleDenied, reason: '$person');
        expect(reply.stage, isNot('method'));
      }
    }),
  );

  test(
    'RS1 an unlisted Origin is refused before the local rule',
    () => withOperatorProcess((p) async {
      final dev = await p.startAccess();
      // The transport filter answers both with an empty 403; the local
      // rule, which would allow this development api process, never runs.
      final unlisted = await _simulateOn(dev, origin: 'http://localhost:1');
      expect(unlisted, _filtered);
      final foreignHost = await _simulateOn(dev, host: 'bad.example');
      expect(foreignHost, _filtered);
      expect(await _simulateOn(dev), _evaluated);
      final worker = await p.startAccess(role: 'worker');
      final onWorker = await _simulateOn(worker);
      expect(onWorker, _consoleDenied);
      expect(onWorker.stage, isNot('method'));
      await dev.stop();
      final production = await _production(p);
      final inProduction = await _simulateOn(production);
      expect(inProduction, _consoleDenied);
      expect(inProduction.stage, isNot('method'));
    }),
  );

  test(
    'MA13 local tool in development',
    () => withOperatorProcess((p) async {
      final (all, stored) = await _developmentWithEvent(p);
      final reply = await accessRpc(
        all,
        'ruleSimulator',
        'simulate',
        stored,
        origins: const [],
      );
      expect(reply, _simulated);
    }),
  );

  test(
    'MA13b local tool Origin cases',
    () => withOperatorProcess((p) async {
      final (all, stored) = await _developmentWithEvent(p);
      final origin = consoleOrigin(all);
      final replies = [
        for (final origins in [
          const <String>[],
          [origin],
          ['http://localhost:1'],
          [origin, origin],
        ])
          await accessRpc(
            all,
            'ruleSimulator',
            'simulate',
            stored,
            origins: origins,
          ),
      ];
      // A development-mode process sends no stage trace; the filter's
      // refusal is its empty 403.
      final refused = isA<AccessReply>()
          .having((r) => r.status, 'status', 403)
          .having((r) => r.body, 'body', isEmpty);
      expect(replies, [_simulated, _simulated, refused, refused]);
    }),
  );

  test(
    'MA13c local tools on a worker',
    () => withOperatorProcess((p) async {
      final worker = await p.startAccess(role: 'worker');
      for (final (endpoint, method, arguments) in [
        ('ruleSimulator', 'simulate', _simulate),
        ('mappingPreview', 'preview', _preview),
      ]) {
        final unlisted = await accessRpc(
          worker,
          endpoint,
          method,
          arguments,
          origin: 'http://localhost:1',
        );
        expect(unlisted, _consoleDenied, reason: endpoint);
        expect(unlisted.stage, isNot('method'), reason: endpoint);
        final two = await accessRpc(
          worker,
          endpoint,
          method,
          arguments,
          origins: ['http://localhost:1', 'http://localhost:2'],
        );
        expect(two, _filtered, reason: endpoint);
      }
    }),
  );

  test(
    'MA14 local tool in production',
    () => withOperatorProcess((p) async {
      // The test-mode process applies the migrations.
      final dev = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final admin = await seedPerson(pg, 'admin');
      final list = await accessRpc(
        dev,
        'incidentConsole',
        'snapshot',
        const {},
      );
      expect(list.status, 401);
      expect(list.body, isEmpty);
      // One process per installation serves the console (D29).
      await dev.stop();
      final production = await _production(p);
      final preview = await accessRpc(
        production,
        'mappingPreview',
        'preview',
        _preview,
        origin: consoleOrigin(production),
        cookie: sessionCookie(admin),
        handle: admin.handle,
      );
      expect(preview, _consoleDenied);
      expect(preview.stage, isNot('method'));
    }),
  );
}
