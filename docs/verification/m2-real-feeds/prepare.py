"""Generate private lab inputs. Run before Compose, then again with --import-ca."""

import argparse
import base64
import hashlib
import json
import os
import secrets
from pathlib import Path


def b64(data):
    return base64.urlsafe_b64encode(data).decode().rstrip('=')


def create(path, text):
    with path.open('x') as out:
        out.write(text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--import-ca', action='store_true')
    args = parser.parse_args()
    lab = Path(os.environ['LAB'])
    os.umask(0o077)

    if args.import_ca:
        refs = {ref: (lab / ref).read_text() for ref in
                ('icinga-hook', 'am-token', 'burst-token', 'queue-token')}
        refs['icinga-stream'] = {'bytes': b64((lab / 'stream-password').read_bytes())}
        refs['icinga-ca'] = {'bytes': b64((lab / 'icinga-ca.pem').read_bytes())}
        create(lab / 'secrets.json', json.dumps(refs))
        return

    (lab / 'icinga-private').mkdir()
    (lab / 'metrics').mkdir()
    for name in ('key', 'icinga-hook', 'am-token', 'burst-token', 'queue-token',
                 'stream-password', 'driver-password'):
        create(lab / name, secrets.token_urlsafe(32))
    create(lab / 'icinga-private/token', (lab / 'icinga-hook').read_text())
    create(lab / 'icinga-private/private.conf', '\n'.join([
        'const CorreliaSenderPath = "/usr/local/bin/correlia-icinga2-notify"',
        'const CorreliaBaseUrl = "http://127.0.0.1:18082"',
        'const CorreliaSource = "11111111-1111-4111-8111-111111111111"',
        'const CorreliaTokenFile = "/data/lab/token"',
        'const CorreliaHmacKeyFile = ""',
        'const CorreliaCaFile = ""',
        f'const CorreliaStreamApiPassword = "{(lab / "stream-password").read_text()}"',
        f'const LabDriverApiPassword = "{(lab / "driver-password").read_text()}"',
        '',
    ]))
    create(lab / 'metrics/metrics', 'lab_disk_fill_percent 10\n')
    token = secrets.token_bytes(32)
    create(lab / 'operator-token', b64(token))
    create(lab / 'operators.json', json.dumps({'m2-lab': hashlib.sha256(token).hexdigest()}))


if __name__ == '__main__':
    main()
