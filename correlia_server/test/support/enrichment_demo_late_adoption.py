"""Drive the real guard when both a pre-ready server and its writer can be reaped."""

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


def drive_guard(args):
    native = runpy.run_path(str(NATIVE))
    if args[1:2] == ['launch'] and args[4:6] == ['server', 'failed-bind']:
        base, run = args[2:4]
        directory = pathlib.Path(base) / '.serverpod' / 'demo' / run
        gate = directory / 'adopted-pids'
        os.mkfifo(gate, 0o600)
        waitid = os.waitid
        observed = False

        def wait_for_both(which, pid, options):
            nonlocal observed
            if not observed and which == os.P_ALL:
                observed = True
                with gate.open() as pipe:
                    owner, writer = map(int, pipe.readline().split())
                # Wait until both are waitable without reaping them. The real
                # guard sees them inside one drain, before its next /proc scan.
                assert waitid(os.P_PID, owner, os.WEXITED | os.WNOWAIT).si_status == 1
                assert waitid(os.P_PID, writer, os.WEXITED | os.WNOWAIT).si_status == 37
                (directory / 'adoption-observed').write_text('both waitable\n')
            return waitid(which, pid, options)

        os.waitid = wait_for_both
    return native['main'](args)


if __name__ == '__main__':
    args = sys.argv[1:]
    sys.exit(failed_server(*args[1:]) if args[0] == 'failed-server' else drive_guard(args))
