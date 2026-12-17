"""Runs the simulated day and records every webhook request it causes.

It plays the machines (metrics for Prometheus, check results for Icinga 2) and stands in for
Correlia's ingress. The bearer token is checked for presence and never written down.
"""

import base64
import http.server
import json
import ssl
import sys
import threading
import time
import urllib.parse
import urllib.request
from pathlib import Path

import day

OUT, STATE = Path('/out/recording.jsonl'), Path('/state')
PASSWORD = Path('/run/lab/api-password').read_text()
first, last = (day.minutes(text) for text in (sys.argv[1:] or ['00:00', '24:00']))
origin = None  # Wall-clock nanoseconds of day time 00:00. None until the lab is ready.
lock = threading.Lock()
recorded = 0


def now_minutes():
    return -1 if origin is None else (time.time_ns() - origin) / 60e9 * day.SPEED


def active(fault, at):
    return day.minutes(fault['at']) <= at < day.minutes(fault['until'])


def metrics():
    at, lines, series = now_minutes(), [], {}
    for fault in day.FAULTS:
        if 'alert' in fault:
            key = fault['alert'], tuple(sorted(fault['labels'].items()))
            series[key] = series.get(key, False) or active(fault, at)
    for (alert, labels), broken in series.items():
        metric, limit, *_ = day.ALERTS[alert]
        text = ','.join(f'{key}="{value}"' for key, value in labels)
        lines.append(f'{metric}{{{text}}} {limit + 5 if broken else 0}')
    return '\n'.join(lines) + '\n'


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *_):
        pass

    def reply(self, status, body=b''):
        self.send_response(status)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self.reply(200, metrics().encode())

    def do_POST(self):
        global recorded
        received = time.time_ns()
        body = self.rfile.read(int(self.headers['Content-Length'])).decode()
        if not self.headers.get('Authorization', '').startswith('Bearer '):
            return self.reply(401)
        with lock:
            if origin is not None and first <= now_minutes() < last:
                with OUT.open('a') as out:
                    out.write(json.dumps({
                        'received_ns': received, 'path': self.path,
                        'content_type': self.headers['Content-Type'],
                        'user_agent': self.headers.get('User-Agent'), 'body': body}) + '\n')
                recorded += 1
        self.reply(202)


def icinga(path, data=None, method='POST'):
    request = urllib.request.Request(
        f'https://127.0.0.1:5665/v1/{path}', json.dumps(data).encode() if data else None,
        {'Accept': 'application/json', 'Content-Type': 'application/json', 'Authorization':
         'Basic ' + base64.b64encode(f'lab:{PASSWORD}'.encode()).decode()}, method=method)
    # Loopback inside the lab's own network namespace.
    context = ssl._create_unverified_context()
    with urllib.request.urlopen(request, context=context, timeout=10) as response:
        return json.load(response)


def ready():
    try:
        for url in ('http://127.0.0.1:9090/-/ready', 'http://127.0.0.1:9093/-/ready'):
            urllib.request.urlopen(url, timeout=2).close()
        with urllib.request.urlopen('http://127.0.0.1:9090/api/v1/rules', timeout=2) as response:
            rules = json.load(response)['data']['groups'][0]['rules']
        objects = icinga('objects/hosts', method='GET')['results'] + \
            icinga('objects/services', method='GET')['results']
        return (all(rule['health'] == 'ok' and rule['state'] == 'inactive' for rule in rules) and
                len(objects) == len(day.HOSTS) + len(day.SERVICES) and
                all(item['attrs']['last_check_result'] and item['attrs']['state'] == 0
                    for item in objects))
    except OSError:
        return False


def write_state(at, written):
    wanted = {(host, None): (0, 'PING OK - Packet loss = 0%') for host in day.HOSTS}
    wanted |= {(host, service): (0, f'{service.upper()} OK') for host, service in day.SERVICES}
    for fault in day.FAULTS:
        if 'host' in fault and active(fault, at):
            wanted[fault['host'], fault['service']] = fault['status'], fault['output']
    for key, (status, output) in wanted.items():
        if written.get(key) != (status, output):
            target = STATE / f'{key[0]}!{key[1] or ""}'
            scratch = target.with_suffix('.new')
            scratch.write_text(f'{status}\n{output}\n')
            scratch.chmod(0o644)
            scratch.replace(target)
            written[key] = status, output


def run_action(item):
    data = dict(item['data'], type='Service', filter='host.name == h && service.name == s',
                filter_vars={'h': item['host'], 's': item['service']})
    if 'start' in data:
        for old, new in (('start', 'start_time'), ('end', 'end_time')):
            data[new] = origin / 1e9 + day.minutes(data.pop(old)) * 60 / day.SPEED
    result = icinga(f'actions/{item["action"]}', data)
    print(item['action'], [row['code'] for row in result['results']], flush=True)


def main():
    global origin
    if OUT.exists():
        raise SystemExit('recording.jsonl already exists')
    written = {}
    write_state(-1, written)
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 18082), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    while not ready():
        time.sleep(1)
    origin = time.time_ns() - int(first * 60e9 / day.SPEED)
    print('day starts, origin_ns', origin, flush=True)
    actions = [item for item in day.ACTIONS if first <= day.minutes(item['at']) < last]
    while (at := now_minutes()) < last:
        write_state(at, written)
        while actions and day.minutes(actions[0]['at']) <= at:
            run_action(actions.pop(0))
        time.sleep(0.1)
    with lock:
        Path('/out/recording-meta.json').write_text(json.dumps({
            'origin_ns': origin, 'speed': day.SPEED, 'from_minutes': first, 'to_minutes': last,
            'requests': recorded}, indent=2) + '\n')
    print('day ends, requests', recorded, flush=True)


main()
