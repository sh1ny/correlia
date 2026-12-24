"""Send passive check results, change the lab metric or read Correlia as a signed-in person.

Never prints credentials.
"""

import argparse
import base64
import collections
import concurrent.futures
import datetime
import getpass
import json
import os
import ssl
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path


API = 'http://127.0.0.1:18080'
WEB = 'http://127.0.0.1:18082'
SOURCE = '11111111-1111-4111-8111-11111111111'
DEAD_LETTERS = Path(__file__).resolve().parents[3] / 'tool/evaluation/bundle/dead-letters'


def post(url, data, authorization=None, context=None):
    headers = {'Content-Type': 'application/json', 'Accept': 'application/json'}
    if authorization:
        headers['Authorization'] = authorization
    return request_json(url, headers, json.dumps(data).encode(), context)


def request_json(url, headers, data=None, context=None):
    request = urllib.request.Request(url, data, headers)
    try:
        response = urllib.request.urlopen(request, context=context, timeout=10)
    except urllib.error.HTTPError as error:
        response = error
    with response:
        body = response.read().decode()
        return response.status, response.headers.get('Retry-After'), body


def icinga_credentials(lab):
    password = (lab / 'driver-password').read_text()
    auth = 'Basic ' + base64.b64encode(f'lab-driver:{password}'.encode()).decode()
    context = ssl.create_default_context(cafile=lab / 'icinga-ca.pem')
    return auth, context


def icinga(lab, action, data):
    auth, context = icinga_credentials(lab)
    status, _, text = post(f'https://localhost:15665/v1/actions/{action}', data, auth, context)
    if status != 200 or any(row['code'] != 200 for row in json.loads(text)['results']):
        raise SystemExit(f'{action}: HTTP {status} {text}')
    print(action, text)


def check(lab, target, state, output):
    obj = {'type': 'Host', 'filter': 'host.name == "lab-host"'} if target == 'host' else {
        'type': 'Service', 'filter': f'service.name == "{target}"'}
    now = time.time()
    icinga(lab, 'process-check-result', dict(obj, exit_status=state, plugin_output=output,
                                             execution_start=now, execution_end=now))


def hook(lab, source, data):
    who = 'burst-token' if source == 4 else 'queue-token'
    auth = 'Bearer ' + (lab / who).read_text()
    return post(f'{WEB}/hooks/alertmanager/{SOURCE}{source}', data, auth)


def sample(name):
    now = datetime.datetime.now(datetime.timezone.utc).isoformat()
    return {'version': '4', 'status': 'firing', 'alerts': [{
        'status': 'firing', 'labels': {'alertname': name, 'severity': 'warning'}, 'annotations': {},
        'startsAt': now, 'endsAt': '0001-01-01T00:00:00Z',
    }]}


