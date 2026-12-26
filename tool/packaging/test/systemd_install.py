"""Exports the native folder of an extracted source and runs it as a systemd service.

Usage: python3 tool/packaging/test/systemd_install.py <extracted source> [Export]

`Export` alone only builds and reads files. Everything else changes the host, so it
runs only on a disposable GitHub-hosted runner.
"""

import json
import os
from pathlib import Path
import pwd
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import unittest
import uuid

TESTS = Path(__file__).resolve().parent
sys.path[:0] = [str(TESTS.parent), str(TESTS)]
import check  # noqa: E402
import native_image  # noqa: E402
import probe  # noqa: E402

GLIBC = (2, 34)
EVALUATION = TESTS.parents[1] / 'evaluation'
ROOT, SETTINGS = Path('/opt/correlia'), Path('/etc/correlia')
UNIT = Path('/etc/systemd/system/correlia.service')
PORTS = {'postgres': 5432, 'nats': 4222, 'smtp': 1025, 'inbox': 8025, 'api': 18080, 'web': 18082}
INBOX = 'http://127.0.0.1:8025'
source = tree = Path()


def run(*args, data=None, cwd=None):
    """Runs a command and returns its output. A failure hides tokens and codes."""
    result = subprocess.run([str(arg) for arg in args], input=data, capture_output=True, text=True, cwd=cwd)
    if result.returncode:
        raise AssertionError(f'{" ".join(map(str, args[:8]))} exited with {result.returncode}: '
                             + native_image.redact((result.stdout + result.stderr)[-2000:]))
    return result.stdout


def root(*args, cwd=None, user='root', **options):
    """Runs a command as [user]. This account cannot enter every folder, so `env` changes into [cwd]."""
    return run('sudo', '-n', '-u', user, *(['env', '-C', cwd] if cwd else []), *args, **options)


def setUpModule():
    """Exports once as an operator does, then moves the folder to another place."""
    global tree
    signal.signal(signal.SIGALRM, native_image.hang_guard)
    signal.alarm(native_image.HANG_GUARD_SECONDS)
    unittest.addModuleCleanup(signal.alarm, 0)
    scratch = Path(tempfile.mkdtemp(prefix='correlia-systemd-'))
    unittest.addModuleCleanup(shutil.rmtree, scratch)
    run('docker', 'build', '--file', 'tool/packaging/Dockerfile', '--target', 'native',
        '--output', f'type=local,dest={scratch / "export"}', '.', cwd=source)
    tree = scratch / 'moved' / 'correlia-native'
    tree.parent.mkdir()
    run('cp', '-a', scratch / 'export', tree)
    shutil.rmtree(scratch / 'export')


class Export(unittest.TestCase):
    """The folder holds the whole server for this CPU and nothing private."""

    def test_01_export_tree(self):
        files = {path.relative_to(tree).as_posix(): path for path in tree.rglob('*')}
        entries = {name: check.Entry(path.read_bytes() if path.is_file() else None, path.stat().st_mode & 0o7777, None)
                   for name, path in files.items()}
        check.check_native(entries, check.HOST)
        check.check_plugins(entries, (source / 'plugins/output-nats/VERSION').read_text().strip(),
                            check.reviewed_pins((source / 'plugins/output-nats/SHA256SUMS').read_text()))
        for folder in ('migrations', 'schema'):
            shipped = {path.relative_to(source / 'correlia_server').as_posix()
                       for path in (source / 'correlia_server' / folder).rglob('*.sql')}
            self.assertTrue(shipped)
            self.assertEqual({name for name in files if re.fullmatch(rf'{folder}/.*\.sql', name)}, shipped)
        self.assertEqual(json.loads(entries['web/app/assets/assets/config.json'].data),
                         {'apiUrl': f'{native_image.API}/'})
        self.assertEqual({name for name in files if name.startswith('config/')}, {'config/production.yaml'})
        for name, entry in entries.items():
            private = f'{name}/'.startswith('plugins/')
            self.assertEqual(entry.mode & (0o077 if private else 0o022), 0, name)

    def test_02_runtime_abi(self):
        programs = [tree / name for name in sorted(check.NATIVE_FILES)]
        plugins = [path for path in tree.glob('plugins/_installed/**/output-nats') if path.is_file()]
        self.assertEqual(len(plugins), 2)
        for path in programs + plugins:
            with self.subTest(path.relative_to(tree).as_posix()):
                report = run('readelf', '-W', '-h', '-V', '-d', path)
                self.assertRegex(report, r'Class: +ELF64')
                versions = [tuple(map(int, found.split('.'))) for found in re.findall(r'GLIBC_([0-9.]+)', report)]
                self.assertLessEqual(max(versions, default=GLIBC), GLIBC)
                if path in plugins or path.name == 'evaluation':
                    self.assertNotIn('(NEEDED)', report)
                else:
                    self.assertNotIn('not found', run('ldd', path))


