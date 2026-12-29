@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/sign_in_process.dart' show wholeCode;

void main() {
  test(
    'the team example signs in, sends calls and always signs out',
    () => withOperatorProcess((p) async {
      final child = await p.start();
      final pg = await p.connect();
      final people = await p.admin(child);
      await people.invite('sam@example.test', .viewer);
      final viewer = (await p.join(child, 'viewer', .viewer)).token;
      Future<List<List<Object?>>> rows(String sql) => pg.execute(sql);
      Future<Object?> sessions() async => (await rows(
        'SELECT count(*) FROM serverpod_auth_core_session',
      )).single.single;
      final before = await sessions();
      Future<List<List<Object?>>> members() => rows(
        'SELECT m.team_id,p.email,m.role FROM team_member m '
        'JOIN person p ON p.id=m.person_id ORDER BY p.email',
      );

      /// Posts a role edit for Sam with [fields] added or replaced.
      Future<OperatorWireReply> setSam(
        Map<String, Object?> fields,
        String? token,
      ) => operatorRpc(
        child,
        'setMember',
        {'key': 'payments', 'email': 'sam@example.test', ...fields},
        token: token,
        endpoint: 'teams',
      );

      var admins = 0;

      /// Runs the example with [lines] as a new admin, because one address
      /// gets only a few codes an hour. Then checks that nothing secret was
      /// printed and the session is over.
      Future<({int code, String out, String err})> session(
        List<String> lines, {
        bool interrupt = false,
      }) async {
        final email = 'admin${++admins}@example.test';
        await people.invite(email, .admin);
        final run = await _Session.start(p, child, email);
        run.write(lines);
        if (interrupt) run.process.kill(ProcessSignal.sigint);
        final code = await run.process.exitCode;
        final (out, err) = (await run.out, await run.err);
        expect('$out$err', isNot(contains(RegExp(r'[\w+/=-]{40}'))));
        expect('$out$err', isNot(contains(wholeCode(run.code))));
        expect(err, isNot(contains('Traceback')));
        expect(await sessions(), before, reason: err);
        return (code: code, out: out, err: err);
      }

      const sam = '"key":"payments","email":"sam@example.test"';
      const other = '"key":"payments","email":"viewer@example.test"';
      final made = await session([
        r'teams/create {"key":"payments","name":"Caf\u00e9"}',
        'teams/setMember {$sam,"role":"operator"}',
        'teams/listMembers {"key":"payments","after":null}',
        '',
      ]);
      expect(made.code, 0, reason: made.err);
      final [_, create, set, list] = const LineSplitter().convert(made.out);
      expect(create, allOf(startsWith('200 {'), contains(r'Caf\u00e9')));
      expect(set, startsWith('200'));
      expect(list, contains('sam@example.test'));
      final granted = await members();
      expect(granted, [
        ['payments', 'sam@example.test', 'operator'],
      ]);

      // The server refuses every request that does not name a role or `remove`.
      const missing = 'Missing required query parameter: role';
      Matcher refusal(String type, String reason) =>
          allOf(contains(type), contains('"reason":"$reason"'));
      final notAdmin = refusal('PeopleException', 'notAdmin');
      final invalidRole = refusal('TeamException', 'invalidRole');
      for (final (role, forViewer, forAdmin) in [
        (<String, Object?>{}, equals(missing), equals(missing)),
        ({'rol': 'operator'}, equals(missing), equals(missing)),
        ({'role': null}, equals(missing), equals(missing)),
        ({'role': 'Remove'}, notAdmin, invalidRole),
        ({'role': 'remove '}, notAdmin, invalidRole),
        ({'role': ''}, notAdmin, invalidRole),
      ]) {
        for (final (token, status, body) in [
          (null, 401, isEmpty),
          (viewer, 400, forViewer),
          (p.adminToken, 400, forAdmin),
        ]) {
          final reply = await setSam(role, token);
          expect(reply.status, status, reason: '$role: ${reply.body}');
          expect(reply.body, body, reason: '$role');
          expect(await members(), granted, reason: '$role');
        }
      }
      for (final (token, status, body) in [
        (null, 401, isEmpty),
        (viewer, 400, notAdmin),
      ]) {
        final reply = await setSam({'role': 'remove'}, token);
        expect(reply.status, status, reason: reply.body);
        expect(reply.body, body);
        expect(await members(), granted);
      }
      // A team and a person that do not exist give a viewer the same answer.
      final unknown = await setSam(
        {'key': 'none', 'email': 'nobody@example.test'},
        viewer,
      );
      expect((unknown.status, unknown.body), (400, missing));

      const choices = '"viewer", "operator" or "remove"';
      for (final (line, message) in [
        ('teams/setMember {$sam}', choices),
        ('teams/setMember {$sam,"rol":"operator"}', choices),
        ('teams/setMember {$sam,"role":null}', choices),
        ('teams/setMember {$sam,"role":"Remove"}', choices),
        ('teams/setMember {$sam,"role":["remove"]}', choices),
        ('me/get {}', 'Not sent'),
        ('teams/search []', 'Not sent'),
        ('teams/create {"key":"payments","name":"Again"}', 'was refused'),
      ]) {
        final failed = await session([
          line,
          'teams/setMember {$sam,"role":"remove"}',
          '',
        ]);
        expect(failed.code, 1, reason: line);
        expect(failed.err, contains(message));
        // Only the last line reached the server, which printed a reply.
        expect(
          failed.out,
          message == 'was refused' ? contains('\n400 ') : isNot(contains('\n')),
          reason: line,
        );
        expect(await members(), granted, reason: line);
      }
      expect((await session([], interrupt: true)).code, 130);
      final removed = await session([
        'teams/setMember {$other,"role":"viewer"}',
        'teams/setMember {$sam,"role":"remove"}',
        '',
      ]);
      expect(removed.code, 0, reason: removed.err);
      expect(await members(), [
        ['payments', 'viewer@example.test', 'viewer'],
      ]);
    }),
  );
}

/// One run of the example, signed in as the admin.
final class _Session {
  _Session._(this.process, this.code, this._signedIn, this.out, this.err);

  final Process process;

  /// The sign-in code the run used.
  final String code;
  final Future<bool> _signedIn;
  final Future<String> out;
  final Future<String> err;

  static Future<_Session> start(
    OperatorProcess p,
    ChildServer child,
    String email,
  ) async {
    final process = await Process.start('python3', [
      'tool/team_session.py',
      '--port',
      '${child.apiPort}',
    ]);
    addTearDown(process.kill);
    // The example may end before it has read every line.
    process.stdin.done.ignore();
    final out = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .asBroadcastStream();
    final signedIn = out.any((line) => line.startsWith('Signed in'));
    final output = out.join('\n');
    final errors = process.stderr.transform(utf8.decoder).join();
    final code = await p.codeAfter(
      child,
      email,
      () async => process.stdin.writeln(email),
    );
    process.stdin.writeln(code);
    final run = _Session._(process, code, signedIn, output, errors);
    if (!await run._signedIn) fail(await errors);
    return run;
  }

  void write(List<String> lines) => lines.forEach(process.stdin.writeln);
}
