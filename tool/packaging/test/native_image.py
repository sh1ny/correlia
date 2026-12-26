"""Builds the image from an extracted source on this machine's CPU and runs the shipped Compose bundle.

Usage: python3 tool/packaging/test/native_image.py <extracted source>
"""

import datetime
import hashlib
import json
import os
from pathlib import Path
import platform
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
import probe  # noqa: E402

ARCH = check.HOST
OTHER_USER = check.RUNTIME_USER + 1
SOURCE = 'a63282a7-6aa6-4d61-97c3-66ff84362db1'
ADMIN = 'admin@example.invalid'
API = 'http://127.0.0.1:18080'
WEB = 'http://127.0.0.1:18082'
READY = 'Ready to serve'
DESCRIPTION = 'Correlia collects monitoring alerts and groups related alerts into incidents.'
HANG_GUARD_SECONDS = 20 * 60
PROBE_IMAGE = 'python:3.13-alpine@sha256:2dafa4c95926379dcc636436837cce19e084c7c42cf65f141e011529febca06e'
LOOPBACK, EVERY_ADDRESS = '0100007F', '00000000'  # as the kernel writes them
# Runs the server as a local install does: no listen address and no published port.
LOCAL = '''
services:
  correlia:
    environment: {CORRELIA_LISTEN_ADDRESS: }
    ports: !reset []
'''
source = Path()


def hang_guard(*_):
    raise TimeoutError('the test hung')


def redact(text):
    """Hides tokens, keys, checksums and codes in failure messages."""
    return re.sub(r'[\w-]{40,}|\b[0-9]{6}\b', '<hidden>', text)


class Stack:
    """One installation of the shipped bundle with its mailbox, under its own project name."""

    def __init__(self, bundle, image, local=False):
        self.name = f'correlia-native-{uuid.uuid4().hex[:12]}'
        self.local = local
        self.directory = Path(tempfile.mkdtemp(prefix='correlia-native-'))
        for path in bundle.iterdir():
            if path.is_file():
                shutil.copy(path, self.directory)
        self.image = image
        self.environment = {**os.environ, 'COMPOSE_PROJECT_NAME': self.name, 'CORRELIA_IMAGE': image}
        self.files = ['--file', 'compose.yaml', '--file', 'compose.mail.yaml']
        if local:
            (self.directory / 'compose.local.yaml').write_text(LOCAL)
            self.files += ['--file', 'compose.local.yaml']

    def run(self, *args, data=None):
        return subprocess.run(args, input=data, capture_output=True, env=self.environment, cwd=self.directory)

    def checked(self, *args, data=None):
        result = self.run(*args, data=data)
        if result.returncode:
            raise AssertionError(f'{" ".join(args[:3])} exited with {result.returncode}: '
                                 + redact(result.stderr.decode(errors='replace')[-2000:]))
        return result.stdout.decode()

    def attempt(self, *args):
        return self.run('docker', 'compose', *self.files, *args)

    def compose(self, *args, data=None):
        return self.checked('docker', 'compose', *self.files, *args, data=data)

    def setup(self):
        self.checked('./setup')
        self.bearer = (self.directory / '.private/alertmanager.bearer').read_text().strip()

    def private(self, script):
        """Runs [script] as root in a container that sees only the private folder."""
        return self.checked('docker', 'run', '--rm', '--pull', 'never', '--network', 'none', '--user', '0:0',
                            '--mount', f'type=bind,source={self.directory}/.private,target=/private',
                            '--workdir', '/private', '--entrypoint', 'sh', self.image, '-euc', script)

    def probe(self, network, *args, data=None):
        """Runs probe.py on [network], which can be another container's."""
        return self.run('docker', 'run', '--rm', '--interactive', '--network', network, '--mount',
                        f'type=bind,source={TESTS / "probe.py"},target=/probe.py,readonly',
                        PROBE_IMAGE, 'python', '/probe.py', *args, data=data)

    def inside(self, service):
        return f'container:{self.container(service)["Id"]}'

    def http(self, url, body=None, bearer=None):
        """Sends a request as this computer does, or beside the server when no port is published."""
        request = {'url': url, 'body': body, 'headers': {'Authorization': f'Bearer {bearer}'} if bearer else {}}
        if not self.local:
            return probe.http(request)
        result = self.probe(self.inside('correlia'), 'http', data=json.dumps(request).encode())
        if result.returncode:
            raise AssertionError(redact(result.stderr.decode(errors='replace')[-2000:]))
        return json.loads(result.stdout)

    def shell(self, script):
        """Runs [script] in the server container as the image user."""
        return self.compose('exec', '-T', 'correlia', 'sh', '-euc', script)

    def containers(self):
        """Returns what Docker reports for every container of this project."""
        return json.loads(self.checked('docker', 'inspect', *self.compose('ps', '--all', '--quiet').split()))

    def container(self, service):
        return next(item for item in self.containers()
                    if item['Config']['Labels']['com.docker.compose.service'] == service)

    def bindings(self):
        """Returns every host port that Docker opened for this project."""
        return sorted((binding['HostIp'], binding['HostPort'], port) for item in self.containers()
                      for port, bound in (item['NetworkSettings']['Ports'] or {}).items() for binding in bound or [])

    def close(self):
        """Stops the server before its services, then requires that nothing is left."""
        try:
            self.compose('stop', 'correlia')
            killed = self.compose('ps', '--all', '--quiet', 'correlia') and \
                self.container('correlia')['State']['ExitCode'] == 137
            self.compose('down', '--volumes', '--timeout', '120')
        finally:
            if (self.directory / '.private').exists():
                self.private(f'chown -R {os.getuid()}:{os.getgid()} .')
            shutil.rmtree(self.directory)
        for kind in (['ps', '--all'], ['volume', 'ls'], ['network', 'ls']):
            left = subprocess.run(['docker', *kind, '--quiet', '--filter',
                                   f'label=com.docker.compose.project={self.name}'], check=True, capture_output=True)
            if left.stdout.strip():
                raise AssertionError(f'the test stack left a resource behind: docker {kind[0]}')
        if killed:
            raise AssertionError('the server did not stop on its own')


