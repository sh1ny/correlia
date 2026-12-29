import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/src/feed/feed_runtime.dart';
import 'package:correlia_server/src/generated/protocol.dart' as server;
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:correlia_server/src/people/sign_in_runtime.dart';
import 'package:correlia_server/src/pipeline/operator_runtime.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:serverpod/serverpod.dart' show QueryParameters, Session;
import 'package:test/test.dart';

import 'incident_operator_process.dart' show actionKey;
import 'incident_pipeline.dart';
import 'ingest_schema.dart';
import 'pod_fixture.dart';
import 'secret_fixture.dart';
import 'sign_in_fixture.dart';
import 'storage_budget.dart';
import 'test_people.dart';

/// The real HTTP endpoint and a directly scheduled real pipeline worker.
final class OperatorPipeline {
  OperatorPipeline._(
    this.client,
    this.called,
    this.person,
    this.p,
    this.runtime,
    this.origin,
  );

  /// The generated client, signed in as [person].
  final Client client;

  /// The calls that [client] made, answered or refused.
  final Set<String> called;

  /// The operator who makes every call.
  final TestPerson person;
  final IncidentPipeline p;
  final OperatorRuntime runtime;
  final DateTime origin;
  Session get session => p.session;

  /// Starts an isolated API database with no competing background jobs.
  static Future<OperatorPipeline> open() async {
    final fixture = await PodFixture.create([]);
    addTearDown(fixture.shutdown);
    final mail = RecordingMail();
    initializeSignIn(fixture.pod, mail);
    final (role, ready) = (FeedRuntime.role, SignInRuntime.ready);
    addTearDown(() {
      FeedRuntime.role = role;
      SignInRuntime.ready = ready;
    });
    FeedRuntime.role = PodFixture.role;
    SignInRuntime.ready = () => fixture.startup.isReady;
    final runtime = OperatorRuntime(
      fixture.pod,
      secretStore: () => testSecretStore,
    );
    runtime.incidentBudgetForTest = const Duration(minutes: 2);
    await fixture.start();
    await runtime.start();
    addTearDown(runtime.stop);
    final session = await fixture.pod.createSession(enableLogging: false);
    addTearDown(session.close);
    await initializeIngestSchema(session);
    final p = IncidentPipeline(session);
    await installStorageFixture(session, p.now);
    const email = 'alpha@example.test';
    final row = await addPerson(
      session,
      email,
      role: server.PersonRole.incidentOperator,
    );
    final called = <String>{};
    void record(MethodCallContext call) =>
        called.add('${call.endpointName}.${call.methodName}');
    final client = Client(
      'http://127.0.0.1:${fixture.apiPort}/',
      onSucceededCall: record,
      onFailedCall: (call, _, _) => record(call),
    );
    addTearDown(client.close);
    await client.codeSignIn.requestCode(email);
    await signInWork();
    final signedIn = await client.codeSignIn.signIn(email, mail.codeFor(email));
    client.authKeyProvider = SessionBearer(signedIn.token);
    final person = (token: signedIn.token, id: row.id!);
    return OperatorPipeline._(client, called, person, p, runtime, p.now);
  }

  /// Returns the backend of an observed lock wait on the fixture database.
  Future<int> waitForLock({
    required int holder,
    int? waiter,
    required String statement,
    required Future<Object?> operation,
  }) async {
    var returned = false;
    operation
        .then<void>(
          (_) => returned = true,
          onError: (Object _) => returned = true,
        )
        .ignore();
    while (!returned) {
      final rows = await session.db.unsafeQuery(
        '''SELECT pid FROM pg_stat_activity WHERE datname=current_database()
          AND (@waiter::int IS NULL OR pid=@waiter)
          AND position(@statement in query)>0 AND wait_event_type='Lock'
          AND @holder=ANY(pg_blocking_pids(pid))''',
        parameters: QueryParameters.named({
          'holder': holder,
          'waiter': waiter,
          'statement': statement,
        }),
      );
      if (rows.isNotEmpty) return rows.single[0] as int;
    }
    fail('The request ended before PostgreSQL reported a wait at $statement');
  }

  /// Advances the same UTC clock used for raw, event, action and retention time.
  Future<void> instant(int seconds) async {
    p.now = origin.add(Duration(seconds: seconds));
    await session.db.unsafeExecute(
      'UPDATE storage_fixture SET instant=@now',
      parameters: QueryParameters.named({'now': p.now}),
    );
  }

  /// Processes a batch through the production pipeline at the chosen instant.
  Future<void> commit(
    List<Fields> events,
    int seconds, {
    PipelineRepository? worker,
  }) async {
    await instant(seconds);
    await p.commit(events, at: seconds, owner: worker);
  }

  /// Finds the current state row by a real stored fixture observation.
  Future<int> alertId(String name) async {
    final event = (await p.events()).firstWhere(
      (e) => e.labels['alertname'] == name,
    );
    return (await session.db.unsafeQuery(
          'SELECT id FROM alerts WHERE fingerprint=@fingerprint',
          parameters: QueryParameters.named({'fingerprint': event.fingerprint}),
        )).single[0]
        as int;
  }

  /// Returns the ids of the currently stored incidents in opening order.
  Future<List<int>> ids() async => [
    for (final i in await p.incidents()) i['id'] as int,
  ];

  /// Returns the locked writer's public incident version for an RPC request.
  Future<int> version(int id) async =>
      (await session.db.unsafeQuery(
            'SELECT version FROM incidents WHERE id=@id',
            parameters: QueryParameters.named({'id': id}),
          )).single[0]
          as int;

  /// Builds requests with explicit versions; callers can retain them for retry.
  Future<Map<String, Object?>> request(int id, int serial, {int? seen}) async =>
      {
        'incidentId': '$id',
        'expectedVersion': '${seen ?? await version(id)}',
        'requestId': actionKey(serial),
      };

  /// Calls the HTTP endpoint using Serverpod's normal serialization.
  Future<IncidentActionResult> action(
    String name,
    Map<String, Object?> input,
  ) => client.callServerEndpoint<IncidentActionResult>(
    'incidentOperator',
    name,
    input,
  );

  /// Returns all operator effects without including any private note body.
  Future<List<Fields>> ledger() => p.rows('''
    SELECT entity_id,entity_version,change_kind,actor_ref,occurred_at,related_incident_id,cause_event_id,cause_raw_id
    FROM activity WHERE entity_kind='incident' AND actor_kind='operator' ORDER BY id
  ''');
}

/// Matches a sanitized public refusal returned by the real HTTP client.
Matcher operatorRefuses(String code) => throwsA(
  isA<IncidentOperatorException>().having((e) => e.code, 'code', code),
);
