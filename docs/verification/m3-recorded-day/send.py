"""Replays the recording into an evaluation install.

    python3 send.py start  <run folder> --install <folder> [--stretch N]   in the background
    python3 send.py status <run folder>
    python3 send.py resume <run folder>                                     after a crash or restart

A time t in the recording becomes start + (t - origin) * N. That applies to the moment each request
is sent and to these body fields: Alertmanager startsAt and endsAt (except the empty value
0001-01-01T00:00:00Z), Icinga last_state_change and notification_time. No other byte changes.
Requests go out one at a time in recorded order. On 429 or 503 the sender waits for Retry-After and
repeats that request before the next one.
"""

import argparse
import datetime
import fcntl
import hashlib
import http.client
import json
import os
import re
import subprocess
import sys
import time
from decimal import Decimal
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOKENS = {'alertmanager': 'alertmanager.bearer', 'icinga2': 'icinga2.bearer'}
SECOND = 10**9
EPOCH = datetime.datetime(1970, 1, 1, tzinfo=datetime.UTC)


def load(folder=HERE / 'recording'):
    meta = json.loads((folder / 'recording-meta.json').read_text())
    raw = (folder / 'recording.jsonl').read_bytes()
    requests = [json.loads(line) for line in raw.splitlines()]
    requests.sort(key=lambda request: request['received_ns'])
    return meta, requests, hashlib.sha256(raw).hexdigest()


class Clock:
    """Moves recorded nanoseconds to replay nanoseconds. Origin and start are whole seconds."""

    def __init__(self, origin_ns, start_ns, stretch):
        self.origin, self.start, self.stretch = origin_ns // SECOND * SECOND, start_ns, stretch

    def move(self, nanoseconds):
        return self.start + (nanoseconds - self.origin) * self.stretch

    def rfc3339(self, text):
        if text == '0001-01-01T00:00:00Z':
            return text
        whole, _, fraction = text.removesuffix('Z').partition('.')
        parsed = datetime.datetime.fromisoformat(whole + '+00:00')
        seconds, rest = divmod(self.move(int((parsed - EPOCH).total_seconds()) * SECOND +
                                         int(fraction.ljust(9, '0'))), SECOND)
        fraction = f'{rest:09d}'.rstrip('0')
        moved = EPOCH + datetime.timedelta(seconds=seconds)
        return moved.strftime('%Y-%m-%dT%H:%M:%S') + (f'.{fraction}' if fraction else '') + 'Z'

    def unix(self, text):
        digits = len(text.partition('.')[2])
        return f'{Decimal(self.move(int(Decimal(text) * SECOND))) / SECOND:.{digits}f}'

    def body(self, text):
        text = re.sub(r'"(startsAt|endsAt)":"([^"]*)"',
                      lambda m: f'"{m[1]}":"{self.rfc3339(m[2])}"', text)
        return re.sub(r'"(last_state_change|notification_time)":"([^"]*)"',
                      lambda m: f'"{m[1]}":"{self.unix(m[2])}"', text)


def post(address, request, body, token):
    connection = http.client.HTTPConnection(*address, timeout=60)
    try:
        connection.request('POST', request['path'], body.encode(), {
            'Authorization': f'Bearer {token}', 'Content-Type': request['content_type'],
            'User-Agent': request['user_agent'] or 'recorded-day'})
        response = connection.getresponse()
        response.read()
        return response.status, response.getheader('Retry-After')
    except OSError as error:
        return type(error).__name__, None
    finally:
        connection.close()


def wait_until(due_ns):
    # Short steps, so a clock that jumps or a computer that slept is noticed at once.
    while (left := due_ns - time.time_ns()) > 0:
        time.sleep(min(left / SECOND, 0.5))


