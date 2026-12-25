"""Drive the public mise command on a real Linux foreground terminal."""

import errno
import fcntl
import json
import os
import pathlib
import pty
import re
import runpy
import select
import shlex
import signal
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request


HERE = pathlib.Path.cwd().absolute()
CATALOG = HERE / '.serverpod' / 'demo'
LOCKS = HERE / '.serverpod' / 'demo-locks'
DEADLINE = 480
PROMPT = 'then press Enter to send recoveries.'
DONE = 'Verified all eight delivered observations. The live console is clear.'
VIEWER = 'demo-viewer@example.test'
DRIVER = 'test/support/enrichment_demo_driver.dart'


class Terminal:
    def __init__(self, *, check=False, driver=None):
        self.end = time.monotonic() + DEADLINE
        self.output = bytearray()
        self.status = None
        self.pid, self.tty = pty.fork()
        if self.pid == 0:
            if driver is None:
                os.chdir(HERE.parent)
                argv = ['mise', 'run', 'demo:enrichment'] + (['--check'] if check else [])
            else:
                argv = ['mise', 'exec', '--', 'dart', 'run', '--verbosity=error', DRIVER, driver]
            os.execvp(argv[0], argv)

    def __enter__(self):
        return self

    def __exit__(self, exc_type, _cause, _trace):
        if exc_type is not None:
            print(self.text[-8192:], file=sys.stderr)
        if self.status is None:
            # Our own direct child is still unreaped, so its PID cannot be reused.
            os.kill(self.pid, signal.SIGKILL)
            os.waitpid(self.pid, 0)
        if self.tty is not None:
            os.close(self.tty)

    @property
    def text(self):
        return self.output.decode('utf-8', errors='replace').replace('\r', '')

    def pump(self):
        if time.monotonic() >= self.end:
            raise AssertionError('demo did not reach the next process milestone')
        if self.tty is not None and select.select([self.tty], [], [], 0.1)[0]:
            try:
                self.output.extend(os.read(self.tty, 65536))
            except OSError as error:
                if error.errno != errno.EIO:
                    raise
                os.close(self.tty)
                self.tty = None
            if len(self.output) > 1 << 20:
                raise AssertionError('excessive demo terminal output')
        if self.status is None:
            pid, status = os.waitpid(self.pid, os.WNOHANG)
            if pid:
                self.status = os.waitstatus_to_exitcode(status)

    def until(self, text):
        while text not in self.text:
            if self.status is not None and self.tty is None:
                raise AssertionError(f'demo exited before {text!r}')
            self.pump()

    def join(self):
        while self.status is None or self.tty is not None:
            self.pump()
        return self.status

    def send(self, keys):
        os.write(self.tty, keys)

    @property
    def run(self):
        id = re.search(r'^Demo run ([a-f0-9]{12})$', self.text, re.M)[1]
        return CATALOG / id

    @property
    def broker_port(self):
        return int(re.search(r"Inspect JetStream: .*(?:nats|tls)://127\.0\.0\.1:(\d+)", self.text)[1])

    @property
    def console_port(self):
        match = re.search(r'^Console: http://localhost:(\d+)/$', self.text, re.M)
        assert match is not None, 'demo did not print the localhost console URL'
        return int(match[1])


def require_stopped(*ports):
    for port in ports:
        with socket.socket() as test:
            test.settimeout(1)
            assert test.connect_ex(('127.0.0.1', port)) != 0, f'port {port} still accepting'


def lock_stays(root):
    assert (LOCKS / (root.name + '.lock')).is_file()


def released(terminal):
    root = terminal.run
    assert f'Released demo run {root.name}' in terminal.text
    assert not root.exists()
    lock_stays(root)


def wait_for_console_build(terminal):
    terminal.until('Building the private broker, output plugin and console.')
    assert terminal.run.is_dir()
    started = terminal.run / 'attempts' / 'build-console.start'
    while not started.is_file():
        if terminal.status is not None:
            raise AssertionError('demo exited before starting the private console build')
        terminal.pump()


def foreground(starting):
    with Terminal() as terminal:
        if starting:
            wait_for_console_build(terminal)
        else:
            terminal.until(PROMPT)
            terminal.send(b'\r')
            terminal.until(DONE)
            command = re.search(r'^Inspect JetStream: (.+)$', terminal.text, re.M)[1]
            args = shlex.split(command)
            assert '--tls-ca' in args
            observed = subprocess.run(args + ['--count', '8'], capture_output=True, timeout=40, check=True)
            assert len(observed.stdout.splitlines()) == 8
        terminal.send(b'\x03')  # Terminal driver sends SIGINT to the foreground group.
        # mise may return SIGINT's shell status even after the Dart child
        # completed its full shutdown handler.
        assert terminal.join() in (0, 130)
        released(terminal)
        if not starting:
            require_stopped(8080, 8081, 8082, terminal.broker_port)


