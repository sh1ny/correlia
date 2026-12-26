"""Checks the source archive that `mise run package:build` makes from a commit."""

import hashlib
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[3]
BUILD = 'tool/evaluation/build.sh'
COMPOSE = 'tool/evaluation/bundle/compose.yaml'
VERSION = '1.2.3-rc.4'
NOTES = f'changes/{VERSION}.md'
EXCLUDED = ('.agents', '.claude', '.codex', '.omp', 'contracts/baselines/event-v1.0.binpb')
NOTICES = ('LICENSE', 'THIRD_PARTY_NOTICES', 'openspec/schemas/specwright/LICENSE-OpenSpec')


class Source(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix='correlia-source-')
        self.addCleanup(directory.cleanup)
        self.scratch = Path(directory.name)
        self.checkout = self.scratch / 'checkout'

    def git(self, *args):
        identity = ('-c', 'user.name=Test', '-c', 'user.email=test@example.test', '-c', 'commit.gpgsign=false')
        return subprocess.run(['git', *identity, *args], cwd=self.checkout, check=True, capture_output=True).stdout

    def commit(self):
        self.git('add', '--all')
        self.git('commit', '--quiet', '--allow-empty', '--no-verify', '--message', 'fixture')

    def build(self, output, *commit):
        return subprocess.run(['bash', BUILD, str(output), *commit], cwd=self.checkout, capture_output=True, text=True)

    def test_commit_archive_and_sum(self):
        """Packs this repository as it is now, committed in a disposable clone."""
        subprocess.run(['git', 'clone', '--quiet', '--shared', '--no-tags', str(ROOT), str(self.checkout)], check=True)
        listed = subprocess.run(['git', 'ls-files', '-z', '--cached', '--others', '--exclude-standard'],
                                cwd=ROOT, check=True, capture_output=True).stdout.decode()
        self.git('rm', '-r', '--quiet', '.')
        for name in filter(None, listed.split('\0')):
            if (ROOT / name).exists():
                (self.checkout / name).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ROOT / name, self.checkout / name)
        self.commit()
        tracked = {}
        for line in self.git('ls-tree', '-r', '-z', 'HEAD').decode().split('\0')[:-1]:
            mode, _, blob, name = line.replace('\t', ' ', 1).split(' ', 3)
            if not name.startswith(tuple(f'{path}/' for path in EXCLUDED)) and name not in EXCLUDED:
                tracked[name] = (mode, blob)
        version = (self.checkout / 'VERSION').read_text().strip()
        # Neither a later edit nor an untracked file belongs to the commit.
        (self.checkout / 'LICENSE').write_text('edited')
        (self.checkout / 'tool/evaluation/bundle/.env').write_text('private')

        output = self.scratch / 'output'
        result = self.build(output)
        self.assertEqual(result.returncode, 0, result.stderr)
        name = f'correlia-{version}-source.tar.gz'
        self.assertEqual(sorted(path.name for path in output.iterdir()), ['SHA256SUMS', name])
        digest = hashlib.sha256((output / name).read_bytes()).hexdigest()
        self.assertEqual((output / 'SHA256SUMS').read_text(), f'{digest}  {name}\n')
        packed = {}
        with tarfile.open(output / name) as archive:
            for entry in archive:
                root, _, path = entry.name.partition('/')
                self.assertEqual(root, f'correlia-{version}')
                if entry.isfile():
                    data = archive.extractfile(entry).read()
                    blob = hashlib.sha1(b'blob %d\0' % len(data) + data).hexdigest()
                    packed[path] = ({0o644: '100644', 0o755: '100755'}[entry.mode], blob)
        self.assertEqual(packed, tracked)
        self.assertEqual(packed['tool/evaluation/bundle/setup'][0], '100755')
        self.assertLessEqual(set(NOTICES), set(packed))
        self.assertNotEqual(self.build(output).returncode, 0, 'an existing output was replaced')

    def test_version_notes_and_image_agree(self):
        """Changes one part of a small correct repository at a time."""
        image = f'name: demo\n\nx-app-image: &app-image\n  image: ${{CORRELIA_IMAGE:-correlia:{VERSION}}}\n'
        other = image.replace('rc.4', 'rc.5')
        good = {'VERSION': f'{VERSION}\n', NOTES: 'Changes\n', COMPOSE: image}
        (self.checkout / BUILD).parent.mkdir(parents=True)
        shutil.copy2(ROOT / BUILD, self.checkout / BUILD)
        self.git('init', '--quiet')

        def attempt(changes):
            for name, text in {**good, **changes}.items():
                path = self.checkout / name
                path.unlink(missing_ok=True)
                if text is not None:
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text(text)
            self.commit()
            return self.build(self.scratch / f'output-{self.git("rev-parse", "HEAD").decode().strip()}')

        self.assertEqual(attempt({}).returncode, 0)
        for changes, reason in (
                *(({'VERSION': text}, 'VERSION') for text in
                  ('', '1.2\n', 'v1.2.3\n', '01.2.3\n', '1.2.3-rc.0\n', '1.2.3-beta.1\n', '1.2.3\n1.2.4\n')),
                ({'VERSION': None}, 'VERSION'), ({COMPOSE: other}, 'compose.yaml'),
                # The right tag only in a comment.
                ({COMPOSE: other + ''.join(f'# {line}\n' for line in image.splitlines())}, 'compose.yaml'),
                ({NOTES: None}, NOTES), ({NOTES: ' \n\n'}, NOTES)):
            with self.subTest(changes):
                result = attempt(changes)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(reason, result.stderr)


if __name__ == '__main__':
    unittest.main(verbosity=2)
