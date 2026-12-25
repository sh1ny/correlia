@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, Process;

import 'package:correlia_client/correlia_client.dart' as rpc;
import 'package:correlia_server/src/generated/protocol.dart' show PersonRole;
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/people/sign_in_mail.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../../tool/simulate_cli.dart';
import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/icinga2_pipeline.dart' show clearPipelineTables;
import '../support/ingest_schema.dart';
import '../support/secret_fixture.dart';
import '../support/sign_in_fixture.dart';
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;
import 'ingest_config_test.dart' as fixture;
import 'pipeline_test.dart' as support;

const _output = '33333333-3333-4333-8333-333333333333';

typedef _Run = ({int status, String out, String err});

/// Runs the real command and answers its prompts with [email] and what [typed]
/// gives, once the code can be used.
Future<_Run> _command(
  Session session,
  List<String> args, {
  String email = '',
  FutureOr<String> Function()? typed,
}) async {
  final process = await Process.start(Platform.resolvedExecutable, [
    // Without `run`, which writes its own progress to stderr.
    'tool/simulate.dart',
    '--server',
    'http://127.0.0.1:${session.serverpod.server.port}/',
    ...args,
  ]);
  final out = process.stdout.transform(utf8.decoder).join();
  final err = StringBuffer();
  final answers = {'Email address: ': () => email, 'Six-digit code: ': ?typed};
  await for (final text in process.stderr.transform(utf8.decoder)) {
    err.write(text);
    for (final prompt in [...answers.keys]) {
      if ('$err'.contains(prompt)) {
        process.stdin.writeln(await answers.remove(prompt)!());
      }
    }
  }
  return (status: await process.exitCode, out: await out, err: '$err');
}

Future<void> _publish(Session session) async {
  final repository = IngestConfigRepository(
    session,
    secretStore: testSecretStore,
  );
  final active = await repository.activeSnapshot();
  await repository.publishConfig(
    {
      'format_version': 2,
      'revision': ((active?['revision'] as int?) ?? 0) + 1,
      'expected_active_snapshot': active?['snapshotId'],
      'sources': [
        {
          'id': fixture.sourceId,
          'kind': 'alertmanager',
          'enabled': true,
          'credentials': [
            {'type': 'bearer', 'ref': 'token'},
          ],
          'output_ids': [fixture.outputId],
        },
      ],
      'outputs': [
        for (final id in [fixture.outputId, _output])
          {
            'id': id,
            'kind': 'webhook',
            'url': 'http://127.0.0.1:9099/events',
            'signing_key_ref': 'key',
          },
      ],
      'matcher': {
        'language': 'matcher',
        'version': 1,
        'rules': [
          {
            'id': 'label-it',
            'when': {'field': 'summary', 'op': 'exists'},
            'actions': [
              {'type': 'set_label', 'key': 'team', 'value': 'ops'},
            ],
          },
        ],
      },
    },
    {'token': fixture.token(1), 'key': fixture.token(2)},
    runMode: 'test',
  );
}

