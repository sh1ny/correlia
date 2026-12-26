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

TESTS = Path(__file__).resolve().parent
sys.path[:0] = [str(TESTS.parent), str(TESTS)]
import check  # noqa: E402
import native_image  # noqa: E402

GLIBC = (2, 34)
ROOT, SETTINGS, UNIT = Path('/opt/correlia'), Path('/etc/correlia'), Path('/etc/systemd/system/correlia.service')
PORTS = {'postgres': 5432, 'nats': 4222, 'smtp': 1025, 'inbox': 8025, 'api': 18080, 'web': 18082}
source = tree = Path()


def run(*args, data=None, cwd=None):
    """Runs a command and returns its output. A failure hides tokens and codes."""
    result = subprocess.run([str(arg) for arg in args], input=data, capture_output=True, text=True, cwd=cwd)
    if result.returncode:
        raise AssertionError(f'{" ".join(map(str, args[:4]))} exited with {result.returncode}: '
                             + native_image.redact((result.stdout + result.stderr)[-2000:]))
    return result.stdout


def root(*args, **options):
    return run('sudo', '-n', *args, **options)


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
            self.assertEqual({name for name in files if name.startswith(f'{folder}/') and name.endswith('.sql')}, shipped)
        self.assertEqual(json.loads(entries['web/app/assets/assets/config.json'].data), {'apiUrl': f'{native_image.API}/'})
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


if __name__ == '__main__':
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    source = Path(sys.argv.pop(1)).resolve()
    unittest.main(verbosity=2)