def require_disposable_host():
    """Refuses any host that is not a fresh hosted runner. Never frees a name or a port itself."""
    if (os.environ.get('GITHUB_ACTIONS'), os.environ.get('RUNNER_ENVIRONMENT')) != ('true', 'github-hosted'):
        raise SystemExit('Install the service only on a disposable GitHub-hosted runner.')
    check.require(Path('/proc/1/comm').read_text().strip() == 'systemd', 'systemd is not PID 1')
    # The unit's own sandbox settings must work here, not only be accepted.
    root('systemd-run', '--quiet', '--wait', '--property=ProtectSystem=strict', '--property=PrivateTmp=yes',
         '--property=ProtectHome=yes', '--property=NoNewPrivileges=yes', '--property=CapabilityBoundingSet=',
         'sh', '-c', 'test -w /tmp && test -z "$(ls -A /tmp; ls -A /home)" && ! touch /opt/written')
    for path in (ROOT, SETTINGS, UNIT):
        check.require(not os.path.lexists(path), f'{path} exists')
    check.require('correlia' not in {user.pw_name for user in pwd.getpwall()}, 'the account exists')
    for name, port in PORTS.items():
        with socket.socket() as probe:
            check.require(probe.connect_ex(('127.0.0.1', port)) != 0, f'the {name} port {port} is in use')


class Host:
    """The service on this machine, with the calls that native_image's checks make on a Compose stack."""

    def __init__(self):
        self.name = f'correlia-systemd-{uuid.uuid4().hex[:12]}'
        self.bundle = source / 'tool/evaluation/bundle'
        self.version = (source / 'VERSION').read_text().strip()

    def container(self, service, file, *options):
        """Runs the bundle's own [service] image with its ports on this machine's loopback."""
        image = re.search(rf'image: (\S*{service}\S*@sha256:\w+)', (self.bundle / file).read_text())[1]
        run('docker', 'run', '--detach', '--name', f'{self.name}-{service}', *options, image)

    def start_dependencies(self):
        self.container('postgres', 'compose.yaml', '--publish', '127.0.0.1:5432:5432',
                       '--env', f'POSTGRES_PASSWORD={uuid.uuid4().hex}')
        self.container('nats', 'compose.yaml', '--publish', '127.0.0.1:4222:4222',
                       '--volume', f'{self.bundle / "nats.conf"}:/etc/nats/nats-server.conf:ro')
        self.container('mailpit', 'compose.mail.yaml', '--publish', '127.0.0.1:1025:1025',
                       '--publish', '127.0.0.1:8025:8025')
        ready = ['docker', 'exec', f'{self.name}-postgres', 'pg_isready', '--quiet', '--host', '127.0.0.1']
        while subprocess.run(ready).returncode or not self.broker_greets() or not self.answers(f'{INBOX}/readyz'):
            pass

    def broker_greets(self):
        """Docker accepts connections before the broker does, so only its first line counts."""
        try:
            with socket.create_connection(('127.0.0.1', PORTS['nats'])) as connection:
                return connection.recv(5) == b'INFO '
        except OSError:
            return False

    def clean(self):
        """Removes what this test made. Nothing of it existed before, see require_disposable_host."""
        containers = [f'{self.name}-{service}' for service in ('postgres', 'nats', 'mailpit')]
        for command in (['systemctl', 'disable', '--now', 'correlia'], ['rm', '-rf', UNIT, ROOT, SETTINGS],
                        ['systemctl', 'daemon-reload'], ['userdel', 'correlia'],
                        ['docker', 'rm', '--force', '--volumes', *containers]):
            subprocess.run(['sudo', '-n', *map(str, command)], capture_output=True)

    def install(self, release):
        """Copies the export to its own folder, then checks its plugin and the stream as the service user."""
        folder = ROOT / 'releases' / release
        root('install', '-d', '-m', '0755', ROOT, folder.parent, folder)
        root('cp', '-a', '--no-preserve=ownership', f'{tree}/.', folder)
        root('chmod', '0755', folder)
        root('chown', '-R', 'correlia:correlia', folder / 'plugins')
        root('ln', '-s', SETTINGS / '.private/server/passwords.yaml', folder / 'config/passwords.yaml')
        root('bin/correlia-plugins', 'verify', '--dir', 'plugins', cwd=folder, user='correlia')
        root('./evaluation', 'stream-init', '--local', cwd=folder, user='correlia')

    def select(self, release):
        root('ln', '-s', f'releases/{release}', ROOT / 'current.new')
        root('mv', '-Tf', ROOT / 'current.new', ROOT / 'current')

    def show(self, name):
        return run('systemctl', 'show', 'correlia', '--value', '--property', name).strip()

    def answers(self, url):
        try:
            return probe.http({'url': url})['status'] == 200
        except OSError:
            return False

    def wait_ready(self, restarts=0, previous=None):
        """Waits for both HTTP checks of the guide. A service that fails or restarts more often ends the wait."""
        while self.show('InvocationID') == previous or not (
                self.answers(f'{native_image.API}/startupz') and self.answers(f'{native_image.WEB}/incidents')):
            if self.show('ActiveState') == 'failed' or int(self.show('NRestarts')) > restarts:
                raise AssertionError('the service failed: ' + native_image.redact(self.compose('logs')[-2000:]))

    def processes(self):
        """Maps the ID of each process of the service to its executable."""
        return {int(pid): Path(executable) for pid, executable in map(str.split, root(
            'sh', '-c', 'for p in $(cat /sys/fs/cgroup/system.slice/correlia.service/cgroup.procs 2>/dev/null); do '
            'exe=$(readlink /proc/$p/exe) && echo "$p $exe"; done; true').splitlines())}

    # The names below are those of native_image.Stack.
    def compose(self, *_):
        """Returns the journal of the current start only."""
        root('journalctl', '--sync')
        return root('journalctl', '--unit', 'correlia', '--output', 'cat', '--no-pager',
                    f'_SYSTEMD_INVOCATION_ID={self.show("InvocationID")}')

    def http(self, url, body=None, bearer=None):
        headers = {'Authorization': f'Bearer {bearer}'} if bearer else {}
        return probe.http({'url': url, 'body': body, 'headers': headers})

    def inside(self, _):
        return None

    def probe(self, _, *args):
        return subprocess.run([sys.executable, str(TESTS / 'probe.py'), *args], capture_output=True)


