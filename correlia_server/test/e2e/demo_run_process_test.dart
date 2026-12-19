@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_tool/correlia_tool.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../tool/demo/run_directory.dart';

const _guard = Timeout(Duration(minutes: 2));

void main() {
  late Directory checkout;
  late File helper;
  late List<DemoRun> runs;

  Future<DemoRun> reserve() async {
    final run = await DemoRun.reserve(checkout, helper: helper);
    runs.add(run);
    return run;
  }

  Future<DemoSweep> sweep([String? id]) =>
      DemoRun.sweep(checkout, helper: helper, id: id);

  setUp(() {
    checkout = createPrivateTree();
    helper = File(p.absolute('tool/demo/demo_os.py'));
    runs = [];
  });

  tearDown(() async {
    for (final run in runs) {
      await run.release();
    }
    checkout.deleteSync(recursive: true);
  });

  for (final (mode, grace, title) in [
    (
      DemoLaunchMode.nats,
      Duration.zero,
      'Runner leaves the guard in charge during its reap window',
    ),
    (
      DemoLaunchMode.guard,
      const Duration(seconds: 5),
      'Timed-out one-shot command leaves its guard to reap the writer',
    ),
  ]) {
    test(title, () async {
      final run = await reserve();
      final child = await run.launch(
        'slow-writer',
        mode,
        '/usr/bin/python3',
        [
          '-I',
          '-B',
          '-c',
          '''
import ctypes, signal
signal.signal(signal.SIGTERM, signal.SIG_IGN)
# Never leave the fixture running if the runner regresses and kills its guard.
assert ctypes.CDLL(None).prctl(1, signal.SIGKILL, 0, 0, 0) == 0
print("writer entered", flush=True)
signal.pause()
''',
        ],
      );
      addTearDown(child.stop);
      await child.waitForLine(RegExp(r'^writer entered$'));
      var advanced = false;
      final code = await runZoned(
        () => child.stop(grace: grace),
        zoneSpecification: ZoneSpecification(
          createTimer: (_, parent, zone, delay, callback) {
            // Advance the Dart clock past a premature hard-kill deadline.
            // The native guard still needs to escalate against its writer.
            if (!advanced &&
                delay > Duration.zero &&
                delay <= const Duration(seconds: 5)) {
              advanced = true;
              return parent.createTimer(zone, Duration.zero, callback);
            }
            return parent.createTimer(zone, delay, callback);
          },
        ),
      );
      expect(
        code,
        137,
        reason: 'the guard must reap its writer, not itself be killed',
      );
    }, timeout: _guard);
  }

  test(
    'Broker exit joins its log reader without inventing a stop receipt',
    () async {
      final run = await reserve();
      final child = await run.launch(
        'broker',
        DemoLaunchMode.nats,
        '/usr/bin/python3',
        [
          '-I',
          '-B',
          '-c',
          '''
import sys
print("broker entered", flush=True)
sys.stdin.buffer.read()
sys.stderr.write("x" * (128 << 10) + "\\nfinal broker line\\n")
''',
        ],
      );
      addTearDown(child.stop);
      await child.waitForLine(RegExp(r'^broker entered$'));
      expect(
        await child.waitForLine(
          RegExp(r'^final broker line$'),
          diagnostic: true,
          afterEmptyReadForTest: () async {
            await child.closeInput();
            expect(await child.exited, 0);
          },
        ),
        'final broker line',
      );
      expect(
        child.stderrFile.readAsStringSync(),
        endsWith('\nfinal broker line\n'),
      );
      expect(run.receipt('broker').existsSync(), isFalse);
      await run.release();
      expect(
        (await sweep(run.id)).retained[run.id],
        contains('no clean shutdown proof'),
      );
    },
    timeout: _guard,
  );

  for (final (label, missing, mismatched) in [
    ('Broker receipt alone keeps the run', true, false),
    ('Broker proof for the wrong writer keeps the run', false, true),
    ('Broker and reap receipts release the run after EOF', false, false),
  ]) {
    test(label, () async {
      final run = await reserve();
      const name = 'jetstream';
      final receipt = run.receipt(name);
      final records = receipt.parent.path;
      final child = await run.launch(
        name,
        DemoLaunchMode.nats,
        '/usr/bin/python3',
        [
          '-I',
          '-B',
          '-c',
          '''
import json, pathlib, sys
print("broker entered", flush=True)
sys.stdin.buffer.read()
receipt = pathlib.Path(sys.argv[1])
receipt.touch(mode=0o600)
receipt.write_text(json.dumps({"attempt": sys.argv[2]}) + "\\n")
print("broker stopped", flush=True)
''',
          receipt.path,
          run.attemptToken(name),
        ],
      );
      addTearDown(child.stop);
      await child.waitForLine(RegExp(r'^broker entered$'));
      await child.closeInput();
      expect(await child.exited, 0);
      expect(
        child.stdoutFile.readAsStringSync(),
        endsWith('\nbroker stopped\n'),
      );
      expect(jsonDecode(receipt.readAsStringSync()), {
        'attempt': run.attemptToken(name),
      });

      final start =
          jsonDecode(File(p.join(records, '$name.start')).readAsStringSync())
              as Map<String, Object?>;
      final tree = File(p.join(records, '$name.tree'));
      if (missing && tree.existsSync()) {
        tree.deleteSync();
      }
      if (mismatched) {
        tree.writeAsStringSync(
          '${jsonEncode({...start, 'pid': child.pid + 1})}\n',
        );
      }
      await run.release();
      final swept = await sweep(run.id);
      if (missing || mismatched) {
        expect(
          swept.retained[run.id],
          contains('no clean shutdown proof for $name'),
        );
        expect(run.directory.existsSync(), isTrue);
      } else {
        expect(swept.removed, contains(run.id));
        expect(run.directory.existsSync(), isFalse);
      }
      expect(run.lockFile.existsSync(), isTrue);
    }, timeout: _guard);
  }

  test('Parent EOF reaps owned helper commands and descendants', () async {
    final run = await reserve();
    final child = await run.launch(
      'build',
      DemoLaunchMode.guard,
      '/usr/bin/python3',
      [
        '-I',
        '-B',
        '-c',
        '''
import os, signal
nested = os.fork()
if nested == 0:
    os.setsid()
    print(os.getpid(), flush=True)
    for fd in (0, 1, 2):
        os.close(fd)
    signal.pause()
else:
    signal.pause()
''',
      ],
    );
    try {
      final pid = int.parse(await child.waitForLine(RegExp(r'^\d+$')));
      expect(Directory('/proc/$pid').existsSync(), isTrue);
      await child.closeInput();
      expect(await child.exited, isNot(0));
      expect(Directory('/proc/$pid').existsSync(), isFalse);
      await run.release();
      expect((await sweep(run.id)).removed, contains(run.id));
      expect(run.lockFile.existsSync(), isTrue);
    } finally {
      await child.closeInput();
    }
  }, timeout: _guard);

  for (final leaveWriter in [false, true]) {
    test(
      leaveWriter
          ? 'A surviving server writer blocks reuse after the ordinary receipt'
          : 'Server guard forwards EOF, reaps its child and allows a proved sweep',
      () async {
        final run = await reserve();
        final child = await run.launch(
          'server',
          DemoLaunchMode.server,
          '/usr/bin/python3',
          [
            '-I',
            '-B',
            '-c',
            '''
import json, os, sys
receipt, token, leave_writer, cleanup = sys.argv[1:]
if leave_writer == 'true':
    os.mkfifo(cleanup, 0o600)
    ready, ready_writer = os.pipe()
    if os.fork() == 0:
        os.setsid()
        os.close(ready)
        print(f'writer {os.getpid()}', flush=True)
        for fd in (0, 1, 2):
            os.close(fd)
        os.close(ready_writer)
        os.close(os.open(cleanup, os.O_RDONLY))
        os._exit(0)
    os.close(ready_writer)
    assert not os.read(ready, 1)
print(f'server {os.getpid()}', flush=True)
assert not sys.stdin.buffer.read(1)
with open(receipt, 'x', encoding='utf-8', opener=lambda path, flags: os.open(path, flags, 0o600)) as proof:
    proof.write(json.dumps({'attempt': token}) + '\\n')
''',
            run.receipt('server').path,
            run.attemptToken('server'),
            '$leaveWriter',
            p.join(run.directory.path, 'writer-cleanup'),
          ],
        );
        int? writer;
        if (leaveWriter) {
          final line = await child.waitForLine(RegExp(r'^writer \d+$'));
          writer = int.parse(line.split(' ').last);
        }
        try {
          expect(
            await child.waitForLine(RegExp(r'^server \d+$')),
            'server ${child.pid}',
          );
          await child.closeInput();
          expect(await child.exited, leaveWriter ? isNot(0) : 0);
          expect(Directory('/proc/${child.pid}').existsSync(), isFalse);
          if (writer != null) {
            expect(Directory('/proc/$writer').existsSync(), isFalse);
          }
          final writerProof = File(
            p.join(run.directory.path, 'attempts/server.tree'),
          );
          expect(writerProof.existsSync(), !leaveWriter);
          await run.release();
          final result = await sweep(run.id);
          if (leaveWriter) {
            expect(result.retained, contains(run.id));
          } else {
            expect(result.removed, contains(run.id));
          }
        } finally {
          if (leaveWriter && Directory('/proc/$writer').existsSync()) {
            // Release our fixture if the launch guard did not reap it. Do not
            // signal a PID that could have been reused.
            await Process.run('/usr/bin/python3', [
              '-I',
              '-B',
              '-c',
              'import os, sys; os.close(os.open(sys.argv[1], os.O_WRONLY | os.O_NONBLOCK))',
              p.join(run.directory.path, 'writer-cleanup'),
            ]);
          }
          await child.stop();
        }
      },
      timeout: _guard,
    );
  }

  for (final (attempt, title) in [
    (
      'failed-bind',
      "A reaped adopted writer disqualifies a failed server's bind proof",
    ),
    ('reused-bind', 'A reused command PID is counted as an adopted writer'),
  ]) {
    test(
      title,
      () async {
        helper = File(
          p.absolute('test/support/enrichment_demo_late_adoption.py'),
        );
        final run = await reserve();
        const port = 8123;
        final child = await run.launch(
          attempt,
          DemoLaunchMode.server,
          '/usr/bin/python3',
          [
            '-I',
            '-B',
            helper.path,
            'failed-server',
            checkout.path,
            run.id,
            attempt,
            '$port',
          ],
        );
        addTearDown(child.stop);
        expect(await child.exited.timeout(const Duration(seconds: 45)), 1);
        expect(
          File(
            p.join(run.directory.path, 'adoption-observed'),
          ).readAsStringSync(),
          'both waitable\n',
        );
        if (attempt == 'reused-bind') {
          expect(
            File(p.join(run.directory.path, 'pid-reuse-observed')).existsSync(),
            isTrue,
          );
        }
        expect(jsonDecode(run.receipt(attempt).readAsStringSync()), {
          'attempt': run.attemptToken(attempt),
          'bindPort': port,
        });
        await expectLater(
          run.verifyServerStop(attempt, child, [port, port + 1, port + 2]),
          throwsStateError,
        );
        final escaped = File(p.join(run.directory.path, 'unexpected-retry'));
        await expectLater(
          run.launch('retry', DemoLaunchMode.server, '/usr/bin/touch', [
            escaped.path,
          ]),
          throwsStateError,
        );
        expect(escaped.existsSync(), isFalse);
        await run.release();
        expect(
          (await sweep(run.id)).retained[run.id],
          contains('no clean shutdown proof'),
        );
      },
      timeout: _guard,
    );
  }

  test(
    'Exited adopted child cannot make the guard signal another process',
    () async {
      final native = helper.absolute.path;
      final audited = File(p.join(checkout.path, 'guard-audit.json'));
      final gate = File(p.join(checkout.path, 'writer-exit'));
      final identity = File(p.join(checkout.path, 'writer-pid'));
      helper = File(p.join(checkout.path, 'guard-race.py'))
        ..writeAsStringSync('''
import json, os, pathlib, runpy, sys
native = runpy.run_path(${jsonEncode(native)})
original = native["signal_child"]
real_kill = os.kill
pid_file = pathlib.Path(${jsonEncode(identity.path)})
gate = ${jsonEncode(gate.path)}
report = pathlib.Path(${jsonEncode(audited.path)})
kill_attempts = []
def audit_kill(pid, sig):
    kill_attempts.append(pid)
    return real_kill(pid, sig)
def stop_discovered_child(pid, sig):
    if not pid_file.exists() or pid != int(pid_file.read_text()):
        return original(pid, sig)
    # This is the live guard's escalation, after discovery and adoption.
    # Release the detached writer, wait for exit without reaping, then let
    # the production signal helper handle that same child.
    assert os.getsid(pid) == pid
    with open(gate, "wb") as barrier:
        barrier.write(b"x")
    stopped = os.waitid(os.P_PID, pid, os.WEXITED | os.WNOWAIT)
    sent = original(pid, sig)
    report.write_text(json.dumps({"pid": pid, "status": stopped.si_status,
                                  "sent": sent, "killed": pid in kill_attempts}))
    return sent
native["guard_target"].__globals__["signal_child"] = stop_discovered_child
os.kill = audit_kill
sys.exit(native["main"](sys.argv[1:]))
''');
      final run = await reserve();
      final child = await run.launch(
        'detached',
        DemoLaunchMode.guard,
        '/usr/bin/python3',
        [
          '-I',
          '-B',
          '-c',
          '''
import os, pathlib, sys
gate, pid_file = sys.argv[1:]
os.mkfifo(gate, 0o600)
read_end, write_end = os.pipe()
pid = os.fork()
if pid == 0:
    os.close(read_end)
    os.setsid()
    os.write(write_end, b"1")
    os.close(write_end)
    with open(gate, "rb") as barrier:
        barrier.read(1)
    os._exit(37)
os.close(write_end)
assert os.read(read_end, 1) == b"1"
os.close(read_end)
pathlib.Path(pid_file).write_text(str(pid))
''',
          gate.path,
          identity.path,
        ],
      );
      addTearDown(() async {
        await Process.run('/usr/bin/python3', [
          '-I',
          '-B',
          '-c',
          'import os, sys; os.close(os.open(sys.argv[1], os.O_WRONLY | os.O_NONBLOCK))',
          gate.path,
        ]);
        await child.stop();
      });
      expect(await child.exited.timeout(const Duration(seconds: 45)), 1);
      final pid = int.parse(identity.readAsStringSync());
      expect(jsonDecode(audited.readAsStringSync()), {
        'pid': pid,
        'status': 37,
        'sent': false,
        'killed': false,
      });
      await run.release();
      expect((await sweep(run.id)).removed, contains(run.id));
    },
    timeout: _guard,
  );

  test(
    'Live postmaster is kept and delayed launch into a swept root refuses',
    () async {
      final run = await reserve();
      final pidFile = File(p.join(run.directory.path, 'pgdata/postmaster.pid'));
      pidFile.writeAsStringSync('$pid\n');
      await run.release();
      expect((await sweep(run.id)).retained, contains(run.id));
      expect(pidFile.existsSync(), isTrue);
      pidFile.deleteSync();
      expect((await sweep(run.id)).removed, contains(run.id));
      final refused = await run.launch(
        'late',
        DemoLaunchMode.guard,
        '/usr/bin/touch',
        [p.join(checkout.path, 'late-write')],
      );
      await refused.closeInput();
      expect(await refused.exited, 76);
      expect(File(p.join(checkout.path, 'late-write')).existsSync(), isFalse);
      expect(run.lockFile.existsSync(), isTrue);
    },
    timeout: _guard,
  );

  test('Child closes with 75 when an exclusive sweep owns its lock', () async {
    final run = await reserve();
    await run.release();
    final holder = await Process.start('flock', [
      '-n',
      '-x',
      run.lockFile.path,
      '/bin/sh',
      '-c',
      'echo locked; exec cat >/dev/null',
    ]);
    try {
      expect(
        await holder.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .first,
        'locked',
      );
      final child = await run.launch(
        'late',
        DemoLaunchMode.guard,
        '/usr/bin/touch',
        [p.join(checkout.path, 'late-write')],
      );
      await child.closeInput();
      expect(await child.exited, 75);
      expect(File(p.join(checkout.path, 'late-write')).existsSync(), isFalse);
    } finally {
      await holder.stdin.close();
      await holder.exitCode;
    }
  }, timeout: _guard);

  for (final part in ['root', 'pgdata', 'lock']) {
    test('Replaced $part is not reclaimed', () async {
      final run = await reserve();
      await run.release();
      final path = switch (part) {
        'root' => run.directory.path,
        'pgdata' => p.join(run.directory.path, 'pgdata'),
        _ => run.lockFile.path,
      };
      final replacement = Directory(p.join(checkout.path, 'replacement'))
        ..createSync();
      final sentinel = File(p.join(replacement.path, 'keep'))
        ..writeAsStringSync('independent');
      (part == 'lock' ? File(path) : Directory(path)).renameSync('$path-saved');
      Link(path).createSync(part == 'lock' ? sentinel.path : replacement.path);
      expect((await sweep(run.id)).retained, contains(run.id));
      expect(sentinel.readAsStringSync(), 'independent');
      expect(Link(path).existsSync(), isTrue);
    }, timeout: _guard);
  }

  test('Interrupted sweep resumes only the verified retired inode', () async {
    final run = await reserve();
    final childDir = Directory(p.join(run.directory.path, 'payload'))
      ..createSync();
    for (var index = 0; index < 3; index++) {
      File(
        p.join(childDir.path, '$index'),
      ).writeAsStringSync('keep until retired');
    }
    await run.release();
    final result = await Process.run('/usr/bin/python3', [
      '-I',
      '-B',
      '-c',
      '''
import os, runpy
native = runpy.run_path(os.sys.argv[1])
base, run_id = os.sys.argv[2:4]
for allowance in (0, 1):
    with native['Catalog'](base) as catalog:
        calls = 0
        def budget():
            global calls
            calls += 1
            return calls <= allowance
        assert catalog.reclaim(run_id, budget) == 'retired; sweep budget expired'
        assert os.path.isdir(f'{base}/.serverpod/demo/.retired-{run_id}')
''',
      helper.path,
      checkout.path,
      run.id,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(run.directory.existsSync(), isFalse);
    final retired = Directory(
      p.join(run.directory.parent.path, '.retired-${run.id}'),
    );
    expect(retired.existsSync(), isTrue);
    expect((await sweep(run.id)).removed, contains(run.id));
    expect(retired.existsSync(), isFalse);
    expect(run.lockFile.existsSync(), isTrue);
  }, timeout: _guard);

  test('Two active runs refuse a third without deletion', () async {
    final first = await reserve();
    final second = await reserve();
    await expectLater(
      reserve(),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('two active'),
        ),
      ),
    );
    expect(first.directory.existsSync(), isTrue);
    expect(second.directory.existsSync(), isTrue);
    await first.release();
    final third = await reserve();
    expect(third.directory.path, isNot(first.directory.path));
    expect(second.directory.existsSync(), isTrue);
  }, timeout: _guard);

  test('A replaced active lock still prevents a third run', () async {
    final first = await reserve();
    final second = await reserve();
    final original = first.lockFile.renameSync(
      '${first.lockFile.path}-original',
    );
    try {
      first.lockFile.createSync();
      expect(
        (await Process.run('/usr/bin/chmod', [
          '600',
          first.lockFile.path,
        ])).exitCode,
        0,
      );
      await expectLater(
        reserve(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('two active'), contains('identity changed')),
          ),
        ),
      );
      expect(first.directory.existsSync(), isTrue);
      expect(second.directory.existsSync(), isTrue);
    } finally {
      if (first.lockFile.existsSync()) first.lockFile.deleteSync();
      original.renameSync(first.lockFile.path);
    }
    await first.release();
    final replacement = await reserve();
    expect(replacement.id, isNot(first.id));
    expect(first.directory.existsSync(), isFalse);
    expect(second.directory.existsSync(), isTrue);
  }, timeout: _guard);

  test('Eight retained runs refuse allocation without deletion', () async {
    // Interrupt deletion after the real sweeper has proved that the lock and
    // writers are stopped. These roots consume retained slots, not live slots.
    final native = helper.absolute.path;
    helper = File(p.join(checkout.path, 'limit-retired.py'))
      ..writeAsStringSync('''
import runpy, sys
native = runpy.run_path(${jsonEncode(native)})
native["Catalog"].reclaim.__globals__["remove_contents"] = lambda *_: False
sys.exit(native["main"](sys.argv[1:]))
''');
    for (var index = 0; index < 8; index++) {
      final run = await reserve();
      await run.release();
    }
    await expectLater(
      reserve(),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('eight retained'),
        ),
      ),
    );
    expect(
      runs.map(
        (run) => Directory(
          p.join(run.directory.parent.path, '.retired-${run.id}'),
        ).existsSync(),
      ),
      everyElement(isTrue),
    );
  }, timeout: _guard);
}
