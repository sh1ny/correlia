"""Runs the candidate image of this machine's CPU with real services in a private stack.

Usage: python3 tool/packaging/test/native_image.py <candidate archive>
"""

import datetime
import hashlib
import io
import json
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
HANG_GUARD_SECONDS = 20 * 60
candidate = Path()


def redact(text):
    """Hides tokens, keys, checksums and codes in failure messages."""
    return re.sub(r'[\w-]{40,}|\b[0-9]{6}\b', '<hidden>', text)


class Stack:
    """One private Compose project with its own generated secrets."""

    def __init__(self, image, key_owner=check.RUNTIME_USER):
        self.name = f'correlia-candidate-{uuid.uuid4().hex[:12]}'
        self.password, self.bearer, self.key = (secrets.token_urlsafe(32) for _ in range(3))
        self.key_owner = key_owner
        self.environment = {'PATH': '/usr/local/bin:/usr/bin:/bin', 'HOME': str(Path.home()),
                            'CANDIDATE_IMAGE': image, 'POSTGRES_PASSWORD': self.password}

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
        passwords = 'development:\n' + ''.join(f'  {name}: "{value}"\n' for name, value in (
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
        self.compose('--profile', 'setup', 'down', '--volumes', '--timeout', '120')
        for kind in (['ps', '--all'], ['volume', 'ls'], ['network', 'ls']):
            left = subprocess.run(['docker', *kind, '--quiet', '--filter',
                                   f'label=com.docker.compose.project={self.name}'], check=True, capture_output=True)
            if left.stdout.strip():
                raise AssertionError(f'the test stack left a resource behind: docker {kind[0]}')


class NativeImage(unittest.TestCase):
    """Builds the image once and shares one running stack."""

    @classmethod
    def setUpClass(cls):
        directory = tempfile.TemporaryDirectory(prefix='correlia-candidate-')
        cls.addClassCleanup(directory.cleanup)
        cls.stage = Path(directory.name)
        with tarfile.open(candidate, 'r:') as archive:
            archive.extractall(cls.stage, filter='tar')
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

    def processes(self):
        """Maps the executable of each server container process to its status fields."""
        output = self.stack.shell('for p in /proc/[0-9]*; do exe=$(readlink $p/exe) || continue; '
                                  'echo "exe: $exe"; cat $p/status; done')
        result = {}
        for part in output.split('exe: ')[1:]:
            name, _, status = part.partition('\n')
            result[name] = dict(line.split(':\t', 1) for line in status.splitlines() if ':\t' in line)
        return result

    def require_restricted(self, processes):
        user = '\t'.join([str(check.RUNTIME_USER)] * 4)
        for name, status in processes.items():
            with self.subTest(name):
                self.assertEqual((status['Uid'], status['Gid'], status['NoNewPrivs']), (user, user, '1'))
                for field in ('CapInh', 'CapPrm', 'CapEff', 'CapBnd', 'CapAmb'):
                    self.assertEqual(int(status[field], 16), 0, field)


if __name__ == '__main__':
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    candidate = Path(sys.argv.pop(1)).resolve()
    unittest.main(verbosity=2)
