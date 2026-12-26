@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/output_process.dart';

const _lab = 'docs/verification/m2-real-feeds/drive.py';
const _recipe = 'tool/evaluation/bundle/dead-letters';
const _labSource = '11111111-1111-4111-8111-111111111115';
const _api = "('127.0.0.1', 18080)";
const _labApi = 'http://127.0.0.1:18080';

typedef _Run = ({int status, String out, String err});

/// The shipped scripts, with only the fixed API port replaced.
Directory _scripts(ChildServer child) {
  final files = Directory.systemTemp.createTempSync('correlia-lab-');
  addTearDown(() => files.deleteSync(recursive: true));
  for (final path in [_lab, _recipe]) {
    final shipped = File('../$path').readAsStringSync();
    expect(shipped, contains(path == _recipe ? _api : _labApi));
    File('${files.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        shipped
            .replaceFirst(_api, "('127.0.0.1', ${child.apiPort})")
            .replaceFirst(_labApi, 'http://127.0.0.1:${child.apiPort}'),
      );
  }
  // A leftover of the retired machine access.
  File('${files.path}/operator-token').writeAsStringSync(outputToken);
  return files;
}

void main() {
  test('the lab lists its malformed row as a signed-in person', () async {
    await withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      const admin = 'lab-admin@example.test';
      await p.claimAdmin(child, admin);
      for (final source in [_labSource, outputSource]) {
        await pg.seedPayload('''
          WITH raw AS (
            INSERT INTO raw_inbox (observed_at,raw_id,source_id,body,body_sha256,content_type,status)
            VALUES (now(),gen_random_uuid(),'$source',convert_to('raw-canary','UTF8'),'digest','application/json','failed')
            RETURNING observed_at,raw_id,source_id
          ) SELECT correlia_record_raw_failure(observed_at,raw_id,source_id,NULL,'invalid_type','alerts[0].labels',now()) FROM raw
        ''');
      }
      final files = _scripts(child);

      Future<_Run> deadList(
        String email,
        String Function(String mailed) typed,
      ) async {
        late Process run;
        late Future<String> out;
        late Future<void> drained;
        final err = StringBuffer();
        final mailed = await p.codeAfter(child, email, () async {
          run = await Process.start(
            'python3',
            [_lab, 'dead-list', email],
            workingDirectory: files.path,
            environment: {'LAB': files.path},
          );
          out = run.stdout.transform(utf8.decoder).join();
          final asked = Completer<void>();
          drained = run.stderr.transform(utf8.decoder).listen((text) {
            err.write(text);
            if (!asked.isCompleted && '$err'.contains('Code requested.\n')) {
              asked.complete();
            }
          }).asFuture<void>();
          await Future.any([asked.future, drained]);
          expect(asked.isCompleted, isTrue, reason: '$err');
        });
        final code = typed(mailed);
        run.stdin.writeln(code);
        await run.stdin.close();
        await drained;
        final result = (
          status: await run.exitCode,
          out: await out,
          err: '$err',
        );
        for (final private in {mailed, code}) {
          expect(result.out + result.err, isNot(contains(private)));
        }
        return result;
      }

      Future<Object?> sessions() async => (await pg.execute(
        'SELECT count(*) FROM serverpod_auth_core_session',
      )).single.single;
      final before = await sessions();

      final listed = await deadList(admin, (code) => code);
      expect(listed.status, 0, reason: listed.err);
      final page = QueueFailurePage.fromJson(
        jsonDecode(listed.out) as Map<String, Object?>,
      );
      expect(page.failures.single.scopeId, _labSource);
      expect(page.failures.single.errorClass, 'invalid_type');
      expect(page.failures.single.fieldPath, 'alerts[0].labels');
      expect(listed.out, isNot(contains('raw-canary')));
      expect(
        listed.out,
        isNot(contains(base64Encode(utf8.encode('raw-canary')))),
      );
      expect(await sessions(), before, reason: 'the run ends its session');

      final wrong = await deadList(
        admin,
        (code) => '${(int.parse(code) + 1) % 1000000}'.padLeft(6, '0'),
      );
      expect(wrong, (
        status: 1,
        out: '',
        err:
            'Code requested.\nSign-in failed. Nothing was listed or replayed.\n',
      ));

      await p.join(child, 'viewer', PersonRole.viewer);
      await p.join(child, 'operator');
      final signedIn = await sessions();
      for (final name in ['viewer', 'operator']) {
        final denied = await deadList('$name@example.test', (code) => code);
        expect((denied.status, denied.out), (1, ''), reason: name);
        expect(denied.err, contains('Correlia refused.'));
        expect(await sessions(), signedIn);
      }
    });
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('the lab reads status and alerts as a signed-in person', () async {
    await withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      const viewer = 'viewer@example.test';
      const operator = 'operator@example.test';
      await p.join(child, 'viewer', PersonRole.viewer);
      await p.join(child, 'operator');
      final files = _scripts(child);
      Future<Object?> sessions() async => (await pg.execute(
        'SELECT count(*) FROM serverpod_auth_core_session',
      )).single.single;
      final before = await sessions();

      Future<_Run> read(
        String command,
        String email, [
        String Function(String mailed)? typed,
      ]) async {
        late Process run;
        late Future<String> out;
        late StreamIterator<String> prompts;
        final err = StringBuffer();
        final code = await p.codeAfter(child, email, () async {
          run = await Process.start(
            'python3',
            [_lab, command, '--email', email],
            workingDirectory: files.path,
            environment: {'LAB': files.path},
          );
          out = run.stdout.transform(utf8.decoder).join();
          prompts = StreamIterator(run.stderr.transform(utf8.decoder));
          expect(await prompts.moveNext(), isTrue);
          err.write(prompts.current);
        });
        run.stdin.writeln(typed?.call(code) ?? code);
        while (await prompts.moveNext()) {
          err.write(prompts.current);
        }
        expect(await sessions(), before, reason: 'the run ends its session');
        return (status: await run.exitCode, out: await out, err: '$err');
      }

      const prompt = 'Six-digit code: ';
      final snapshot = await read('snapshot', viewer);
      expect((snapshot.status, snapshot.err), (0, prompt));
      expect(
        AlertSnapshot.fromJson(
          jsonDecode(snapshot.out) as Map<String, Object?>,
        ).alerts,
        isEmpty,
      );
      final status = await read('status', operator);
      expect((status.status, status.err), (0, prompt));

      expect(await read('status', viewer), (
        status: 1,
        out: '',
        err: '${prompt}Sign in as an operator or admin.\n',
      ));
      expect(await read('snapshot', viewer, (_) => 'x'), (
        status: 1,
        out: '',
        err: '${prompt}Correlia could not sign you in.\n',
      ));
    });
  }, timeout: const Timeout(Duration(minutes: 4)));
}
