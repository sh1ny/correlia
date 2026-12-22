"""Checks the staged candidate inputs: first broken copies, then the real build.

The real build runs in a disposable clone that holds private test values where a
developer's checkout keeps private or ignored files.
"""

import io
import json
import os
from pathlib import Path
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
        write(stage / f'plugins/linux_{arch}/output-nats', elf(arch))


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
        check.check_stage(self.stage)

    def test_missing_files_are_named(self):
        for name in ('arm64/bin/main', 'amd64/bin/correlia-plugins', 'arm64/lib/libserverpod_argon2.so',
                     'plugins/linux_arm64/output-nats', 'common/web/app/main.dart.js',
                     f'common/migrations/{MIGRATION}/definition.sql'):
            with self.subTest(name):
                path = self.stage / name
                data = path.read_bytes()
                path.unlink()
                self.rejects(path.name, check.check_stage, self.stage)
                path.write_bytes(data)

    def test_other_cpu_is_rejected(self):
        for name, arch in (('arm64/bin/main', 'amd64'), ('amd64/lib/libsqlite3.so', 'arm64'),
                           ('plugins/linux_arm64/output-nats', 'amd64')):
            with self.subTest(name):
                path = self.stage / name
                data = path.read_bytes()
                path.write_bytes(elf(arch))
                self.rejects('is not built for', check.check_stage, self.stage)
                path.write_bytes(data)

    def test_private_values_are_rejected_across_reads(self):
        path = self.stage / 'common/web/app/index.html'
        path.write_bytes(b'x' * (io.DEFAULT_BUFFER_SIZE * 128 - 5) + check.CANARY + b'x')
        self.rejects('private build input', check.check_stage, self.stage)
        path.write_bytes(b'public')
        write(self.stage / 'passwords.yaml', b'other')
        self.rejects('unexpected staged input', check.check_stage, self.stage)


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
        check.check_stage(self.stage)

    def test_canaries_absent_from_context_and_layers(self):
        with self.candidate.open('rb') as stream:
            check.Scanner(stream, 'the candidate archive').finish()


if __name__ == '__main__':
    unittest.main(verbosity=2)
