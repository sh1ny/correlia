"""Checks the image build: first broken plugin trees, then the real build of an extracted source.

Usage: python3 tool/packaging/test/image_inputs.py <extracted source>

The real build runs in a copy that holds private test values where an operator's
folder keeps private or old files.
"""

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import uuid

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check  # noqa: E402

PRIVATE_FILES = ('correlia_server/config/passwords.yaml', 'correlia_server/config/local.yaml', '.private/secret',
                 '.env', 'tls/server.key', 'build/packaging/old', 'correlia_server/web/app/old.js',
                 'correlia_flutter/web/local.txt', 'correlia_flutter/build/old.js',
                 'correlia_server/migrations/local/definition.sql', 'correlia_server/schema/local.sql',
                 'plugins/output-nats/local.txt', 'tool/evaluation/bundle/.private/local-test',
                 'tool/evaluation/bundle/.env', 'tool/evaluation/bundle/tls/server.key')
VERSION = '1.2.3'
ARM_PLUGIN = 'plugins/' + check.plugin_file(VERSION, 'arm64')
source = Path()


def elf(arch):
    header = bytearray(64)
    header[:6] = b'\x7fELF\x02\x01'
    struct.pack_into('<H', header, 18, check.MACHINES[arch])
    return bytes(header)


class BrokenPlugins(unittest.TestCase):
    def setUp(self):
        self.pins = {f'linux_{arch}': hashlib.sha256(elf(arch)).hexdigest() for arch in check.MACHINES}
        self.tree = {'plugins/' + check.plugin_file(VERSION, arch): self.entry(elf(arch)) for arch in check.MACHINES}
        self.tree['plugins/' + check.INSTALL_LOCK] = self.entry(b'')
        self.write_lock(self.pins)
        check.check_plugins(self.tree, VERSION, self.pins)

    def entry(self, data):
        return check.Entry(data, 0o700, (check.RUNTIME_USER, check.RUNTIME_USER))

    def write_lock(self, platforms):
        entry = {'name': 'output-nats', 'platforms': {name: {'sha256': value} for name, value in platforms.items()},
                 'protocol': 'correlia.plugin.v1', 'version': VERSION}
        self.tree['plugins/' + check.LOCKFILE] = self.entry(
            json.dumps({'format': 1, 'plugins': [entry]}, separators=(',', ':')).encode() + b'\n')

    def rejects(self, reason, version=VERSION):
        with self.assertRaisesRegex(check.Rejected, reason):
            check.check_plugins(self.tree, version, self.pins)

    def test_lock_must_list_both_platforms_and_the_same_bytes(self):
        self.write_lock({'linux_amd64': self.pins['linux_amd64']})
        self.rejects('lockfile does not match')
        self.write_lock(self.pins)
        changed = elf('arm64') + b'x'
        self.tree[ARM_PLUGIN] = self.entry(changed)
        self.rejects('lockfile does not match')
        self.write_lock({**self.pins, 'linux_arm64': hashlib.sha256(changed).hexdigest()})
        self.rejects('reviewed checksum')

    def test_only_one_installed_version_for_the_right_cpus_is_accepted(self):
        self.rejects('is missing', version='1.2.4')
        self.tree['plugins/output-nats'] = self.entry(elf('amd64'))
        self.rejects('outside the installed version')
        del self.tree['plugins/output-nats']
        self.tree[ARM_PLUGIN] = self.entry(elf('amd64'))
        self.rejects('is not built for arm64')


class Workload(unittest.TestCase):
    def test_config_selects_the_installed_version_without_a_checksum(self):
        config = (source / 'tool/evaluation/bundle/ingest.example.yaml').read_text()
        version = (source / 'plugins/output-nats/VERSION').read_text().strip()
        self.assertRegex(config, r'(?m)^format_version: 3$')
        self.assertRegex(config, rf'(?m)^    version: {re.escape(version)}$')
        self.assertNotIn('sha256', config)