void main() {
  withServerpod(
    'Simulator command line',
    (builder, _) {
      late Session session;
      late rpc.Client client;
      late RecordingMail mail;

      Future<Object?> sessions() async => (await session.db.unsafeQuery(
        'SELECT count(*) FROM serverpod_auth_core_session',
      )).single.single;

      /// The code that the command's own request brings to [email].
      Future<String> Function() freshCode(String email) {
        final earlier = mail.sent.length;
        return () async {
          await signInWork();
          expect(mail.sent.skip(earlier).single.address, email);
          return mail.codeFor(email);
        };
      }

      setUp(() async {
        session = builder.build();
        await initializeIngestSchema(session);
        await clearPipelineTables(session);
        await _publish(session);
        (:client, :mail, token: _) = await signedInCaller(
          session,
          PersonRole.incidentOperator,
        );
      });

      test('trace_a_stored_event', () async {
        await support.seed(session, [
          payload.alert(
            startsAt: '2026-11-10T12:00:00Z',
            labels: {'alertname': 'Example'},
          ),
        ]);
        final worker = PipelineRepository(
          session,
          clock: () => support.now,
          elapsedForTest: () => Duration.zero,
        );
        expect(await worker.pinOne(), isTrue);
        expect(await worker.processOne(), isTrue);
        final event = (await session.db.unsafeQuery(
          'SELECT event_id::text, observed_at FROM events',
        )).single;

        final out = StringBuffer();
        final err = StringBuffer();
        final code = await runSimulate(
          [
            '--event-id',
            event[0]! as String,
            '--observed-at',
            (event[1]! as DateTime).toUtc().toIso8601String(),
          ],
          client.ruleSimulator.simulate,
          out,
          err,
        );

        expect(err.toString(), isEmpty);
        expect(code, 0);
        final text = out.toString();
        expect(text, contains('rule label-it: matched'));
        expect(text, contains('summary exists: matched'));
        expect(text, contains('action 0 label team = ops: staged (applied)'));
        expect(text, contains('team=ops (matcher)'));
        expect(text, contains('stored snapshot:'));
      });

      test('malformed_timestamp_against_the_running_endpoint', () async {
        // No offset, and a date that does not exist: the running endpoint
        // rejects both as invalid input, and the CLI prints that error.
        for (final text in ['2026-11-10T12:00:00', '2026-02-30T12:00:00Z']) {
          final out = StringBuffer();
          final err = StringBuffer();
          final code = await runSimulate(
            [
              '--event-id',
              '11111111-1111-4111-8111-111111111111',
              '--observed-at',
              text,
            ],
            client.ruleSimulator.simulate,
            out,
            err,
          );
          expect(code, isNonZero, reason: text);
          expect(
            err.toString(),
            contains('error: invalid_input'),
            reason: text,
          );
          expect(err.toString(), contains('field: observedAt'), reason: text);
          expect(out.toString(), isEmpty, reason: text);
        }
      });

      test('the_executable_traces_a_stored_event', () async {
        await support.seed(session, [
          payload.alert(
            startsAt: '2026-11-10T12:00:00Z',
            labels: {'alertname': 'Example'},
          ),
        ]);
        final worker = PipelineRepository(
          session,
          clock: () => support.now,
          elapsedForTest: () => Duration.zero,
        );
        expect(await worker.pinOne(), isTrue);
        expect(await worker.processOne(), isTrue);
        final event = (await session.db.unsafeQuery(
          'SELECT event_id::text, observed_at FROM events',
        )).single;

        final email = '${const Uuid().v4()}@example.test';
        await addPerson(session, email, role: PersonRole.incidentOperator);
        final before = await sessions();
        final key = [
          '--event-id',
          event[0]! as String,
          '--observed-at',
          (event[1]! as DateTime).toUtc().toIso8601String(),
        ];

        // The real entry point, its --server option and its own session.
        final run = await _command(
          session,
          key,
          email: email,
          typed: freshCode(email),
        );

        expect(
          (run.status, run.err),
          (0, 'Email address: Six-digit code: '),
        );
        expect(run.out, contains('rule label-it: matched'));
        expect(
          run.out,
          contains('action 0 label team = ops: staged (applied)'),
        );
        expect(run.out, contains('stored snapshot:'));
        expect(run.out, isNot(contains(mail.codeFor(email))));
        expect(await sessions(), before, reason: 'the run ends its session');
      });

      test('refused command prints no trace or secret', () async {
        final viewer = '${const Uuid().v4()}@example.test';
        final operator = '${const Uuid().v4()}@example.test';
        await addPerson(session, viewer);
        await addPerson(session, operator, role: PersonRole.incidentOperator);
        final before = await sessions();
        const prompts = 'Email address: Six-digit code: ';
        const noSignIn = '${prompts}Correlia could not sign you in.\n';

        Future<void> refused(
          String email,
          FutureOr<String> Function() typed,
          String err,
        ) async {
          final run = await _command(
            session,
            [
              '--json',
              '--event-id',
              '11111111-1111-4111-8111-111111111111',
              '--observed-at',
              '2026-11-10T12:00:00Z',
            ],
            email: email,
            typed: typed,
          );
          expect(run, (status: 1, out: '', err: err));
          expect(await sessions(), before);
        }

        await refused(
          viewer,
          freshCode(viewer),
          '${prompts}Sign in as an operator or admin.\n',
        );
        final fresh = freshCode(operator);
        await refused(operator, () async => wrongCode(await fresh()), noSignIn);
        final delivered = mail.sent.length;
        await refused('stranger@example.test', () => '123456', noSignIn);
        final attempted = Completer<void>();
        mail.beforeSend = () {
          attempted.complete();
          throw const SignInMailFailure('refused');
        };
        await refused(operator, () async {
          await attempted.future;
          return wrongCode(mail.codeFor(operator));
        }, noSignIn);
        expect(mail.sent, hasLength(delivered));
      });

      test('help and local errors ask for no sign-in', () async {
        for (final (args, status) in [
          (['--help'], 0),
          (['--event-id', 'x'], 64),
          (['--event', '/nonexistent/event.json'], 64),
        ]) {
          final run = await _command(session, args);
          expect(run.status, status, reason: run.err);
          expect(run.out + run.err, contains('Usage: '));
          expect(run.err, isNot(contains('Email address:')));
        }
        expect(mail.sent, isEmpty);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
