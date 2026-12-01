"""Drive the real guard through deterministic pre-ready server failures."""

import os
import pathlib
import runpy
import select
import subprocess
import sys


NATIVE = pathlib.Path(__file__).resolve().parents[2] / 'tool/demo/demo_os.py'


def failed_server(base, run, attempt, port):
    owner = os.getpid()
    lease = os.pidfd_open(owner)
    writer = os.fork()
    if writer == 0:
        os.setsid()
        stopped = select.poll()
        stopped.register(lease, select.POLLIN)
        stopped.poll()
        os._exit(37)
    os.close(lease)
    # The real native evidence writer recognizes this exact launched process.
    subprocess.run(['/usr/bin/python3', '-I', '-B', str(NATIVE), 'server-evidence',
                    'clean', base, run, attempt, port], check=True)
    gate = pathlib.Path(base) / '.serverpod' / 'demo' / run / 'adopted-pids'
    with gate.open('w') as pipe:
        pipe.write(f'{owner} {writer}\n')
    return 1


def cancelled_failure(base, run, attempt):
    root = pathlib.Path(base) / '.serverpod' / 'demo' / run
    (root / 'startup-in-flight').touch()
    assert sys.stdin.buffer.read() == b''
    print('Failed to start api: ingest bootstrap fixture failed after EOF',
          file=sys.stderr, flush=True)
    subprocess.run(['/usr/bin/python3', '-I', '-B', str(NATIVE), 'server-evidence',
                    'clean', base, run, attempt], check=True)
    return 1


def drive_guard(args):
    native = runpy.run_path(str(NATIVE))
    if args[1:2] != ['launch'] or args[4:5] != ['server']:
        return native['main'](args)
    if args[5] == 'cancel-failure-a1':
        return native['main']([
            *args[:8], '/usr/bin/python3', '-I', '-B', __file__, 'cancelled-failure',
            args[2], args[3], args[5],
        ])
    if args[5] in ('failed-bind', 'reused-bind'):
        reuse = args[5] == 'reused-bind'
        base, run = args[2:4]
        directory = pathlib.Path(base) / '.serverpod' / 'demo' / run
        gate = directory / 'adopted-pids'
        os.mkfifo(gate, 0o600)
        waitid = os.waitid
        waitpid = os.waitpid
        observed = False
        owner = writer = None
        replay = []

        def wait_for_both(which, pid, options):
            nonlocal observed, owner, writer
            if not observed and which == os.P_ALL:
                observed = True
                with gate.open() as pipe:
                    owner, writer = map(int, pipe.readline().split())
                # Wait until both are waitable without reaping them. The real
                # guard sees them inside one drain, before its next /proc scan.
                assert waitid(os.P_PID, owner, os.WEXITED | os.WNOWAIT).si_status == 1
                assert waitid(os.P_PID, writer, os.WEXITED | os.WNOWAIT).si_status == 37
                (directory / 'adoption-observed').write_text('both waitable\n')
                if reuse:
                    replay.extend((owner, writer))
            if which == os.P_ALL and replay:
                event = waitid(os.P_PID, replay[0], options)
                return os.waitid_result((owner, *event[1:]))
            return waitid(which, pid, options)

        def wait_with_pid_reuse(pid, options):
            if replay and pid == owner:
                target = replay.pop(0)
                _, status = waitpid(target, options)
                if target == writer:
                    (directory / 'pid-reuse-observed').touch()
                return owner, status
            return waitpid(pid, options)

        os.waitid = wait_for_both
        os.waitpid = wait_with_pid_reuse
    return native['main'](args)


if __name__ == '__main__':
    args = sys.argv[1:]
    if args[0] == 'failed-server':
        sys.exit(failed_server(*args[1:]))
    if args[0] == 'cancelled-failure':
        sys.exit(cancelled_failure(*args[1:]))
    sys.exit(drive_guard(args))
