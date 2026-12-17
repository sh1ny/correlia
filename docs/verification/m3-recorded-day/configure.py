"""Publishes the day's sources and rules in an evaluation install, the way its README describes.

    python3 configure.py <install folder> [--divide N]

It reads the active revision, stops the stack, edits ingest.yaml and the private files, and leaves
the stack stopped. Start it with `docker compose up --wait`. --divide N divides every time window
in the rules by N, for a replay that runs N times faster than the day. Nothing else differs.
"""

import argparse
import base64
import json
import os
import secrets
import subprocess
from pathlib import Path

import yaml

ALERTMANAGER = 'a63282a7-6aa6-4d61-97c3-66ff84362db1'
ICINGA = '5d0c6a52-30a4-4f5e-9d51-3f2f0f6f7a10'
NAMESPACE = 'm3-day'
CURRENT = '''SELECT c.revision, c."snapshotId" FROM ingest_active_config a
  JOIN ingest_config_snapshot c ON c."snapshotId"=a."snapshotId" WHERE a.singleton=1;'''


def private(path, text):
    scratch = path.with_suffix('.new')
    scratch.touch(mode=0o600)
    scratch.write_text(text)
    scratch.replace(path)


def rules(divide):
    document = yaml.safe_load(Path(__file__).with_name('rules.yaml').read_text())
    for rule in document['correlation']['rules']:
        for window in ('reopen_seconds', 'max_open_seconds'):
            if window in rule:
                rule[window], rest = divmod(rule[window], divide)
                assert rest == 0, f'{rule["id"]}: {window} is not a multiple of {divide}'
    return document


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('install', type=Path)
    parser.add_argument('--divide', type=int, default=1)
    options = parser.parse_args()
    install, added = options.install, rules(options.divide)

    def compose(*arguments, **more):
        return subprocess.run(['docker', 'compose', *arguments], cwd=install, check=True, **more)

    revision, snapshot = compose(
        'exec', '-T', '--user', 'postgres', 'postgres', 'psql', '-X', '-v', 'ON_ERROR_STOP=1',
        '-At', '-U', 'postgres', '-d', 'correlia', '-c', CURRENT,
        capture_output=True, text=True).stdout.strip().split('|')
    compose('down')

    config = yaml.safe_load((install / 'ingest.yaml').read_text())
    reference = f'm3-day-icinga2-r{int(revision) + 1}'
    token = base64.urlsafe_b64encode(secrets.token_bytes(32)).decode().rstrip('=')
    sources = {source['id']: source for source in config['sources']}
    shipped = sources[ALERTMANAGER]
    shipped['namespace'] = NAMESPACE
    if ICINGA not in sources:
        config['sources'].append({
            'id': ICINGA, 'kind': 'icinga2', 'enabled': True, 'namespace': NAMESPACE,
            'credentials': [{'type': 'bearer', 'ref': reference}],
            'output_ids': list(shipped['output_ids'])})
        store = install / '.private' / 'secrets.json'
        private(store, json.dumps(json.loads(store.read_text()) | {reference: token}))
        private(install / '.private' / 'icinga2.bearer', token)
    config |= added | {'revision': int(revision) + 1, 'expected_active_snapshot': snapshot}
    target = install / 'ingest.yaml'
    mode = target.stat().st_mode & 0o777
    scratch = target.with_suffix('.new')
    scratch.write_text(yaml.safe_dump(config, sort_keys=False))
    os.chmod(scratch, mode)
    scratch.replace(target)
    print('revision', int(revision) + 1, 'is ready. Windows:',
          {rule['id']: rule['reopen_seconds'] for rule in added['correlation']['rules']})


main()