def call(method, body, token=None):
    headers = {'Content-Type': 'application/json'}
    if token:
        headers['Authorization'] = f'Bearer {token}'
    request = urllib.request.Request(f'http://127.0.0.1:8080/{method}', json.dumps(body).encode(), headers)
    try:
        with urllib.request.urlopen(request, timeout=60) as reply:
            return reply.status, json.loads(reply.read() or 'null')
    except urllib.error.HTTPError as refused:
        with refused:
            return refused.code, None


def signed_in_checks():
    with Terminal() as terminal:
        terminal.until(PROMPT)
        printed = re.search(rf'^Sign in as {re.escape(VIEWER)}\. Read the latest code in (.+)\. Choose Alerts\.$',
                            terminal.text, re.M)
        file = pathlib.Path(printed[1])
        assert file.parent == terminal.run and not file.exists()
        assert call('alertConsole/snapshot', {})[0] == 401
        codes = []
        inode = None
        for _ in range(2):
            assert call('codeSignIn/requestCode', {'email': VIEWER})[0] == 200
            # Each saved code replaces the file, even when the digits repeat.
            while not file.exists() or file.stat().st_ino == inode:
                terminal.pump()
            inode = file.stat().st_ino
            assert file.stat().st_mode & 0o777 == 0o600
            codes.append(file.read_text().strip())
            assert re.fullmatch('[0-9]{6}', codes[-1])
        status, session = call('codeSignIn/signIn', {'email': VIEWER, 'code': codes[-1]})
        assert status == 200, status
        token = session['token']
        assert len(call('alertConsole/snapshot', {}, token)[1]['alerts']) == 4
        assert call('deadLetter/status', {}, token)[0] == 400
        simulated = list(terminal.run.glob('simulate-*.out'))
        assert len(simulated) == 3 and all(json.loads(trace.read_text()) for trace in simulated)
        shown = [terminal.text]
        for log in [*terminal.run.glob('*.out'), *terminal.run.glob('*.log')]:
            text = log.read_text(errors='replace')
            # Only the server's own log holds the setup token, for the installer.
            shown.append(re.sub(r'First admin setup token: [\w-]{43}', '', text))
        for text in shown:
            assert token not in text
            assert not any(code in re.split(r'[^0-9]+', text) for code in codes)
            assert not re.search(r'c2Fz[\w-]{20}', text), 'a log holds a session'
        terminal.send(b'\x03')
        assert terminal.join() in (0, 130)
        released(terminal)


def interrupt_check(interrupt):
    LOCKS.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (LOCKS / 'flutter.lock').open('ab') as build_lock:
        # Keep the real build from completing until the runner handles the
        # signal. Only the exact Dart runner receives it, not the mise wrapper.
        fcntl.flock(build_lock, fcntl.LOCK_EX)
        with Terminal(check=True) as terminal:
            wait_for_console_build(terminal)
            pid, started = runner(terminal.pid)
            with os.fdopen(os.pidfd_open(pid), 'rb') as handle:
                now = pathlib.Path(f'/proc/{pid}/stat').read_bytes().rsplit(b')', 1)[1].split()[19]
                assert now == started
                signal.pidfd_send_signal(handle.fileno(), interrupt)
            status = terminal.join()
            released(terminal)
            assert DONE not in terminal.text
            assert status > 0, f'interrupted --check exited {status}'


def fixed_collision():
    with socket.socket() as listener:
        listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        listener.bind(('127.0.0.1', 8082))
        listener.listen()
        with Terminal() as terminal:
            assert terminal.join() != 0
            assert 'The fixed demo port 8082 is already in use' in terminal.text
            assert not select.select([listener], [], [], 0)[0]
            released(terminal)
            assert listener.getsockname()[1] == 8082


def children(pid):
    for task in pathlib.Path(f'/proc/{pid}/task').iterdir():
        try:
            yield from map(int, (task / 'children').read_text().split())
        except FileNotFoundError:
            continue


def runner(root_pid, entry=b'tool/demo/enrichment_demo.dart'):
    todo = [root_pid]
    seen = set()
    found = []
    while todo:
        pid = todo.pop()
        if pid in seen:
            continue
        seen.add(pid)
        proc = pathlib.Path(f'/proc/{pid}')
        try:
            args = (proc / 'cmdline').read_bytes().split(b'\0')
            stat = (proc / 'stat').read_bytes().rsplit(b')', 1)[1].split()[19]
            if os.path.basename(args[0]) in (b'dart', b'dartvm') and entry in args[1:]:
                found.append((pid, stat))
            todo.extend(children(pid))
        except FileNotFoundError:
            continue
    assert len(found) == 1, 'expected exactly one Dart demo under the owned mise process'
    return found[0]