class Evidence(unittest.TestCase):
    """A ready server, another alert's records or an empty mailbox prove nothing."""

    def test_delivery_needs_the_event_and_its_own_incident(self):
        def event(identity, name):
            return ('correlia.v1.ev.default.alert.alertmanager.critical',
                    {'id': identity, 'data': {'labels': {'alertname': name}}})

        def incident(cause, change='threshold_crossed'):
            return ('correlia.v1.incident.default.open',
                    {'id': f'incident-{cause}', 'data': {'cause_event_id': cause, 'change_kind': change}})

        for records in ([], [event('a', 'Other'), incident('a')], [event('b', 'Mine')],
                        [event('b', 'Mine'), incident('a')], [incident('b')],
                        [event('b', 'Mine'), incident('b', 'opened')]):
            with self.subTest(records), self.assertRaises(EOFError):
                probe.find_delivery(records, 'Mine')
        found = probe.find_delivery([incident('a'), incident('b'), event('b', 'Mine')], 'Mine')
        self.assertEqual((found['event']['id'], found['incident']['id']), ('b', 'incident-b'))

    def test_code_needs_the_expected_new_mail(self):
        for messages, text in (({'total': 0}, ''), ({'total': 1}, 'Welcome.'), ({'total': 1}, 'Your sign-in code is 12.'),
                               ({'total': 2}, 'Your sign-in code is 123456.')):
            with self.subTest(text), self.assertRaises(ValueError):
                probe.newest_code(messages, text, 1)
        self.assertEqual(probe.newest_code({'total': 1}, 'Your sign-in code is 123456.', 1), '123456')


