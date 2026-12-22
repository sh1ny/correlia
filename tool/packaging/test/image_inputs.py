"""Checks the staged candidate inputs: first broken copies, then the real build.

The real build runs in a disposable clone that holds private test values where a
developer's checkout keeps private or ignored files.
"""

import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import unittest
import uuid

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'tool/packaging'))
import check  # noqa: E402

PRIVATE_FILES = ('correlia_server/config/passwords.yaml', '.private/secret', '.env',
                 'build/packaging/old', 'correlia_server/web/app/old.js', 'correlia_flutter/web/local.txt',
                 'correlia_server/migrations/local/definition.sql', 'correlia_server/schema/local.sql',
                 'tool/evaluation/bundle/.private/local-test')
MIGRATION = '20260101000000000-example'
VERSION = '1.2.3'
PLUGIN_VERSION = check.VERSION_FILE.read_text().strip()
ARM_PLUGIN = 'plugins/' + check.plugin_file(VERSION, 'arm64')
DEBIAN = ('debian:bookworm-slim'
          '@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c')


def elf(arch):
    header = bytearray(64)
    header[:6] = b'\x7fELF\x02\x01'
    struct.pack_into('<H', header, 18, check.MACHINES[arch])
    return bytes(header)


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def small_stage(stage):
    """Writes a complete stage of tiny files."""
    for name in check.COMMON_FILES:
        write(stage / 'common' / name, b'public')
    write(stage / 'common/migrations/migration_registry.txt', f'### Generated\n\n{MIGRATION}\n'.encode())
    for name in check.MIGRATION_FILES:
        write(stage / 'common/migrations' / MIGRATION / name, b'public')
    write(stage / 'common/schema/0001_example.sql', b'public')
    for arch in check.MACHINES:
        for name in check.NATIVE_FILES:
            write(stage / arch / name, elf(arch))


    platforms = {}
    for arch in check.MACHINES:
        write(stage / 'plugins' / check.plugin_file(VERSION, arch), elf(arch))
        platforms[f'linux_{arch}'] = {'sha256': hashlib.sha256(elf(arch)).hexdigest()}
    write_lock(stage, platforms)
    write(stage / 'plugins' / check.INSTALL_LOCK, b'')
    for path in [stage / 'plugins', *(stage / 'plugins').rglob('*')]:
        path.chmod(0o600 if path.name in (check.LOCKFILE, check.INSTALL_LOCK) else 0o700)


def write_lock(stage, platforms):
    entry = {'name': 'output-nats', 'platforms': platforms, 'protocol': 'correlia.plugin.v1', 'version': VERSION}
    write(stage / 'plugins' / check.LOCKFILE,
          json.dumps({'format': 1, 'plugins': [entry]}, separators=(',', ':')).encode() + b'\n')


class Scratch(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix='correlia-packaging-test-')
        self.addCleanup(directory.cleanup)
        self.scratch = Path(directory.name)
        self.stage = self.scratch / 'stage'
        small_stage(self.stage)

    def rejects(self, reason, call, *args):
        with self.assertRaisesRegex(check.Rejected, reason) as caught:
            call(*args)
        self.assertNotIn(check.CANARY.decode(), str(caught.exception))


class BrokenStage(Scratch):
    def test_complete_stage_passes(self):
        check.check_stage(self.stage, VERSION)

    def test_missing_files_are_named(self):
        for name in ('arm64/bin/main', 'amd64/bin/correlia-plugins', 'arm64/lib/libserverpod_argon2.so',
                     ARM_PLUGIN, 'common/web/app/main.dart.js',
                     f'common/migrations/{MIGRATION}/definition.sql'):
            with self.subTest(name):
                path = self.stage / name
                data = path.read_bytes()
                path.unlink()
                self.rejects(path.name, check.check_stage, self.stage, VERSION)
                path.write_bytes(data)

    def test_other_cpu_is_rejected(self):
        for name, arch in (('arm64/bin/main', 'amd64'), ('amd64/lib/libsqlite3.so', 'arm64'),
                           (ARM_PLUGIN, 'amd64')):
            with self.subTest(name):
                path = self.stage / name
                data = path.read_bytes()
                path.write_bytes(elf(arch))
                self.rejects('is not built for', check.check_stage, self.stage, VERSION)
                path.write_bytes(data)

    def test_private_values_are_rejected_across_reads(self):
        path = self.stage / 'common/web/app/index.html'
        path.write_bytes(b'x' * (io.DEFAULT_BUFFER_SIZE * 128 - 5) + check.CANARY + b'x')
        self.rejects('private build input', check.check_stage, self.stage, VERSION)
        path.write_bytes(b'public')
        write(self.stage / 'passwords.yaml', b'other')
        self.rejects('unexpected staged input', check.check_stage, self.stage, VERSION)