def run(folder):
    lock = (folder / 'lock').open('w')
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        raise SystemExit('This run already has a sender.') from None
    plan = json.loads((folder / 'run.json').read_text())
    meta, requests, digest = load()
    assert digest == plan['recording_sha256'], 'the recording changed since this run began'
    clock = Clock(meta['origin_ns'], plan['start_ns'], plan['stretch'])
    secrets = Path(plan['install']) / '.private'
    tokens = {kind: (secrets / name).read_text().strip() for kind, name in TOKENS.items()}
    log = folder / 'sent.jsonl'
    done = len(log.read_text().splitlines()) if log.exists() else 0
    (folder / 'pid').write_text(str(os.getpid()))
    print(f'sending from request {done + 1} of {len(requests)}', flush=True)
    with log.open('a') as out:
        for index, request in enumerate(requests[done:], done):
            due = clock.move(request['received_ns'])
            wait_until(due)
            body, token = clock.body(request['body']), tokens[request['path'].split('/')[2]]
            refused = []
            while True:
                first = time.time_ns()
                status, after = post(tuple(plan['address']), request, body, token)
                if status in (200, 202):
                    break
                refused.append([status, after])
                if len(refused) == 1 or len(refused) % 60 == 0:
                    print(f'request {index + 1}: {status}, Retry-After {after}', flush=True)
                if isinstance(status, int) and status not in (429, 503):
                    raise SystemExit(f'request {index + 1} refused with {status}')
                time.sleep(float(after) if after else 5)
            out.write(json.dumps({
                'request': index + 1, 'due_ns': due, 'sent_ns': first,
                'answer_ms': round((time.time_ns() - first) / 1e6, 1), 'status': status,
                'refused': refused, 'body_sha256': hashlib.sha256(body.encode()).hexdigest()}) + '\n')
            out.flush()
            os.fsync(out.fileno())
    print('all sent', flush=True)


def background(folder):
    """Detaches from the terminal: own session, no terminal input or output."""
    with (folder / 'sender.log').open('a') as log:
        child = subprocess.Popen([sys.executable, __file__, 'run', str(folder)], stdout=log,
                                 stderr=log, stdin=subprocess.DEVNULL, start_new_session=True)
    time.sleep(1)
    print('sender running, pid', child.pid) if child.poll() is None else \
        sys.exit((folder / 'sender.log').read_text())


def status(folder):
    plan = json.loads((folder / 'run.json').read_text())
    meta, requests, _ = load()
    clock = Clock(meta['origin_ns'], plan['start_ns'], plan['stretch'])
    log = folder / 'sent.jsonl'
    sent = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
    lags = [(row['sent_ns'] - row['due_ns']) / SECOND for row in sent]
    end = plan['start_ns'] + int(meta['to_minutes'] * 60 / meta['speed']) * SECOND * plan['stretch']
    when = lambda ns: datetime.datetime.fromtimestamp(ns / SECOND).strftime('%Y-%m-%d %H:%M:%S')
    print(f'{len(sent)} of {len(requests)} sent, day began {when(plan["start_ns"])}, ends {when(end)}')
    if len(sent) < len(requests):
        print('next request due', when(clock.move(requests[len(sent)]['received_ns'])))
    if sent:
        print(f'longest delay {max(lags):.2f} s, refused answers',
              sum(len(row['refused']) for row in sent))
    try:
        os.kill(int((folder / 'pid').read_text()), 0)
        print('sender is running')
    except (OSError, ValueError):
        print('sender is not running')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('command', choices=['start', 'resume', 'run', 'status'])
    parser.add_argument('folder', type=Path)
    parser.add_argument('--install', type=Path)
    parser.add_argument('--stretch', type=int, default=1)
    parser.add_argument('--at', help='local time of 00:00 of the day, such as "2026-12-18 00:00"')
    parser.add_argument('--address', default='127.0.0.1:18082')
    options = parser.parse_args()
    folder = options.folder.resolve()
    if options.command == 'start':
        begin = int(datetime.datetime.fromisoformat(options.at).timestamp()) if options.at \
            else time.time_ns() // SECOND + 5
        if begin * SECOND < time.time_ns():
            parser.error('--at is in the past')
        folder.mkdir(parents=True)  # Fails if this run exists: use resume.
        host, port = options.address.rsplit(':', 1)
        (folder / 'run.json').write_text(json.dumps({
            'start_ns': begin * SECOND, 'stretch': options.stretch,
            'install': str(options.install.resolve()), 'address': [host, int(port)],
            'recording_sha256': load()[2]}, indent=2) + '\n')
    if options.command in ('start', 'resume'):
        background(folder)
    elif options.command == 'run':
        run(folder)
    else:
        status(folder)


if __name__ == '__main__':
    main()
