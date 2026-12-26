import 'dart:convert';

import 'package:test/test.dart';

import 'install.dart';

const _source = 'a63282a7-6aa6-4d61-97c3-66ff84362db1';
const _guard = Timeout(Duration(minutes: 8));
Future<void> _fixture(
  EvaluationInstall install,
  String name, {
  DateTime? startsAt,
  DateTime? endsAt,
}) async {
  final result = await install.http(
    18082,
    '/hooks/alertmanager/$_source',
    payload: fixturePayload(name, startsAt: startsAt, endsAt: endsAt),
    bearer: await install.bearer(),
  );
  expect(result.status, 202, reason: result.body);
}

Future<String> _incidence(EvaluationInstall install, String name) =>
    install.observe(() async {
      final result = await install.sql(
        "SELECT id FROM incidents WHERE display_parts::text LIKE '%$name%'",
      );
      return result.isEmpty ? null : result;
    });

Future<void> _holdOutput(EvaluationInstall install) async {
  await install.broker(['--configure', '{"max_msg_size": 64}']);
}

Future<void> _releaseOutput(EvaluationInstall install) async {
  await install.broker(['--configure', '{"max_msg_size": -1}']);
}

String _outputOf(String name, String incident) =>
    """(
  convert_from(o.payload, 'UTF8') LIKE '%$name%'
  OR convert_from(o.payload, 'UTF8')::jsonb->'data'->>'incident_id' = '$incident'
)""";

const _initialOutputs = ['event', 'opened', 'threshold_crossed'];

Future<List<int>> _dead(
  EvaluationInstall install,
  String name,
  String incident,
) => install.observe(() async {
  final result = await install.sql("""
    SELECT jsonb_agg(jsonb_build_object(
      'status', o.status, 'reason', o.dead_reason, 'occurrence', l.occurrence_id,
      'kind', coalesce(convert_from(o.payload, 'UTF8')::jsonb->'data'->>'change_kind', 'event')
    ))
    FROM outbox o LEFT JOIN pipeline_dead_letter l
      ON l.kind='delivery' AND (l.work_at,l.work_id)=(o.created_at,o.delivery_id)
    WHERE ${_outputOf(name, incident)};
  """);
  if (result.isEmpty) return null;
  final rows = (jsonDecode(result) as List<Object?>)
      .cast<Map<String, Object?>>();
  expect(
    rows.map((row) => row['status']),
    isNot(contains('delivered')),
    reason: 'The test-owned JetStream accepted oversized output',
  );
  if (rows.any((row) => row['status'] != 'dead')) return null;
  expect(rows.map((row) => row['kind']), unorderedEquals(_initialOutputs));
  expect(rows.map((row) => row['reason']), everyElement('payload_too_large'));
  return rows.map((row) => row['occurrence']! as int).toList();
});

void main() {
  test('signed_in_maintenance_uses_the_shipped_recipe', () async {
    const admin = 'installer@example.test';
    const maintainer = 'maintainer@example.test';
    const operator = 'operator@example.test';
    const viewer = 'viewer@example.test';
    const name = 'RepairedDestination';
    final install = await EvaluationInstall.create();
    await install.prepare();
    await install.withMail(['up', '--wait']);
    await install.claimAdmin(admin);
    final token = await install.signIn(admin);
    for (final (email, role) in [
      (maintainer, 'admin'),
      (operator, 'incidentOperator'),
      (viewer, 'viewer'),
    ]) {
      final invited = await install.http(
        18080,
        '/people/invite',
        payload: {'email': email, 'role': role},
        bearer: token,
      );
      expect(invited.status, 200, reason: invited.body);
    }
    await _holdOutput(install);
    await _fixture(install, name);
    final incident = await _incidence(install, name);
    final occurrences = await _dead(install, name, incident);
    Future<String> sessions() =>
        install.sql('SELECT count(*) FROM serverpod_auth_core_session');
    Future<String> replays() => install.sql(
      "SELECT actor_ref FROM activity WHERE change_kind='dead_letter_replayed'",
    );
    final signedIn = await sessions();

    final chosen = occurrences.first;
    for (final args in [
      ['list'],
      ['replay', '$chosen'],
    ]) {
      final wrong = await install.deadLetters(viewer, args, wrongCode: true);
      expect(wrong, (
        status: 1,
        out: '',
        err:
            'Code requested.\nSign-in failed. Nothing was listed or replayed.\n',
      ));
      for (final email in [viewer, operator]) {
        final denied = await install.deadLetters(email, args);
        expect((denied.status, denied.out), (1, ''), reason: email);
        expect(denied.err, contains('Correlia refused.'));
      }
    }
    expect(await replays(), isEmpty);
    expect(await sessions(), signedIn, reason: 'a refused run signs out');

    final found = <int>[];
    String? continuation;
    do {
      final listed = await install.deadLetters(maintainer, [
        'list',
        '--limit',
        '2',
        if (continuation != null) ...['--continuation', continuation],
      ]);
      expect(listed.status, 0, reason: listed.err);
      expect(listed.err, 'Code requested.\n');
      final page = jsonDecode(listed.out) as Map<String, Object?>;
      expect(page.keys, {
        '__className__',
        'failures',
        if (page.containsKey('continuation')) 'continuation',
      });
      final failures = (page['failures']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(failures.length, lessThanOrEqualTo(2));
      found.addAll(failures.map((failure) => failure['occurrence']! as int));
      continuation = page['continuation'] as String?;
    } while (continuation != null);
    expect(found, unorderedEquals(occurrences));

    final [delivery, original] = (await install.sql('''
      SELECT o.delivery_id, encode(sha256(o.payload), 'hex')
      FROM outbox o JOIN pipeline_dead_letter l
        ON (l.work_at,l.work_id)=(o.created_at,o.delivery_id)
      WHERE l.kind='delivery' AND l.occurrence_id=$chosen;
    ''')).split('|');
    await _releaseOutput(install);
    final replayed = await install.deadLetters(maintainer, [
      'replay',
      '$chosen',
    ]);
    expect(replayed.status, 0, reason: replayed.err);
    expect(replayed.err, 'Code requested.\n');
    expect(jsonDecode(replayed.out), {
      '__className__': 'QueueReplayResult',
      'queued': 1,
      'refused': 0,
      'items': [
        {
          '__className__': 'QueueReplayItem',
          'occurrence': chosen,
          'outcome': 'queued',
        },
      ],
    });
    await install.observe(() async {
      final status = await install.sql(
        "SELECT status FROM outbox WHERE delivery_id='$delivery'",
      );
      return status == 'delivered' ? true : null;
    });
    expect(jsonDecode(await install.broker(['--digests'])), [original]);
    final person = await install.sql(
      "SELECT 'person:' || id FROM person WHERE email='$maintainer'",
    );
    expect(await replays(), person);
    expect(await sessions(), signedIn, reason: 'every run ends its session');
  }, timeout: _guard);
}