class Service(unittest.TestCase):
    """One installation in the order of the guide. Each case needs the ones before it."""

    call = native_image.NativeImage.call
    claim = native_image.NativeImage.claim
    sign_in = native_image.NativeImage.sign_in
    deliver = native_image.NativeImage.deliver

    @classmethod
    def setUpClass(cls):
        require_disposable_host()  # before any cleanup is registered
        cls.host = Host()
        cls.addClassCleanup(cls.host.clean)
        # Everyone can write /opt on a hosted runner. Correlia refuses plugins below such a folder.
        cls.addClassCleanup(root, 'chmod', f'{ROOT.parent.stat().st_mode & 0o7777:o}', ROOT.parent)
        root('chmod', '0755', ROOT.parent)
        root('useradd', '--system', '--user-group', '--no-create-home', '--home-dir', '/nonexistent',
             '--shell', '/usr/sbin/nologin', 'correlia')
        cls.host.start_dependencies()

    def sql(self, statement, _=None, database='correlia'):
        return run('docker', 'exec', '--interactive', '--user', 'postgres', f'{self.host.name}-postgres', 'psql', '-X',
                   '-At', '-v', 'ON_ERROR_STOP=1', '-d', database, data=statement).strip()

    def mailed_code(self, _, expected):
        return probe.newest_code(json.loads(self.host.http(f'{INBOX}/api/v1/messages')['body']),
                                 self.host.http(f'{INBOX}/view/latest.txt')['body'], expected)

    def private(self, name):
        return root('cat', SETTINGS / '.private' / name).strip()

    def test_05_private_files(self):
        root('install', '-d', SETTINGS)
        root(self.host.bundle / 'make-private', cwd=SETTINGS)
        root('chown', 'root:correlia', SETTINGS, SETTINGS / '.private')
        root('chmod', '0710', SETTINGS, SETTINGS / '.private')
        root('chown', '-R', 'correlia:correlia', SETTINGS / '.private/server')
        listed = root('find', '.private', '-printf', '%p %m %u:%g\\n', cwd=SETTINGS)
        self.assertEqual(sorted(listed.splitlines()), [
            '.private 710 root:correlia', '.private/alertmanager.bearer 600 root:root',
            '.private/postgres.password 600 root:root', '.private/server 700 correlia:correlia',
            '.private/server/passwords.yaml 600 correlia:correlia',
            '.private/server/secrets.json 600 correlia:correlia',
            '.private/server/storage.key 600 correlia:correlia'])
        passwords = dict(re.findall(r'(?m)^  (\w+): "([\w-]{43})"$', self.private('server/passwords.yaml')))
        self.assertEqual(set(passwords), {'database', 'serviceSecret', 'emailSecretHashPepper',
                                          'serverSideSessionKeyHashPepper'})
        bearer, key = self.private('alertmanager.bearer'), self.private('server/storage.key')
        # assertTrue, so that a failure prints no secret.
        self.assertTrue(passwords['database'] == self.private('postgres.password'))
        self.assertTrue(json.loads(self.private('server/secrets.json')) == {'alertmanager': bearer})
        self.assertTrue(len({*passwords.values(), bearer, key}) == 6)

    def test_06_fresh_cluster_and_stream(self):
        # The role is no superuser, as in the guide.
        self.sql(f"CREATE ROLE correlia LOGIN PASSWORD '{self.private('postgres.password')}'", database='postgres')
        self.sql('CREATE DATABASE correlia OWNER correlia', database='postgres')
        ingest = (self.host.bundle / 'ingest.example.yaml').read_text().replace('nats://nats:', 'nats://127.0.0.1:')
        systemd = source / 'tool/packaging/systemd'
        settings = (systemd / 'correlia.env.example').read_text() + \
            f'\nCORRELIA_SMTP_PORT={PORTS["smtp"]}\nCORRELIA_SMTP_SENDER={native_image.ADMIN}\n'
        root('install', '-m', '0640', '-g', 'correlia', '/dev/stdin', SETTINGS / 'ingest.yaml', data=ingest)
        root('install', '-m', '0600', '/dev/stdin', SETTINGS / 'correlia.env', data=settings)
        root('install', '-o', 'root', '-g', 'root', '-m', '0644', systemd / 'correlia.service', UNIT)
        self.host.install(self.host.version)
        self.host.select(self.host.version)
        root('systemctl', 'daemon-reload')
        root('systemd-analyze', 'verify', UNIT)
        stream = json.loads(run(sys.executable, EVALUATION / 'test/jetstream_probe.py', '--inspect'))
        self.assertEqual(sorted(stream['subjects']), ['correlia.v1.ev.>', 'correlia.v1.incident.>'])
        self.assertEqual([stream[name] for name in ('storage', 'max_bytes', 'discard', 'duplicate_window')],
                         ['file', 900 * 1024 * 1024, 'old', 600 * 10**9])
        root('systemctl', 'enable', '--now', 'correlia')
        self.host.wait_ready()
        applied = self.sql("SELECT version FROM serverpod_migrations WHERE module = 'correlia'")
        self.assertEqual(applied, (tree / 'migrations/migration_registry.txt').read_text().split()[-1])
        self.assertEqual(self.sql("SELECT DISTINCT tableowner FROM pg_tables WHERE schemaname = 'public'"), 'correlia')
        self.assertEqual(self.sql("SELECT rolsuper FROM pg_roles WHERE rolname = 'correlia'"), 'f')

    def test_08_repeat_generation(self):
        def digests():
            return root('sh', '-c', 'find .private -type f -exec sha256sum {} + | sort', cwd=SETTINGS)

        before = digests()
        with self.assertRaisesRegex(AssertionError, 'File exists'):
            root(self.host.bundle / 'make-private', cwd=SETTINGS)
        self.assertTrue(digests() == before, 'a private file changed')
        with tempfile.TemporaryDirectory() as folder:
            kept = Path(folder, '.private/postgres.password')
            kept.parent.mkdir()
            kept.write_text('kept')
            with self.assertRaisesRegex(AssertionError, 'File exists'):
                run(self.host.bundle / 'make-private', cwd=folder)
            self.assertEqual([path for path in Path(folder).rglob('*') if path.is_file()], [kept])
            self.assertEqual(kept.read_text(), 'kept')

    def test_13_console_and_claim(self):
        for name, path in (('index.html', 'incidents'), ('main.dart.js', 'main.dart.js')):
            served = self.host.http(f'{native_image.WEB}/{path}')['body']
            self.assertTrue(served == (tree / 'web/app' / name).read_text(), 'the served file differs from the export')
        self.claim(self.host)

    def test_14_mailed_sign_in(self):
        self.sign_in(self.host, 2)

    def test_15_matching_delivery(self):
        self.host.bearer = self.private('alertmanager.bearer')
        type(self).incident = self.deliver('SystemdFirst', self.host)

    def test_16_local_sockets_and_restrictions(self):
        main, processes = int(self.host.show('MainPID')), self.host.processes()
        release = ROOT / 'releases' / self.host.version
        self.assertEqual(processes.pop(main), release / 'bin/main')
        [(plugin, executable)] = processes.items()
        self.assertTrue(executable.is_relative_to(release / 'plugins'))
        sockets = [line.split() for line in root('ss', '-H', '-l', '-t', '-n', '-p').splitlines()]
        self.assertEqual({row[3] for row in sockets if re.search(rf'pid=({main}|{plugin}),', row[-1])},
                         {'127.0.0.1:18080', '127.0.0.1:18082'})
        for address in (*run('hostname', '-I').split(), '::1'):
            for port in (18080, 18082):
                with self.subTest(address, port=port), self.assertRaises(ConnectionRefusedError):
                    socket.create_connection((address, port))
        account = pwd.getpwnam('correlia')
        for pid in (main, plugin):
            status = dict(line.split(':\t', 1) for line in Path(f'/proc/{pid}/status').read_text().splitlines()
                          if ':\t' in line)
            self.assertEqual((status['Uid'], status['Gid'], status['NoNewPrivs']),
                             ('\t'.join([str(account.pw_uid)] * 4), '\t'.join([str(account.pw_gid)] * 4), '1'))
            capabilities = {status[field] for field in ('CapInh', 'CapPrm', 'CapEff', 'CapBnd', 'CapAmb')}
            self.assertEqual(capabilities, {'0' * 16})
        inside = ('nsenter', '--target', main, '--mount')
        service = (*inside, '--setuid', account.pw_uid, '--setgid', account.pw_gid)
        with self.assertRaisesRegex(AssertionError, 'Read-only file system'):
            root(*service, 'touch', release / 'plugins/written')
        self.assertTrue(os.listdir('/home'))
        self.assertEqual(root(*inside, 'ls', '-A', '/home'), '')
        self.assertFalse(Path(root(*service, 'mktemp').strip()).exists(), 'the host sees the temporary file')

    def stop(self):
        root('systemctl', 'stop', 'correlia')
        self.assertEqual([self.host.show(name) for name in ('ActiveState', 'Result', 'ExecMainCode', 'ExecMainStatus')],
                         ['inactive', 'success', '1', '0'])  # 1 is CLD_EXITED, so no signal ended it
        self.assertEqual(self.host.processes(), {})
        for port in (18080, 18082):
            with self.subTest(port), self.assertRaises(ConnectionRefusedError):
                socket.create_connection(('127.0.0.1', port))

    def test_20_stop_switch_and_retain(self):
        before = self.host.processes()
        self.stop()
        self.assertEqual([pid for pid in before if Path(f'/proc/{pid}').exists()], [])
        release = f'{self.host.version}-next'
        self.host.install(release)
        self.host.select(release)
        root('systemctl', 'start', 'correlia')
        self.host.wait_ready()
        main, folder = self.host.show('MainPID'), ROOT / 'releases' / release
        self.assertEqual(root('readlink', f'/proc/{main}/cwd', f'/proc/{main}/exe').split(),
                         [str(folder), str(folder / 'bin/main')])
        self.sign_in(self.host, 3)
        self.assertEqual(self.sql(f"SELECT count(*) FROM incidents WHERE id = '{self.incident}'"), '1')
        retained = self.host.probe(None, 'delivery', 'SystemdFirst')
        self.assertEqual(json.loads(retained.stdout)['incident']['data']['incident_id'], self.incident)
        self.deliver('SystemdSecond', self.host)

    def test_28_crash_outcome(self):
        before, invocation = self.host.processes(), self.host.show('InvocationID')
        self.assertEqual(len(before), 2)
        root('kill', '-9', self.host.show('MainPID'))
        self.host.wait_ready(restarts=1, previous=invocation)
        self.assertEqual(self.host.show('NRestarts'), '1')
        self.assertEqual(before.keys() & self.host.processes().keys(), set())
        self.stop()


if __name__ == '__main__':
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    source = Path(sys.argv.pop(1)).resolve()
    unittest.main(verbosity=2, failfast=True)