class NativeImage(unittest.TestCase):
    """Builds the image once and shares one shipped and one local launch."""

    def setUp(self):
        signal.alarm(HANG_GUARD_SECONDS)
        self.addCleanup(signal.alarm, 0)

    @classmethod
    def setUpClass(cls):
        signal.signal(signal.SIGALRM, hang_guard)
        signal.alarm(HANG_GUARD_SECONDS)
        cls.version = check.VERSION_FILE.read_text().strip()
        cls.bundle = source / 'tool/evaluation/bundle'
        cls.image = f'correlia:native-{uuid.uuid4().hex[:12]}'
        subprocess.run(['docker', 'compose', 'build', 'correlia'], cwd=cls.bundle, check=True,
                       env={**os.environ, 'CORRELIA_IMAGE': cls.image})
        cls.addClassCleanup(subprocess.run, ['docker', 'image', 'rm', cls.image], check=True, stdout=subprocess.DEVNULL)
        cls.tree = check.installed_files(cls.image)
        cls.stack, cls.local = Stack(cls.bundle, cls.image), Stack(cls.bundle, cls.image, local=True)
        for stack in (cls.stack, cls.local):
            cls.addClassCleanup(stack.close)
            stack.setup()
            stack.compose('up', '--detach', '--wait', '--no-build')

    def test_image_runs_natively_with_its_system_packages(self):
        self.assertEqual(self.stack.shell('uname -m').strip(), platform.machine())
        self.stack.shell('test -s /etc/ssl/certs/ca-certificates.crt; ls /usr/lib/*/libssl.so.3')

    def test_server_runs_with_every_restriction(self):
        processes = self.processes()
        self.assertIn('/opt/correlia/bin/main', processes)
        self.require_restricted(processes)
        for path in ('/opt/correlia', '/opt/correlia/plugins', '/run/correlia', '/etc/correlia', '/etc'):
            with self.subTest(path):
                self.assertEqual(self.stack.shell(f'if (: > {path}/written) 2>/dev/null; then echo yes; fi'), '')
        mounts = {line.split()[1]: line.split()[3].split(',') for line in
                  self.stack.shell('cat /proc/mounts').splitlines()}
        self.assertIn('ro', mounts['/'])
        self.assertIn('ro', mounts['/run/correlia'])
        self.assertLessEqual({'rw', 'nosuid', 'nodev', 'noexec'}, set(mounts['/tmp']))
        self.assertEqual(self.stack.shell('stat -c %a:%u /tmp').strip(), '1777:0')

    def test_native_runtime_serves_built_console(self):
        self.assertTrue(READY in self.stack.compose('logs', '--no-log-prefix', 'correlia'), 'the ready message changed')
        page = self.stack.http(f'{WEB}/incidents')
        self.assertEqual((page['status'], page['type'].split(';')[0]), (200, 'text/html'))
        built = {name.removeprefix('web/app/'): entry.data.decode() for name, entry in self.tree.items()
                 if name.startswith('web/app/') and name.endswith(('.html', '.js', '.json'))}
        self.assertEqual(page['body'], built['index.html'])
        self.assertIn(f'<meta name="description" content="{DESCRIPTION}">', page['body'])
        manifest = self.stack.http(f'{WEB}/manifest.json')
        self.assertEqual((manifest['status'], json.loads(manifest['body'])['description']), (200, DESCRIPTION))
        for name in ('flutter_bootstrap.js', 'main.dart.js', 'canvaskit/canvaskit.js', 'assets/assets/config.json'):
            with self.subTest(name):
                served = self.stack.http(f'{WEB}/{name}')
                self.assertEqual(served['status'], 200)
                self.assertTrue(served['body'] == built[name], 'the served file differs from the build')
        self.assertEqual(json.loads(built['assets/assets/config.json']), {'apiUrl': f'{API}/'})
        self.assertIn('"useLocalCanvasKit":true', built['flutter_bootstrap.js'])
        applied = self.sql("SELECT version FROM serverpod_migrations WHERE module = 'correlia'")
        packaged = self.tree['migrations/migration_registry.txt'].data.split()
        self.assertEqual(applied, packaged[-1].decode())

    def refuses(self, result):
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Connection refused', result.stderr.decode())

    def test_compiled_production_listeners(self):
        """The local launch answers on its own loopback and nowhere else."""
        self.assertNotIn('CORRELIA_LISTEN_ADDRESS', self.local.shell('env'))
        self.assertEqual(self.listeners(self.local), [(LOOPBACK, 18080), (LOOPBACK, 18082)])
        for url in (f'{API}/readyz', f'{WEB}/', f'{WEB}/main.dart.js'):
            with self.subTest(url):
                self.assertEqual(self.local.http(url)['status'], 200)
        for network, host in ((self.local.inside('correlia'), '127.0.0.2'),
                              (f'{self.local.name}_default', 'correlia')):
            for port in (18080, 18082):
                with self.subTest(host, port=port):
                    request = json.dumps({'url': f'http://{host}:{port}/'}).encode()
                    self.refuses(self.local.probe(network, 'http', data=request))

    def test_compiled_compose_listeners(self):
        """The shipped launch listens on every address of its container, so Docker can reach it."""
        self.assertEqual(self.listeners(self.stack), [(EVERY_ADDRESS, 18080), (EVERY_ADDRESS, 18082)])
        for path, port in (('readyz', 18080), ('', 18082), ('main.dart.js', 18082)):
            with self.subTest(path):
                self.assertEqual(self.stack.http(f'http://127.0.0.1:{port}/{path}')['status'], 200)
                request = json.dumps({'url': f'http://correlia:{port}/{path}'}).encode()
                sibling = self.stack.probe(f'{self.stack.name}_default', 'http', data=request)
                self.assertEqual(sibling.returncode, 0, 'a container on the bridge cannot reach the server')
                self.assertEqual(json.loads(sibling.stdout)['status'], 200)

    def test_published_pins_match_installed_lock(self):
        pins = check.reviewed_pins((source / 'plugins/output-nats/SHA256SUMS').read_text())
        check.check_plugins(self.tree, self.version, pins)
        listing = 'tar --create plugins | sha256sum'
        before = self.stack.shell(listing)
        self.assertEqual(self.stack.shell('bin/correlia-plugins verify').strip(),
                         f'ok output-nats {self.version} linux_{ARCH}')
        self.assertEqual(self.stack.shell(listing), before)
        stored = json.loads(self.sql('SELECT s."publicJson" FROM ingest_active_config a '
                                     'JOIN ingest_config_snapshot s USING ("snapshotId")'))
        [output] = stored['outputs']
        self.assertEqual((output['plugin'], output['version']), ('output-nats', self.version))
        self.assertEqual(output['checksums'], pins)

    def test_verify_rejects_changed_installed_file(self):
        """Changes a disposable copy of this machine's installed executable."""
        result = subprocess.run(
            ['docker', 'run', '--rm', '--network', 'none', '--read-only', '--cap-drop', 'ALL',
             '--tmpfs', f'/opt/copy:mode=0700,uid={check.RUNTIME_USER}', '--entrypoint', 'sh', self.image, '-euc', """
                cp -a plugins /opt/copy/plugins
                bin/correlia-plugins verify --dir /opt/copy/plugins > /dev/null
                printf x >> "/opt/copy/plugins/$1"
                code=0
                bin/correlia-plugins verify --dir /opt/copy/plugins || code=$?
                cmp "plugins/$2" "/opt/copy/plugins/$2" || exit 9
                exit "$code"
             """, 'sh', check.plugin_file(self.version, ARCH), check.LOCKFILE], capture_output=True, text=True)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 1, redact(output))
        for identity in ('mismatch', 'output-nats', self.version, f'linux_{ARCH}'):
            self.assertIn(identity, redact(output))
        self.assertIsNone(re.search(r'[0-9a-f]{64}', output), 'verification printed a digest')

    def test_restricted_plugin_delivers_event_and_incident(self):
        self.deliver('CandidateRestricted')
        processes = self.processes()
        self.assertIn(f'/opt/correlia/plugins/{check.plugin_file(self.version, ARCH)}', processes)
        self.require_restricted(processes)
        # A row with a process ID holds what the running plugin reported. The server may write it after a delivery.
        while not (reported := self.sql('SELECT "pluginName", "pluginVersion" FROM plugin_instance_status '
                                        'WHERE pid IS NOT NULL')):
            pass
        self.assertEqual(reported, f'output-nats|{self.version}')

    def test_mailed_code_and_delivery_on_native_cpu(self):
        """Claims the first admin, then signs in again with an ordinary mailed code, on both launches."""
        for stack in (self.stack, self.local):
            with self.subTest(local=stack.local):
                self.claim(stack)
                self.sign_in(stack, 2)
                self.deliver('CandidateSignedIn', stack)

    def claim(self, stack):
        """Makes the first admin with the token from the log and the first mailed code."""
        log = stack.compose('logs', '--no-log-prefix', 'correlia')
        proof = {'token': re.findall(r'First admin setup token: ([\w-]{43})', log)[-1], 'email': ADMIN}
        self.call(stack, 'firstAdmin/requestCode', proof)
        self.call(stack, 'firstAdmin/claim', {**proof, 'code': self.mailed_code(stack, 1)})

    def sign_in(self, stack, mails):
        """Signs the admin in with a new code, the last of [mails] messages, and returns the person."""
        saved = 'SELECT id FROM serverpod_auth_idp_email_account_otp_login_request'
        earlier = self.sql(saved, stack)
        self.call(stack, 'codeSignIn/requestCode', {'email': ADMIN})
        # The answer comes first, then the mail, and the server saves the code last.
        while self.sql(saved, stack) in ('', earlier):
            pass
        code = self.mailed_code(stack, mails)
        # Only the Boolean leaves the database, never the hash.
        self.assertEqual(self.sql(
            """SELECT bool_and(c."challengeCodeHash" LIKE '$argon2id$%') AND count(*) = 1
               FROM serverpod_auth_idp_email_account_otp_login_request r
               JOIN serverpod_auth_idp_secret_challenge c ON c.id = r."challengeId" """, stack), 't')
        wrong = f'{(int(code) + 1) % 1000000:06}'
        refused = stack.http(f'{API}/codeSignIn/signIn', {'email': ADMIN, 'code': wrong})
        self.assertEqual(refused['status'], 400)
        self.assertIn('SignInRefusedException', refused['body'])
        session = self.call(stack, 'codeSignIn/signIn', {'email': ADMIN, 'code': code})
        self.assertEqual(stack.http(f'{API}/me/get', {})['status'], 401)
        person = self.call(stack, 'me/get', {}, bearer=session['token'])
        self.assertEqual((person['email'], person['role']), (ADMIN, 'admin'))
        return person

    def test_stack_is_private(self):
        self.assertEqual(self.stack.bindings(), [('127.0.0.1', '18080', '18080/tcp'),
                                                 ('127.0.0.1', '18082', '18082/tcp')])
        self.assertEqual(self.local.bindings(), [])
        for stack in (self.stack, self.local):
            containers = stack.containers()
            self.assertEqual(len(containers), 5)
            for container in containers:
                with self.subTest(container['Name']):
                    self.assertFalse(container['HostConfig']['Privileged'])
        for port in (18080, 18082):
            with self.subTest(port), self.assertRaises(ConnectionRefusedError):
                socket.create_connection(('127.0.0.2', port), timeout=30)

    def sql(self, statement, stack=None):
        return (stack or self.stack).compose('exec', '-T', '--user', 'postgres', 'postgres', 'psql', '-X', '-At', '-v',
                                  'ON_ERROR_STOP=1', '-d', 'correlia', data=statement.encode()).strip()

    def call(self, stack, method, body, bearer=None):
        response = stack.http(f'{API}/{method}', body, bearer)
        if response['status'] != 200:
            raise AssertionError(f'{method} returned {response["status"]}: {redact(response["body"])}')
        return json.loads(response['body'] or 'null')

    def mailed_code(self, stack, expected):
        def read(path):
            return stack.compose('exec', '-T', 'mail', 'wget', '-q', '-O', '-', f'http://127.0.0.1:8025/{path}')
        return probe.newest_code(json.loads(read('api/v1/messages')), read('view/latest.txt'), expected)

    def deliver(self, alertname, stack=None):
        """Sends one alert and waits until its event and incident are in the stream."""
        stack = stack or self.stack
        labels = {'alertname': alertname, 'instance': 'candidate.invalid', 'severity': 'critical'}
        payload = {
            'version': '4', 'groupKey': alertname, 'status': 'firing', 'receiver': 'correlia',
            'groupLabels': {'alertname': alertname}, 'commonLabels': labels, 'commonAnnotations': {},
            'externalURL': 'http://127.0.0.1:19093', 'alerts': [{
                'status': 'firing', 'labels': labels, 'annotations': {},
                'startsAt': datetime.datetime.now(datetime.UTC).isoformat(), 'endsAt': '0001-01-01T00:00:00Z',
                'generatorURL': '', 'fingerprint': hashlib.sha256(alertname.encode()).hexdigest()[:16]}]}
        accepted = stack.http(f'{WEB}/hooks/alertmanager/{SOURCE}', payload, stack.bearer)
        self.assertEqual(accepted['status'], 202)
        delivery = stack.probe(stack.inside('nats'), 'delivery', alertname)
        self.assertEqual(delivery.returncode, 0, redact(delivery.stderr.decode(errors='replace')))
        found = json.loads(delivery.stdout)
        incident = found['incident']['data']
        self.assertEqual((incident['status'], incident['crossed'], incident['active_members']), ('open', True, 1))
        self.assertEqual(self.sql(
            f"""SELECT i.id FROM incidents i JOIN incident_alerts a ON a.incident_id = i.id
                WHERE i.display_parts::text LIKE '%{alertname}%'""", stack), incident['incident_id'])
        return incident['incident_id']

    def processes(self):
        """Maps the executable of each server container process to its status fields."""
        output = self.stack.shell('for p in /proc/[0-9]*; do exe=$(readlink $p/exe) && status=$(cat $p/status) '
                                  '|| continue; echo "exe: $exe"; printf "%s\\n" "$status"; done')
        result = {}
        for part in output.split('exe: ')[1:]:
            name, _, status = part.partition('\n')
            result[name] = dict(line.split(':\t', 1) for line in status.splitlines() if ':\t' in line)
        return result

    def listeners(self, stack):
        """Returns the address and port of each TCP socket that the compiled server listens on."""
        executable = '/opt/correlia/bin/main'
        sockets = set(re.findall(r'socket:\[(\d+)\]', stack.shell(
            f'for p in /proc/[0-9]*; do if [ "$(readlink $p/exe)" = {executable} ]; then '
            'for f in $p/fd/*; do readlink $f || :; done; fi; done')))
        self.assertTrue(sockets, 'the server has no visible socket')
        result = []
        for line in stack.shell('cat /proc/net/tcp; if [ -e /proc/net/tcp6 ]; then cat /proc/net/tcp6; fi'
                                ).splitlines():
            row = line.split()
            if row[3] == '0A' and row[9] in sockets:  # 0A is LISTEN
                address, port = row[1].split(':')
                result.append((address, int(port, 16)))
        return sorted(result)

    def require_restricted(self, processes):
        user = '\t'.join([str(check.RUNTIME_USER)] * 4)
        for name, status in processes.items():
            with self.subTest(name):
                self.assertEqual((status['Uid'], status['Gid'], status['NoNewPrivs']), (user, user, '1'))
                for field in ('CapInh', 'CapPrm', 'CapEff', 'CapBnd', 'CapAmb'):
                    self.assertEqual(int(status[field], 16), 0, field)

    def test_foreign_key_blocks_start_without_disclosure(self):
        stack = Stack(self.bundle, self.image, local=True)
        self.addCleanup(stack.close)
        stack.setup()
        read_key = 'cat server/storage.key; stat -c :%u:%a server/storage.key'
        stack.private(f'chown {OTHER_USER}:{OTHER_USER} server/storage.key')
        key = stack.private(read_key)
        self.assertTrue(key.endswith(f':{OTHER_USER}:600\n'), 'the key has the wrong owner or mode')
        self.assertNotEqual(stack.attempt('up', '--detach', '--wait', '--no-build').returncode, 0)
        state = stack.container('correlia')['State']
        self.assertEqual(state['Status'], 'exited')
        self.assertNotEqual(state['ExitCode'], 0)
        log = stack.compose('logs', '--no-log-prefix')
        self.assertTrue('secret_key' in log, 'the log does not name the storage key input')
        self.assertFalse(READY in log, 'the server became ready')
        self.assertFalse(key.split()[0] in log, 'the log shows the storage key')
        self.assertTrue(stack.private(read_key) == key, 'the start changed the storage key')


if __name__ == '__main__':
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    source = Path(sys.argv.pop(1)).resolve()
    unittest.main(verbosity=2)
