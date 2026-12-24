# Experiment: how the new tests behave on today's script

Run on 2026-12-24 in WSL (Python 3.12.3, Dart from mise) with `tool/evaluation/bundle/dead-letters` as it is on main at 1d9e9130. The test file and the changed script were throwaway copies and are not committed as code.

To repeat it, save the test below as `tool/test/dead_letters_test.dart` and run this in `tool/`:

```sh
mise exec -- dart test test/dead_letters_test.dart -r expanded
```

After pre-ship review round 1, the committed test also lifts the script's 30-second request limit for the fake server. The test below still has that limit. `evidence/broken-variants.md` has the results with the committed test.

## Today's script

| Test | Result | What today's script did |
|---|---|---|
| a dropped sign-out warns after a refused viewer | fails | Printed only "Correlia did not answer. List the failures again before you repeat a replay." No warning, no "Correlia refused". Exit code 1 |
| a dropped sign-out warns after an empty replay | fails | Printed `"queued": 0`, then the same message. No warning, no "Nothing was replayed". Exit code 1 |
| a dropped sign-out warns after a completed replay | fails | Printed `"queued": 1`, then the same message, which puts the replay in doubt. No warning. Exit code 1 |
| a refused sign-out warns after a completed replay | passes | Printed the result and the warning. Exit code 1 |
| an interrupted sign-out warns after a refused viewer | fails | No warning, no "Correlia refused". Exit code 130 |
| an interrupted sign-out warns after a completed replay | fails | Printed the result and no warning. Exit code 130 |
| an interrupted replay signs out | passes | Asked for the sign-out. Exit code 130 |
| an interrupted replay warns when the sign-out is dropped | fails | Printed "Correlia did not answer. ..." and no warning. Exit code 1 |
| Ctrl-D at the code prompt ends with a short message | fails | Printed a traceback that ends in `EOFError`. Exit code 1 |

Two tests pass today because the script already behaves that way. The next table shows that each fails when that behaviour is broken.

## With the fix from design D5, and with parts of it broken

Undo each edit before the next one.

| Script | Tests that fail |
|---|---|
| The fix from D5 | none, all nine pass |
| Today's script without the fix, status ignored: `token)[0] == 200` becomes `token)[0] > 0` | the seven that fail today, and the refused sign-out |
| The fix, status ignored in the same way | the refused sign-out |
| The fix, no warning: the `print` of the warning becomes `pass` | the three dropped, the refused and the two interrupted sign-outs, and the interrupted replay with a dropped sign-out |
| The fix, `raise SystemExit(1)` after the `finally` becomes `pass` | the dropped, refused and interrupted sign-out after a completed replay |
| The fix, no sign-out sent: the call becomes `signed_out = False` | all except Ctrl-D |
| The fix, only `Failed` caught around the sign-out | the two interrupted sign-outs |
| The fix, only `KeyboardInterrupt` caught there | the three dropped sign-outs, and the interrupted replay with a dropped sign-out |
| The fix, exit code 130 becomes 1 | the two interrupted replays |

The start code prints `^C` when the interrupt arrives, and the tests expect it. With `script.kill(ProcessSignal.sigint)` taken out of the test, the two interrupted sign-outs and the two interrupted replays fail on the fixed script.

## Other checks of the fixed script

- 15 runs in a row passed in a private network namespace. For the first 100 seconds of 106, another program held port 18080 there. It got no connection.
- Three runs passed while busy loops, two per CPU, kept the machine loaded.
- A run started in the background from `sh` passed. Such a shell makes its children ignore Ctrl-C, so the start code sets its own handler.
- With `GITHUB_ACTIONS=true`, the output listed all nine tests by name.
- When an earlier version of the terminal test was made to fail before it typed anything, no script process was left running. The teardown has not changed since.

Not shown: a run on GitHub's runner. The builder checks that in the CI logs.

## The test

```dart
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// Runs the shipped script as its own program, with every connection it opens
/// sent to the port in the first argument. The script has no setting for its
/// address, and its real port, 18080, stays unused.
///
/// Ctrl-C prints `^C`, so a test can tell it from a connection that timed out.
const _redirect = '''
import runpy, signal, socket, sys
def interrupt(*_):
    print('^C', file=sys.stderr, flush=True)
    raise KeyboardInterrupt
signal.signal(signal.SIGINT, interrupt)
port, connect = int(sys.argv.pop(1)), socket.create_connection
socket.create_connection = lambda _, *rest: connect(('127.0.0.1', port), *rest)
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
```
