"""Build from a disposable source copy and inspect the actual Docker input and saved image."""

import gzip
import io
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tarfile
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[3]


def require_absent(stream, canaries, location):
    previous = b''
    while chunk := stream.read(1024 * 1024):
        data = previous + chunk
        if any(value in data for value in canaries):
            raise AssertionError(f'private build input leaked to {location}')
        previous = chunk[-64:]


def main():
    files = ('correlia_server/config/passwords.yaml', '.private/secret', 'build/evaluation/old',
             'tool/evaluation/bundle/.private/local-test')
    canaries = [uuid.uuid4().hex.encode() for _ in files]
    real_docker = shutil.which('docker')
    assert real_docker, 'Docker must be available to the image proof'
    with tempfile.TemporaryDirectory(prefix='correlia-m3c6-image-') as name:
        scratch = Path(name)
        checkout = scratch / 'source'
        subprocess.run(
            ['git', 'clone', '--quiet', '--shared', '--no-tags', str(ROOT), str(checkout)],
            check=True,
        )
        for path in ('tool/evaluation', 'mise.toml'):
            source = ROOT / path
            if source.is_dir():
                shutil.copytree(source, checkout / path, dirs_exist_ok=True,
                                ignore=shutil.ignore_patterns('*.md', '__pycache__'))
            else:
                shutil.copy2(source, checkout / path)
        modes = {'pg-hba.conf': 0o644, 'pg-ready': 0o755, 'setup': 0o755, 'send-example': 0o755,
                 'dead-letters': 0o755}
        for name, mode in modes.items():
            (checkout / 'tool/evaluation/bundle' / name).chmod(mode & 0o700)
        for name, value in zip(files, canaries, strict=True):
            path = checkout / name
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_bytes(value)
        wrapper = scratch / 'docker'
        wrapper.write_text('''#!/bin/bash
set -euo pipefail
if [[ $1 == build ]]; then
  cp -a -- "${@: -1}" "$CORRELIA_TEST_CONTEXT"
fi
exec "$CORRELIA_TEST_DOCKER" "$@"
''')
        wrapper.chmod(0o700)
        context = scratch / 'context'
        result = subprocess.run(
            ['mise', 'exec', '--', 'bash', 'tool/evaluation/build.sh', str(scratch / 'bundle')],
            cwd=checkout, capture_output=True,
            env={**os.environ, 'PATH': f'{scratch}:{os.environ["PATH"]}',
                 'MISE_TRUSTED_CONFIG_PATHS': str(checkout),
                 'CORRELIA_TEST_DOCKER': real_docker, 'CORRELIA_TEST_CONTEXT': str(context)},
        )
        require_absent(io.BytesIO(result.stdout + result.stderr), canaries, 'build output')
        if result.returncode:
            raise SystemExit(result.stderr.decode(errors='replace'))
        bundle = scratch / 'bundle'
        archive = bundle / 'correlia-image.tar'
        image = (bundle / 'image-reference').read_text().strip()
        try:
            for name, mode in modes.items():
                assert stat.S_IMODE((bundle / name).stat().st_mode) == mode, \
                    f'{name} has the wrong mode after a private checkout'
            assert context.is_dir(), 'did not observe the staged Docker context'
            for path in context.rglob('*'):
                if path.is_file():
                    with path.open('rb') as stream:
                        require_absent(stream, canaries, 'staged context')
            for path in bundle.rglob('*'):
                if path.is_file() and path.suffix != '.md' and path != archive:
                    with path.open('rb') as stream:
                        require_absent(stream, canaries, 'standalone bundle')
            with tarfile.open(archive, 'r:') as saved:
                manifest = json.load(saved.extractfile('manifest.json'))
                assert len(manifest) == 1 and manifest[0]['RepoTags'] == [image], manifest
                assert manifest[0]['Layers'], 'image has no runtime layers'
                for member in saved:
                    if member.isfile():
                        with saved.extractfile(member) as stream:
                            require_absent(stream, canaries, 'saved image blob')
                config = saved.extractfile(manifest[0]['Config']).read()
                assert json.loads(config)['history'], 'saved image has no history'
                artifacts = set()
                for path in manifest[0]['Layers']:
                    with saved.extractfile(path) as stream:
                        if stream.peek(2).startswith(b'\x1f\x8b'):
                            with gzip.GzipFile(fileobj=stream) as decoded:
                                require_absent(decoded, canaries, 'decoded image layer')
                    with saved.extractfile(path) as stream, tarfile.open(fileobj=stream, mode='r|*') as layer:
                        for entry in layer:
                            artifacts.add(entry.name.removeprefix('./'))
                needed = {'opt/correlia/bin/main', 'opt/correlia/plugins/output-nats',
                          'opt/correlia/web/app/index.html', 'opt/correlia/schema/0026_incident_console_history.sql',
                          'opt/correlia/migrations/migration_registry.txt'}
                assert needed <= artifacts, needed - artifacts
                migration_dirs = {
                    path.rsplit('/', 1)[0] for path in artifacts
                    if path.startswith('opt/correlia/migrations/') and path.endswith('/definition.sql')
                }
                assert migration_dirs, 'no Serverpod definitions shipped'
                for directory in migration_dirs:
                    assert f'{directory}/definition.json' in artifacts, directory
                    assert f'{directory}/definition_project.json' in artifacts, directory
                    assert f'{directory}/migration.json' in artifacts, directory
            for name in ('compose.yaml', 'image-reference'):
                assert (bundle / name).is_file(), name
            assert not (bundle / 'pubspec.yaml').exists() and not (bundle / '.git').exists()
            output = os.environ.get('CORRELIA_EVAL_VERIFIED_BUNDLE')
            if output:
                shutil.move(bundle, Path(output))
        finally:
            subprocess.run([real_docker, 'image', 'rm', image], check=True, stdout=subprocess.DEVNULL)
    print(json.dumps({'runtime_context_checked': True, 'all_image_layers_checked': True,
                      'standalone_artifacts_checked': True}))


if __name__ == '__main__':
    main()