class BrokenPlugins(Scratch):
    def rejects_tree(self, reason):
        self.rejects(reason, check.check_plugins, self.stage / 'plugins', VERSION)

    def test_lock_must_list_both_platforms_and_the_same_bytes(self):
        lock = self.stage / 'plugins' / check.LOCKFILE
        original = lock.read_bytes()
        platforms = json.loads(original)['plugins'][0]['platforms']
        write_lock(self.stage, {'linux_amd64': platforms['linux_amd64']})
        self.rejects_tree('lockfile does not match')
        lock.write_bytes(original.rstrip(b'\n'))
        self.rejects_tree('lockfile does not match')
        lock.write_bytes(original)
        with (self.stage / ARM_PLUGIN).open('ab') as executable:
            executable.write(b'x')
        self.rejects_tree('lockfile does not match')

    def test_only_one_private_installed_version_is_accepted(self):
        self.rejects('is missing', check.check_plugins, self.stage / 'plugins', '1.2.4')
        flat = self.stage / 'plugins/output-nats'
        flat.write_bytes(elf('amd64'))
        self.rejects_tree('outside the installed version')
        flat.unlink()
        (self.stage / ARM_PLUGIN).chmod(0o755)
        self.rejects_tree('must have mode 0700')


class Workload(unittest.TestCase):
    def test_config_selects_the_installed_version_without_a_checksum(self):
        config = (ROOT / 'tool/packaging/test/ingest.yaml').read_text()
        self.assertRegex(config, r'(?m)^format_version: 3$')
        self.assertRegex(config, rf'(?m)^    version: {re.escape(PLUGIN_VERSION)}$')
        self.assertNotIn('sha256', config)


class RealBuild(unittest.TestCase):
    """Builds once, because one build takes minutes."""

    @classmethod
    def setUpClass(cls):
        directory = tempfile.TemporaryDirectory(prefix='correlia-packaging-build-')
        cls.addClassCleanup(directory.cleanup)
        scratch = Path(directory.name)
        checkout = scratch / 'checkout'
        subprocess.run(['git', 'clone', '--quiet', '--shared', '--no-tags', str(ROOT), str(checkout)], check=True)
        shutil.copytree(ROOT / 'tool/packaging', checkout / 'tool/packaging', dirs_exist_ok=True,
                        ignore=shutil.ignore_patterns('__pycache__'))
        shutil.copy2(ROOT / 'mise.toml', checkout / 'mise.toml')
        for name in PRIVATE_FILES:
            write(checkout / name, check.CANARY + uuid.uuid4().hex.encode())
        cls.candidate = scratch / 'candidate.tar'
        result = subprocess.run(
            ['mise', 'exec', '--', 'bash', 'tool/packaging/stage.sh', str(cls.candidate)], cwd=checkout,
            env={**os.environ, 'MISE_TRUSTED_CONFIG_PATHS': str(checkout)}, capture_output=True)
        cls.output = result.stdout + result.stderr
        if check.CANARY in cls.output:
            raise AssertionError('private build input leaked to the build output')
        if result.returncode:
            raise AssertionError('The build failed:\n' + cls.output.decode(errors='replace')[-8000:])
        cls.stage = scratch / 'stage'
        cls.stage.mkdir()
        with tarfile.open(cls.candidate, 'r:') as archive:
            archive.extractall(cls.stage, filter='tar')

    @classmethod
    def tearDownClass(cls):
        # CI uploads this file only when the whole run passed.
        output = os.environ.get('CORRELIA_CHECKED_CANDIDATE')
        if output:
            shutil.copyfile(cls.candidate, output)

    def test_built_elf_machines_match_targets(self):
        check.check_stage(self.stage, PLUGIN_VERSION)

    def test_canaries_absent_from_context_and_layers(self):
        with self.candidate.open('rb') as stream:
            check.Scanner(stream, 'the candidate archive').finish()

    def test_verify_rejects_changed_installed_file(self):
        """Changes a copy inside a container, where every parent directory is trusted."""
        result = subprocess.run(
            ['docker', 'run', '--rm', '--interactive', '--network', 'none', '--read-only', '--cap-drop', 'ALL',
             '--user', f'{os.getuid()}:{os.getgid()}', '--tmpfs', f'/opt/copy:mode=0700,uid={os.getuid()}',
             '--volume', f'{self.stage}:/stage:ro', DEBIAN, 'sh', '-eu', '-c', """
                cp -a /stage/plugins /opt/copy/plugins
                /stage/amd64/bin/correlia-plugins verify --dir /opt/copy/plugins
                printf x >> "/opt/copy/plugins/$1"
                code=0
                /stage/amd64/bin/correlia-plugins verify --dir /opt/copy/plugins || code=$?
                cmp /stage/plugins/_correlia-plugins.lock.json /opt/copy/plugins/_correlia-plugins.lock.json
                exit "$code"
             """, 'sh', check.plugin_file(PLUGIN_VERSION, 'amd64')], capture_output=True, text=True)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 1, output)
        self.assertIn('mismatch', output)
        for identity in ('output-nats', PLUGIN_VERSION, 'linux_amd64'):
            self.assertIn(identity, output)
        self.assertNotRegex(output, r'[0-9a-f]{64}')


if __name__ == '__main__':
    unittest.main(verbosity=2)
