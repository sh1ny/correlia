@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// Runs the shipped script as its own program, with every connection it opens
/// sent to the port in the first argument.
///
/// The script has no setting for its address, so the tests redirect its
/// connections. Its real port, 18080, stays unused. The redirected connections
/// wait without a limit, so a slow machine cannot trip the script's 30 seconds.
///
/// Ctrl-C prints `^C`, so a test shows that the interrupt arrived.
const _redirect = '''
import runpy, signal, socket, sys
def interrupt(*_):
    print('^C', file=sys.stderr, flush=True)
    raise KeyboardInterrupt
signal.signal(signal.SIGINT, interrupt)
port, connect = int(sys.argv.pop(1)), socket.create_connection
socket.create_connection = lambda *_: connect(('127.0.0.1', port), None)
sys.argv.pop(0)
runpy.run_path(sys.argv[0], run_name='__main__')
''';

/// Runs its arguments in a new terminal and passes on their exit code. When it
/// is stopped, it closes the terminal and waits for the program to exit.
const _terminal = '''
import os, pty, signal, sys
def stop(*_):
    os.closerange(3, 256)
    os.wait()
    sys.exit(1)
signal.signal(signal.SIGTERM, stop)
sys.exit(os.waitstatus_to_exitcode(pty.spawn(sys.argv[1:])))
''';

const _unconfirmed =
    'Could not sign out. The session stays valid until it expires.\n';
const _refused =
    'Correlia refused. Check that you are an operator or admin and that the '
    'values are right.\n';
const _completed = '{\n  "queued": 1\n}\n';
const _replay = ['replay', '7'];

typedef _Answer = FutureOr<void> Function(HttpRequest request, Process script);

void main() {
  for (final (name, args, answer, printed, error) in [
    (
      'a refused viewer',
      ['list'],
      _reply(403),
      '',
      _refused,
    ),
    (
      'an empty replay',
      _replay,
      _reply(200, '{"queued": 0}'),
      '{\n  "queued": 0\n}\n',
      'Nothing was replayed.\n',
    ),
    ('a completed replay', _replay, _queued, _completed, ''),
  ]) {
    test('a dropped sign-out warns after $name', () async {
      expect(await _run(args, answer, _drop), (
        status: 1,
        out: printed,
        err: 'Code requested.\n$_unconfirmed$error',
      ));
    });
  }

  test('a refused sign-out warns after a completed replay', () async {
    expect(await _run(_replay, _queued, _reply(500)), (
      status: 1,
      out: _completed,
      err: 'Code requested.\n$_unconfirmed',
    ));
  });

  for (final (name, args, answer, printed, error) in [
    ('a refused viewer', ['list'], _reply(403), '', _refused),
    ('a completed replay', _replay, _queued, _completed, ''),
  ]) {
    test('an interrupted sign-out warns after $name', () async {
      expect(await _run(args, answer, _interrupt), (
        status: 1,
        out: printed,
        err: 'Code requested.\n^C\n$_unconfirmed$error',
      ));
    });
  }

  for (final (name, signOut, warning) in [
    ('signs out', _reply(200), ''),
    ('warns when the sign-out is dropped', _drop, _unconfirmed),
  ]) {
    test('an interrupted replay $name', () async {
      expect(await _run(_replay, _interrupt, signOut), (
        status: 130,
        out: '',
        err: 'Code requested.\n^C\n$warning',
      ));
    });
  }

  test('Ctrl-D at the code prompt ends with a short message', () async {
    final calls = <String>[];
    final script = await _start(['list'], calls, const {}, terminal: true);
    final screen = StringBuffer();
    var typed = false;
    await for (final text in script.stdout.transform(utf8.decoder)) {
      screen.write(text);
      if (!typed && '$screen'.endsWith('Code: ')) {
        typed = true;
        script.stdin.add([4]);
        await script.stdin.flush();
      }
    }
    expect(
      '$screen',
      'Code requested.\r\nCode: That is not a six-digit code. '
          'Nothing was listed or replayed.\r\n',
    );
    expect(await script.exitCode, 1);
    expect(calls, ['/codeSignIn/requestCode null']);
  });
}

/// Runs the script with a code. The fake server meets its queue call with
/// [answer] and its sign-out with [signOut].
Future<({int status, String out, String err})> _run(
  List<String> args,
  _Answer answer,
  _Answer signOut,
) async {
  final calls = <String>[];
  final queueCall = '/deadLetter/${args.first}';
  const signOutCall = '/serverpod_auth_core.status/signOutDevice';
  final script = await _start(args, calls, {
    '/codeSignIn/signIn': _reply(200, '{"token": "session"}'),
    queueCall: answer,
    signOutCall: signOut,
  });
  script.stdin.writeln('123456');
  await script.stdin.close();
  final (out, err) = await (
    script.stdout.transform(utf8.decoder).join(),
    script.stderr.transform(utf8.decoder).join(),
  ).wait;
  final status = await script.exitCode;
  expect(calls, [
    '/codeSignIn/requestCode null',
    '/codeSignIn/signIn null',
    '$queueCall Bearer session',
    '$signOutCall Bearer session',
  ], reason: err);
  return (status: status, out: out, err: err);
}

/// Starts the script against a fake server that records each path with its
/// authorization in [calls] and accepts every path that [answers] leaves out.
Future<Process> _start(
  List<String> args,
  List<String> calls,
  Map<String, _Answer> answers, {
  bool terminal = false,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  final script = await Process.start('python3', [
    if (terminal) ...['-c', _terminal, 'python3'],
    '-c',
    _redirect,
    '${server.port}',
    'evaluation/bundle/dead-letters',
    'you@example.test',
    ...args,
  ]);
  addTearDown(() {
    script.kill();
    return script.exitCode;
  });
  server.listen((request) async {
    await request.drain<void>();
    final path = request.uri.path;
    calls.add('$path ${request.headers.value('authorization')}');
    await (answers[path] ?? _reply(200))(request, script);
  });
  return script;
}

final _queued = _reply(200, '{"queued": 1}');

_Answer _reply(int status, [String body = '{}']) => (request, _) {
  request.response
    ..statusCode = status
    ..write(body);
  return request.response.close();
};

Future<void> _drop(HttpRequest request, Process _) async =>
    (await request.response.detachSocket(writeHeaders: false)).destroy();

/// Presses Ctrl-C while the request waits, and never answers it.
void _interrupt(HttpRequest _, Process script) =>
    script.kill(ProcessSignal.sigint);
