"""Runs the candidate image of this machine's CPU with real services in a private stack.

Usage: python3 tool/packaging/test/native_image.py <candidate archive>
"""

import datetime
import hashlib
import io
import json
import os
from pathlib import Path
import platform
import re
import secrets
import signal
import subprocess
import sys
import tarfile
import tempfile
import unittest
import uuid

TESTS = Path(__file__).resolve().parent
sys.path[:0] = [str(TESTS.parent), str(TESTS)]
import check  # noqa: E402
import probe  # noqa: E402

ARCH = {'x86_64': 'amd64', 'aarch64': 'arm64'}[platform.machine()]
OTHER_USER = check.RUNTIME_USER + 1
SOURCE = 'a63282a7-6aa6-4d61-97c3-66ff84362db1'
API = 'http://127.0.0.1:18080'
WEB = 'http://127.0.0.1:18082'
READY = 'Ready to serve'
HANG_GUARD_SECONDS = 20 * 60
candidate = Path()


def hang_guard(*_):
    raise TimeoutError('the test hung')


def redact(text):
    """Hides tokens, keys, checksums and codes in failure messages."""
    return re.sub(r'[\w-]{40,}|\b[0-9]{6}\b', '<hidden>', text)


class Stack:
    """One private Compose project with its own generated secrets."""

    def __init__(self, image, key_owner=check.RUNTIME_USER):
        self.name = f'correlia-candidate-{uuid.uuid4().hex[:12]}'
        self.password, self.bearer, self.key = (secrets.token_urlsafe(32) for _ in range(3))
        self.key_owner = key_owner
        self.environment = {**os.environ, 'CANDIDATE_IMAGE': image, 'POSTGRES_PASSWORD': self.password}

    def attempt(self, *args, data=None):
        return subprocess.run(['docker', 'compose', '--project-name', self.name, '--file', str(TESTS / 'compose.yaml'),
                               *args], input=data, capture_output=True, env=self.environment)

    def compose(self, *args, data=None):
        result = self.attempt(*args, data=data)
        if result.returncode:
            raise AssertionError(f'docker compose {args[0]} exited with {result.returncode}: '
                                 + redact(result.stderr.decode(errors='replace')[-2000:]))
        return result.stdout.decode()

    def write_inputs(self):
        """Fills the private volume through standard input, so no secret is an argument."""
        passwords = 'production:\n' + ''.join(f'  {name}: "{value}"\n' for name, value in (
            ('database', self.password), ('serviceSecret', secrets.token_urlsafe(32)),
            ('emailSecretHashPepper', secrets.token_urlsafe(32)),
            ('serverSideSessionKeyHashPepper', secrets.token_urlsafe(32))))
        output = io.BytesIO()
        with tarfile.open(fileobj=output, mode='w') as archive:
            for name, text, owner in (
                    ('.', None, check.RUNTIME_USER), ('passwords.yaml', passwords, check.RUNTIME_USER),
                    ('secrets.json', json.dumps({'candidate-alertmanager': self.bearer}), check.RUNTIME_USER),
                    ('ingest.yaml', (TESTS / 'ingest.yaml').read_text(), check.RUNTIME_USER),
                    ('storage.key', self.key, self.key_owner)):
                entry = tarfile.TarInfo(name)
                entry.uid = entry.gid = owner
                if text is None:
                    entry.type, entry.mode = tarfile.DIRTYPE, 0o500
                    archive.addfile(entry)
                else:
                    entry.mode, entry.size = 0o400, len(text.encode())
                    archive.addfile(entry, io.BytesIO(text.encode()))
        self.compose('run', '--rm', '-T', 'inputs', data=output.getvalue())

    def http(self, url, body=None, bearer=None):
        request = {'url': url, 'body': body, 'headers': {'Authorization': f'Bearer {bearer}'} if bearer else {}}
        return json.loads(self.compose('exec', '-T', 'probe', 'python', '/probe.py', 'http',
                                       data=json.dumps(request).encode()))

    def shell(self, script):
        """Runs [script] in the server container as the image user."""
        return self.compose('exec', '-T', 'correlia', 'sh', '-euc', script)

    def container(self, service):
        identity = self.compose('ps', '--all', '--quiet', service).strip()
        return json.loads(subprocess.run(['docker', 'inspect', identity], check=True, capture_output=True).stdout)[0]

    def close(self):
        """Stops the server before its services, then requires that nothing is left."""
        self.compose('stop', 'correlia')
        killed = self.compose('ps', '--all', '--quiet', 'correlia') and \
            self.container('correlia')['State']['ExitCode'] == 137
        self.compose('--profile', 'setup', 'down', '--volumes', '--timeout', '120')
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
    """Builds the image once and shares one running stack."""

    def setUp(self):
        signal.alarm(HANG_GUARD_SECONDS)
        self.addCleanup(signal.alarm, 0)

    @classmethod
    def setUpClass(cls):
        signal.signal(signal.SIGALRM, hang_guard)
        signal.alarm(HANG_GUARD_SECONDS)
        directory = tempfile.TemporaryDirectory(prefix='correlia-candidate-')
        cls.addClassCleanup(directory.cleanup)
        cls.stage = Path(directory.name)
        with tarfile.open(candidate, 'r:') as archive:
            archive.extractall(cls.stage, filter='tar')
        cls.version = check.VERSION_FILE.read_text().strip()
        cls.image = f'correlia-candidate:{uuid.uuid4().hex}'
        subprocess.run(['bash', str(TESTS.parent / 'image.sh'), str(candidate), cls.image], check=True)
        cls.addClassCleanup(subprocess.run, ['docker', 'image', 'rm', cls.image], check=True, stdout=subprocess.DEVNULL)
        cls.stack = Stack(cls.image)
        cls.addClassCleanup(cls.stack.close)
        cls.stack.write_inputs()
        cls.stack.compose('up', '--detach', '--wait')

    def test_image_runs_natively_with_its_system_packages(self):
        self.assertEqual(self.stack.shell('uname -m').strip(), platform.machine())
        self.stack.shell('test -s /etc/ssl/certs/ca-certificates.crt; ls /usr/lib/*/libssl.so.3; psql --version')

    def test_server_runs_with_every_restriction(self):
        processes = self.processes()
        self.assertIn('/opt/correlia/bin/main', processes)
        self.require_restricted(processes)
        for path in ('/opt/correlia', '/opt/correlia/plugins', '/run/correlia', '/etc'):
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
        built = self.stage / 'common/web/app'
        self.assertEqual(page['body'], (built / 'index.html').read_text())
        for name in ('flutter_bootstrap.js', 'main.dart.js', 'canvaskit/canvaskit.js'):
            with self.subTest(name):
                served = self.stack.http(f'{WEB}/{name}')
                self.assertEqual(served['status'], 200)
                self.assertTrue(served['body'] == (built / name).read_text(), 'the served file differs from the build')
        self.assertIn('"useLocalCanvasKit":true', (built / 'flutter_bootstrap.js').read_text())
        applied = self.sql("SELECT version FROM serverpod_migrations WHERE module = 'correlia'")
        packaged = (self.stage / 'common/migrations/migration_registry.txt').read_text().split()
        self.assertEqual(applied, packaged[-1])

    def test_compiled_production_listeners(self):
        """Reads the kernel's socket tables, because the private network would hide a wildcard listener."""
        self.assertEqual(self.listeners('/opt/correlia/bin/main'),
                         [('0100007F', 18080), ('0100007F', 18082)])  # 127.0.0.1 as the kernel writes it
        for url in (f'{API}/readyz', f'{WEB}/', f'{WEB}/main.dart.js'):
            with self.subTest(url):
                self.assertEqual(self.stack.http(url)['status'], 200)
        for port in (18080, 18082):
            with self.subTest(port):
                request = json.dumps({'url': f'http://127.0.0.2:{port}/'}).encode()
                refused = self.stack.attempt('exec', '-T', 'probe', 'python', '/probe.py', 'http', data=request)
                self.assertNotEqual(refused.returncode, 0)
                self.assertIn('Connection refused', refused.stderr.decode())

    def test_published_pins_match_staged_lock(self):
        lock = (self.stage / 'plugins' / check.LOCKFILE).read_text()
        self.assertEqual(self.stack.shell(f'cat plugins/{check.LOCKFILE}'), lock)
        listing = 'tar --create plugins | sha256sum'
        before = self.stack.shell(listing)
        self.assertEqual(self.stack.shell('bin/correlia-plugins verify').strip(),
                         f'ok output-nats {self.version} linux_{ARCH}')
        self.assertEqual(self.stack.shell(listing), before)
        stored = json.loads(self.sql('SELECT s."publicJson" FROM ingest_active_config a '
                                     'JOIN ingest_config_snapshot s USING ("snapshotId")'))
        [output] = stored['outputs']
        self.assertEqual((output['plugin'], output['version']), ('output-nats', self.version))
        hashes = {name: value['sha256'] for name, value in
                  check.check_plugins(self.stage / 'plugins', self.version).items()}
        self.assertEqual(output['checksums'], hashes)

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
        """Claims the first admin, then signs in again with an ordinary mailed code."""
        email = 'admin@example.invalid'
        log = self.stack.compose('logs', '--no-log-prefix', 'correlia')
        proof = {'token': re.findall(r'First admin setup token: ([\w-]{43})', log)[-1], 'email': email}
        self.call('firstAdmin/requestCode', proof)
        self.call('firstAdmin/claim', {**proof, 'code': self.mailed_code(1)})

        self.call('codeSignIn/requestCode', {'email': email})
        code = self.mailed_code(2)
        # Only the Boolean leaves the database, never the hash.
        self.assertEqual(self.sql(
            """SELECT bool_and(c."challengeCodeHash" LIKE '$argon2id$%') AND count(*) = 1
               FROM serverpod_auth_idp_email_account_otp_login_request r
               JOIN serverpod_auth_idp_secret_challenge c ON c.id = r."challengeId" """), 't')
        wrong = f'{(int(code) + 1) % 1000000:06}'
        refused = self.stack.http(f'{API}/codeSignIn/signIn', {'email': email, 'code': wrong})
        self.assertEqual(refused['status'], 400)
        self.assertIn('SignInRefusedException', refused['body'])
        session = self.call('codeSignIn/signIn', {'email': email, 'code': code})
        self.assertEqual(self.stack.http(f'{API}/me/get', {})['status'], 401)
        person = self.call('me/get', {}, bearer=session['token'])
        self.assertEqual((person['email'], person['role']), (email, 'admin'))
        self.deliver('CandidateSignedIn')

    def test_stack_is_private(self):
        for service in ('postgres', 'nats', 'mail', 'probe', 'correlia'):
            with self.subTest(service):
                container = self.stack.container(service)
                self.assertFalse(container['HostConfig']['PortBindings'])
                self.assertFalse(any((container['NetworkSettings']['Ports'] or {}).values()))
                self.assertFalse(container['HostConfig']['Privileged'])
        self.assertEqual(self.stack.shell('ls /sys/class/net').split(), ['lo'])

    def sql(self, statement):
        return self.stack.compose('exec', '-T', '--user', 'postgres', 'postgres', 'psql', '-X', '-At', '-v',
                                  'ON_ERROR_STOP=1', '-d', 'correlia', data=statement.encode()).strip()

    def call(self, method, body, bearer=None):
        response = self.stack.http(f'{API}/{method}', body, bearer)
        if response['status'] != 200:
            raise AssertionError(f'{method} returned {response["status"]}: {redact(response["body"])}')
        return json.loads(response['body'] or 'null')

    def mailed_code(self, expected):
        mailbox = 'http://127.0.0.1:8025'
        messages = json.loads(self.stack.http(f'{mailbox}/api/v1/messages')['body'])
        return probe.newest_code(messages, self.stack.http(f'{mailbox}/view/latest.txt')['body'], expected)

    def deliver(self, alertname):
        """Sends one alert and waits until its event and incident are in the stream."""
        labels = {'alertname': alertname, 'instance': 'candidate.invalid', 'severity': 'critical'}
        payload = {
            'version': '4', 'groupKey': alertname, 'status': 'firing', 'receiver': 'correlia',
            'groupLabels': {'alertname': alertname}, 'commonLabels': labels, 'commonAnnotations': {},
            'externalURL': 'http://127.0.0.1:19093', 'alerts': [{
                'status': 'firing', 'labels': labels, 'annotations': {},
                'startsAt': datetime.datetime.now(datetime.UTC).isoformat(), 'endsAt': '0001-01-01T00:00:00Z',
                'generatorURL': '', 'fingerprint': hashlib.sha256(alertname.encode()).hexdigest()[:16]}]}
        accepted = self.stack.http(f'{WEB}/hooks/alertmanager/{SOURCE}', payload, self.stack.bearer)
        self.assertEqual(accepted['status'], 202)
        found = json.loads(self.stack.compose('exec', '-T', 'probe', 'python', '/probe.py', 'delivery', alertname))
        incident = found['incident']['data']
        self.assertEqual((incident['status'], incident['crossed'], incident['active_members']), ('open', True, 1))
        self.assertEqual(self.sql(
            f"""SELECT i.id FROM incidents i JOIN incident_alerts a ON a.incident_id = i.id
                WHERE i.display_parts::text LIKE '%{alertname}%'"""), incident['incident_id'])

    def processes(self):
        """Maps the executable of each server container process to its status fields."""
        output = self.stack.shell('for p in /proc/[0-9]*; do exe=$(readlink $p/exe) && status=$(cat $p/status) '
                                  '|| continue; echo "exe: $exe"; printf "%s\\n" "$status"; done')
        result = {}
        for part in output.split('exe: ')[1:]:
            name, _, status = part.partition('\n')
            result[name] = dict(line.split(':\t', 1) for line in status.splitlines() if ':\t' in line)
        return result

    def listeners(self, executable):
        """Returns the address and port of each TCP socket that [executable] listens on."""
        sockets = set(re.findall(r'socket:\[(\d+)\]', self.stack.shell(
            f'for p in /proc/[0-9]*; do if [ "$(readlink $p/exe)" = {executable} ]; then '
            'for f in $p/fd/*; do readlink $f || :; done; fi; done')))
        self.assertTrue(sockets, 'the server has no visible socket')
        result = []
        for line in self.stack.shell('cat /proc/net/tcp; if [ -e /proc/net/tcp6 ]; then cat /proc/net/tcp6; fi'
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
        stack = Stack(self.image, key_owner=OTHER_USER)
        self.addCleanup(stack.close)
        stack.write_inputs()
        self.assertNotEqual(stack.attempt('up', '--detach', '--wait').returncode, 0)
        state = stack.container('correlia')['State']
        self.assertEqual(state['Status'], 'exited')
        self.assertNotEqual(state['ExitCode'], 0)
        log = stack.compose('logs', '--no-log-prefix')
        self.assertTrue('secret_key' in log, 'the log does not name the storage key input')
        self.assertFalse(READY in log, 'the server became ready')
        self.assertFalse(stack.key in log, 'the log shows the storage key')
        key = stack.compose('run', '--rm', '-T', '--entrypoint', 'sh', 'inputs', '-c',
                            'cat /run/correlia/storage.key; stat -c :%u:%a /run/correlia/storage.key')
        self.assertTrue(key == f'{stack.key}:{OTHER_USER}:400\n', 'the start changed the storage key')


if __name__ == '__main__':
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    candidate = Path(sys.argv.pop(1)).resolve()
    unittest.main(verbosity=2)
