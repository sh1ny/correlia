"""Send passive check results or change the lab metric. Never prints credentials.

`status` and `snapshot` need a signed-in person. Run `sign-in <address>` once
first: the address must be invited (`access invite <address> viewer`), and the
server must have a `signInMail` block. The command asks for the emailed code
and keeps the session cookie in `$LAB/session`, readable by its owner only.
"""

import argparse
import base64
import collections
import concurrent.futures
import datetime
import json
import os
import ssl
import time
import urllib.error
import urllib.request
from pathlib import Path


API = 'http://127.0.0.1:18080'
WEB = 'http://127.0.0.1:18082'
# The console origin server.sh allows; cookie calls name it, as a browser does.
ORIGIN = 'http://localhost:18082'
SOURCE = '11111111-1111-4111-8111-11111111111'


def post(url, data, authorization=None, context=None, cookie=None, cookies=None):
    headers = {'Content-Type': 'application/json', 'Accept': 'application/json'}
    if authorization:
        headers['Authorization'] = authorization
    if cookie:
        headers['Cookie'] = cookie
        headers['Origin'] = ORIGIN
        headers['x-serverpod-auth-mode'] = 'cookie'
    return request_json(url, headers, json.dumps(data).encode(), context, cookies)


def request_json(url, headers, data=None, context=None, cookies=None):
    request = urllib.request.Request(url, data, headers)
    try:
        response = urllib.request.urlopen(request, context=context, timeout=10)
    except urllib.error.HTTPError as error:
        response = error
    with response:
        body = response.read().decode()
        if cookies is not None:
            cookies.extend(response.headers.get_all('Set-Cookie') or [])
        return response.status, response.headers.get('Retry-After'), body


def sign_in(lab, address):
    status, _, text = post(f'{API}/signIn/requestCode', {'address': address})
    if status != 200:
        raise SystemExit(f'code request: HTTP {status} {text}')
    code = input('Code from the email: ').strip()
    cookies = []
    status, _, text = post(f'{API}/signIn/enterCode', {'address': address, 'code': code},
                           cookies=cookies)
    if status != 200 or not cookies:
        raise SystemExit(f'code entry: HTTP {status} {text}')
    session = lab / 'session'
    session.unlink(missing_ok=True)
    fd = os.open(session, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, 'w') as file:
        file.write(cookies[0].split(';', 1)[0])
    print('signed in')


def signed_in(lab, path, data):
    session = lab / 'session'
    if not session.exists():
        raise SystemExit('not signed in: run sign-in <address> first')
    status, _, text = post(f'{API}/{path}', data, cookie=session.read_text())
    if status != 200:
        raise SystemExit(f'{path}: HTTP {status} {text}')
    return text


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
    sign = sub.add_parser('sign-in')
    sign.add_argument('address')
    for name in ('ack', 'clear-ack', 'downtime', 'end-downtime', 'flap', 'rate', 'queue', 'probe',
                 'dead', 'dead-list', 'status', 'snapshot'):
        sub.add_parser(name)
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
            auth = 'Bearer ' + (lab / 'operator-token').read_text()
            status, _, text = post(f'{API}/deadLetter/list',
                                   {'filter': {'kind': 'raw', 'scopeId': SOURCE + '5'}, 'limit': 10}, auth)
            if status != 200:
                raise SystemExit(f'dead-letter list: HTTP {status} {text}')
            print(text)
        case 'sign-in':
            sign_in(lab, args.address)
        case 'status':
            print(signed_in(lab, 'icinga2Stream/status', {'sourceId': SOURCE + '2'}))
        case 'snapshot':
            print(signed_in(lab, 'alertConsole/snapshot', {}))


if __name__ == '__main__':
    main()