def parent_dies():
    with Terminal() as terminal:
        terminal.until(PROMPT)
        root = terminal.run
        port = terminal.broker_port
        target, started = runner(terminal.pid)
        signal_fd = os.pidfd_open(target)
        try:
            now = pathlib.Path(f'/proc/{target}/stat').read_bytes().rsplit(b')', 1)[1].split()[19]
            assert now == started, 'runner identity changed before signal'
            signal.pidfd_send_signal(signal_fd, signal.SIGKILL)
        finally:
            os.close(signal_fd)
        assert terminal.join() != 0
        native = runpy.run_path(str(HERE / 'tool' / 'demo' / 'demo_os.py'))
        end = time.monotonic() + 60
        while time.monotonic() < end:
            with native['Catalog'](str(HERE)) as catalog:
                report = catalog.sweep([root.name])
            if root.name in report['removed']:
                break
            select.select([], [], [], 0.05)
        else:
            raise AssertionError(f'no clean recovery after parent death: {report}')
        require_stopped(8080, 8081, 8082, port)
        lock_stays(root)
        assert not root.exists()


def stop_fixture_child(terminal):
    pid, started = runner(terminal.pid, DRIVER.encode())
    with os.fdopen(os.pidfd_open(pid), 'rb') as handle:
        now = pathlib.Path(f'/proc/{pid}/stat').read_bytes().rsplit(b')', 1)[1].split()[19]
        assert now == started
        signal.pidfd_send_signal(handle.fileno(), signal.SIGUSR1)


def loses_broker(check):
    with Terminal(driver='before-stop' if check else 'while-waiting') as terminal:
        terminal.until('Inspect JetStream:')
        port = terminal.broker_port
        if not check:
            terminal.until(PROMPT)
            stop_fixture_child(terminal)
        assert terminal.join() != 0
        assert 'Fixture broker stopped on unrequested EOF.' in terminal.text
        assert 'JetStream' in terminal.text
        assert ('intentional stop receipt' if check else 'Demo failed:') in terminal.text
        assert DONE not in terminal.text
        if check:
            assert terminal.text.index('alertmanager resolved') < terminal.text.index('Fixture broker stopped on unrequested EOF.')
            require_stopped(terminal.console_port)
        else:
            assert 'alertmanager resolved' not in terminal.text
            require_stopped(8080, 8081, 8082)
        require_stopped(port)
        released(terminal)


def loses_server(check):
    with Terminal(driver='server-before-stop' if check else 'server-on-enter') as terminal:
        terminal.until('Inspect JetStream:')
        port = terminal.broker_port
        if not check:
            terminal.until(PROMPT)
            stop_fixture_child(terminal)
        assert terminal.join() > 0
        assert DONE not in terminal.text
        if check:
            stopped = 'Fixture Serverpod stopped on unrequested EOF.'
            assert terminal.text.index('alertmanager resolved') < terminal.text.index(stopped)
            assert 'lacks its intentional stop receipt' in terminal.text
            require_stopped(terminal.console_port)
        else:
            assert re.search(r'Demo failed: .*Serverpod .+ exited unexpectedly \(code 0\)', terminal.text)
            assert 'alertmanager resolved' not in terminal.text
            require_stopped(8080, 8081, 8082)
        released(terminal)
        require_stopped(port)


def refused_sign_in():
    with Terminal(driver='refused-sign-in') as terminal:
        assert terminal.join() > 0
        assert 'Demo failed: Bad state: Could not sign in the demo operator' in terminal.text
        for claim in (DONE, 'HTTP 503', 'dead letter', 'replay', 'First admin setup token'):
            assert claim not in terminal.text, claim
        assert not re.search(r'(?<![\w.#-])\d{6}(?![\w-])', terminal.text)
        assert not re.search(r'c2Fz[\w-]{20}|(?<![\w-])[\w-]{43}(?![\w-])', terminal.text), \
            'the demo printed a session or the setup token'
        released(terminal)


def concurrent_checks():
    with Terminal(check=True) as one, Terminal(check=True) as two:
        while one.status is None or two.status is None:
            if one.status is None:
                one.pump()
            if two.status is None:
                two.pump()
        assert one.join() == two.join() == 0
        assert one.run != two.run
        for terminal in (one, two):
            assert DONE in terminal.text
            released(terminal)
            require_stopped(terminal.broker_port)


if __name__ == '__main__':
    scenario = sys.argv[1]
    if scenario == 'startup-ctrl-c':
        foreground(True)
    elif scenario == 'signed-in-checks':
        signed_in_checks()
    elif scenario == 'ready-ctrl-c':
        foreground(False)
    elif scenario == 'check-sigint':
        interrupt_check(signal.SIGINT)
    elif scenario == 'check-sigterm':
        interrupt_check(signal.SIGTERM)
    elif scenario == 'fixed-collision':
        fixed_collision()
    elif scenario == 'parent-killed':
        parent_dies()
    elif scenario == 'refused-sign-in':
        refused_sign_in()
    elif scenario == 'concurrent-checks':
        concurrent_checks()
    elif scenario == 'broker-loss-on-enter':
        loses_broker(False)
    elif scenario == 'broker-loss-at-completion':
        loses_broker(True)
    elif scenario == 'server-loss-on-enter':
        loses_server(False)
    elif scenario == 'server-loss-at-completion':
        loses_server(True)
    else:
        raise ValueError(f'unknown demo process scenario: {scenario}')