def read_signed_in(email, path, data, role):
    """Print one Correlia answer, read in a session that ends with this call."""
    refused = 'Correlia could not sign you in.'
    sign_in = f'{API}/codeSignIn'
    if post(f'{sign_in}/requestCode', {'email': email})[0] != 200:
        raise SystemExit(refused)
    if sys.stdin.isatty():
        code = getpass.getpass('Six-digit code: ')
    else:
        print('Six-digit code: ', end='', file=sys.stderr, flush=True)
        code = sys.stdin.readline()
    status, _, body = post(f'{sign_in}/signIn', {'email': email, 'code': code.strip()})
    if status != 200:
        raise SystemExit(refused)
    session = 'Bearer ' + json.loads(body)['token']
    try:
        status, _, body = post(f'{API}/{path}', data, session)
        if status == 200:
            print(body)
    finally:
        # 401: the session had already ended.
        if post(f'{API}/serverpod_auth_core.status/signOutDevice', {}, session)[0] not in (200, 401):
            print('Could not sign out. The session stays valid until it expires.', file=sys.stderr)
    if status in (400, 401):
        raise SystemExit(f'Sign in as {role}.')
    if status != 200:
        raise SystemExit(f'{path}: HTTP {status}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='command', required=True)
    result = sub.add_parser('check')
    result.add_argument('target', choices=['host', 'disk', 'flap', 'gap'])
    result.add_argument('state', type=int, choices=range(3))
    result.add_argument('output')
    inspect = sub.add_parser('inspect')
    inspect.add_argument('target', choices=['host', 'disk', 'flap', 'gap'])
    metric = sub.add_parser('metric')
    metric.add_argument('value', type=int)
    for name in ('ack', 'clear-ack', 'downtime', 'end-downtime', 'flap', 'rate', 'queue', 'probe',
                 'dead'):
        sub.add_parser(name)
    for name in ('status', 'snapshot'):
        read = sub.add_parser(name, help='asks for a sign-in code')
        read.add_argument('--email', required=True, help='your invited address')
    dead_list = sub.add_parser('dead-list', help='asks for a sign-in code')
    dead_list.add_argument('email', help='the address of the lab admin')
    args = parser.parse_args()
    lab = Path(os.environ['LAB'])
    obj = {'type': 'Service', 'filter': 'service.name == "disk"'}
    match args.command:
        case 'check':
            check(lab, args.target, args.state, args.output)
        case 'inspect':
            target = 'hosts/lab-host' if args.target == 'host' else 'services/lab-host!' + args.target
            attrs = 'attrs=state&attrs=state_type&attrs=last_state_change&attrs=last_check_result'
            auth, context = icinga_credentials(lab)
            status, _, text = request_json(
                f'https://localhost:15665/v1/objects/{target}?{attrs}',
                {'Accept': 'application/json', 'Authorization': auth}, context=context)
            if status != 200:
                raise SystemExit(f'object query: HTTP {status} {text}')
            for row in json.loads(text)['results']:
                print(json.dumps(row['attrs']))
        case 'metric':
            staged = lab / 'metrics/staged'
            staged.write_text(f'lab_disk_fill_percent {args.value}\n')
            staged.replace(lab / 'metrics/metrics')
        case 'ack':
            icinga(lab, 'acknowledge-problem',
                   dict(obj, author='lab-operator', comment='ack lab disk', notify=True))
        case 'clear-ack':
            icinga(lab, 'remove-acknowledgement', obj)
        case 'downtime':
            now = int(time.time())
            icinga(lab, 'schedule-downtime', dict(obj, start_time=now - 1, end_time=now + 300,
                                                 fixed=True, author='lab-operator', comment='lab window'))
        case 'end-downtime':
            icinga(lab, 'remove-downtime', {'type': 'Downtime', 'filter': 'downtime.service_name == "disk"'})
        case 'flap':
            for i in range(24):
                check(lab, 'flap', 2 if i % 2 == 0 else 0, f'flap transition {i + 1}')
            for i in range(24):
                check(lab, 'flap', 0, f'stable check {i + 1}')
        case 'rate':
            with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
                rows = list(pool.map(lambda i: hook(lab, 4, sample(f'RateLab{i}')), range(8)))
            print(dict(collections.Counter((code, retry) for code, retry, _ in rows)))
        case 'queue':
            first = sample('QueueLab0')
            for data in [first, *(sample(f'QueueLab{i}') for i in range(1, 5)), first]:
                code, retry, _ = hook(lab, 5, data)
                print(data['alerts'][0]['labels']['alertname'], code, retry)
        case 'probe':
            code, retry, _ = hook(lab, 5, sample('PressureProbe'))
            print(code, retry)
        case 'dead':
            code, retry, _ = hook(lab, 5, {'version': '4', 'status': 'firing', 'alerts': [{'status': 'firing'}]})
            print(code, retry)
        case 'dead-list':
            raise SystemExit(subprocess.run([sys.executable, DEAD_LETTERS, args.email, 'list',
                                             '--kind', 'raw', '--scope', SOURCE + '5']).returncode)
        case 'status':
            read_signed_in(args.email, 'icinga2Stream/status', {'sourceId': SOURCE + '2'},
                           'an operator or admin')
        case 'snapshot':
            read_signed_in(args.email, 'alertConsole/snapshot', {},
                           'a viewer, operator or admin')


if __name__ == '__main__':
    main()