class RealBuild(unittest.TestCase):
    """Builds once with the operator's command. The refusals reuse that build's cached toolchains."""

    @classmethod
    def setUpClass(cls):
        directory = tempfile.TemporaryDirectory(prefix='correlia-inputs-')
        cls.addClassCleanup(directory.cleanup)
        cls.scratch = Path(directory.name)
        cls.copy = cls.scratch / 'source'
        shutil.copytree(source, cls.copy)
        for name in PRIVATE_FILES:
            path = cls.copy / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(check.CANARY + uuid.uuid4().hex.encode())
        # A source unpacked under umask 077 must build the same image.
        subprocess.run(['chmod', '-R', 'go-rwx', cls.copy], check=True)
        cls.image = f'correlia:inputs-{uuid.uuid4().hex[:12]}'
        # The operator's .env holds a test value, so Compose must not read it here.
        result = cls.run_docker('compose', '--env-file', '/dev/null', '--progress', 'plain', 'build', 'correlia',
                                cwd=cls.copy / 'tool/evaluation/bundle')
        if result.returncode:
            raise AssertionError('the build failed:\n' + result.stdout[-8000:])
        cls.addClassCleanup(subprocess.run, ['docker', 'image', 'rm', cls.image], check=True,
                            stdout=subprocess.DEVNULL)

    @classmethod
    def run_docker(cls, *args, cwd=None):
        result = subprocess.run(['docker', *args], cwd=cwd, env={**os.environ, 'CORRELIA_IMAGE': cls.image},
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        check.scan(result.stdout, 'the build output')
        return subprocess.CompletedProcess(args, result.returncode, result.stdout.decode(errors='replace'))

    def refuses(self, stage, file, old, new, reason):
        """Builds [stage] with one changed [file] and requires a failure that leaves no image."""
        path = self.copy / file
        original = path.read_text()
        self.addCleanup(path.write_text, original)
        self.assertIn(old, original)
        path.write_text(original.replace(old, new, 1))
        image = f'{self.image}-refused'
        result = self.run_docker('build', '--progress', 'plain', '--target', stage, '--tag', image,
                                 '--file', str(self.copy / 'tool/packaging/Dockerfile'), str(self.copy))
        self.assertNotEqual(result.returncode, 0)
        self.assertRegex(result.stdout, reason)
        self.assertNotEqual(self.run_docker('image', 'inspect', image).returncode, 0)

    def test_built_elf_machines_match_targets(self):
        check.check_config(self.image)
        tree = check.installed_files(self.image)
        check.check_native(tree, check.HOST)
        check.check_plugins(tree, check.VERSION_FILE.read_text().strip(),
                            check.reviewed_pins((self.copy / 'plugins/output-nats/SHA256SUMS').read_text()))
        check.check_access(tree)
        other = next(arch for arch in check.MACHINES if arch != check.HOST)
        for name in ('bin/main', 'lib/libsqlite3.so'):
            with self.subTest(name), self.assertRaisesRegex(check.Rejected, 'is not built for'):
                check.check_native({**tree, name: tree[name]._replace(data=elf(other))}, check.HOST)

    def test_canaries_absent_from_context_and_layers(self):
        """The build output was scanned when it ran."""
        context = self.scratch / 'context'
        dockerfile = self.scratch / 'context.Dockerfile'
        dockerfile.write_text('FROM scratch\nCOPY . /\n')
        shutil.copy(self.copy / 'tool/packaging/Dockerfile.dockerignore', f'{dockerfile}.dockerignore')
        result = self.run_docker('build', '--file', str(dockerfile), '--output', f'type=local,dest={context}',
                                 str(self.copy))
        self.assertEqual(result.returncode, 0, result.stdout[-4000:])
        sent = {path.relative_to(context).as_posix(): path for path in context.rglob('*') if path.is_file()}
        self.assertIn('pubspec.lock', sent)
        self.assertEqual(set(sent) & set(PRIVATE_FILES), set())
        for name, path in sent.items():
            check.scan(path.read_bytes(), name)
        check.scan_saved_image(self.image)

    def test_locked_dependency(self):
        first = re.search(r'    version: ".*"', (self.copy / 'pubspec.lock').read_text())[0]
        self.refuses('packages', 'pubspec.lock', first, '    version: "0.0.1"', 'Unable to satisfy')

    def test_plugin_pin(self):
        pins = (self.copy / 'plugins/output-nats/SHA256SUMS').read_text()
        self.refuses('go', 'plugins/output-nats/SHA256SUMS', pins[:64], '0' * 64, 'output-nats: FAILED')


if __name__ == '__main__':
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    source = Path(sys.argv.pop(1)).resolve()
    unittest.main(verbosity=2)
