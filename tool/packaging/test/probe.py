"""Talks to a test stack from a container on one of its networks.

  probe.py http             sends the JSON request from standard input
  probe.py delivery <name>  waits for the retained event and incident of one alert
"""

import json
import re
import socket
import sys
import urllib.error
import urllib.request

STREAM = 'CORRELIA_EVENTS'


def http(request):
    """Returns the status, type and body of one local request."""
    headers = dict(request.get('headers', {}))
    body = request.get('body')
    if body is not None:
        headers['Content-Type'] = 'application/json'
        body = json.dumps(body).encode()
    try:
        response = urllib.request.urlopen(urllib.request.Request(request['url'], body, headers))
    except urllib.error.HTTPError as error:
        response = error
    with response:
        return {'status': response.status, 'type': response.headers.get('Content-Type'),
                'body': response.read().decode()}


def find_delivery(messages, alertname):
    """Returns the event of [alertname] and the record that this event crossed its incident's threshold.

    Reads (subject, message) pairs until it has both. Ignores every other record.
    """
    event, incidents = None, []
    for subject, message in messages:
        data = message.get('data', {})
        if subject.startswith('correlia.v1.ev.') and data.get('labels', {}).get('alertname') == alertname:
            event = message
        elif subject.startswith('correlia.v1.incident.') and data.get('change_kind') == 'threshold_crossed':
            incidents.append(message)
        for incident in incidents:
            if event and incident['data']['cause_event_id'] == event['id']:
                return {'event': event, 'incident': incident}
    raise EOFError('the stream ended without the event and incident of this alert')


def newest_code(messages, text, expected):
    """Returns the code of the newest mail when the mailbox holds [expected] mails."""
    found = re.search(r'code is ([0-9]{6})\.', text)
    if messages.get('total') != expected or not found:
        raise ValueError('the mailbox does not hold the expected sign-in mail')
    return found[1]


def retained_messages():
    """Yields every retained message in order, then waits for new ones."""
    with socket.create_connection(('127.0.0.1', 4222)) as connection, connection.makefile('rb') as lines:
        consumer = json.dumps({'stream_name': STREAM, 'config': {
            'deliver_subject': '_INBOX.delivery', 'deliver_policy': 'all', 'ack_policy': 'none',
            'replay_policy': 'instant'}}).encode()
        connection.sendall(
            b'CONNECT {"verbose":false,"pedantic":false,"headers":false}\r\n'
            b'SUB _INBOX.created 1\r\nSUB _INBOX.delivery 2\r\n'
            + f'PUB $JS.API.CONSUMER.CREATE.{STREAM} _INBOX.created {len(consumer)}\r\n'.encode() + consumer + b'\r\n')
        while line := lines.readline():
            if line == b'PING\r\n':
                connection.sendall(b'PONG\r\n')
            elif line.startswith(b'-ERR'):
                raise RuntimeError('the broker rejected the request')
            elif line.startswith(b'MSG '):
                fields = line.decode().split()
                data = json.loads(lines.read(int(fields[-1]) + 2))
                if fields[2] == '2':
                    yield fields[1], data
                elif 'error' in data:
                    raise RuntimeError('the broker did not create the consumer')


if __name__ == '__main__':
    if sys.argv[1] == 'http':
        print(json.dumps(http(json.load(sys.stdin))))
    else:
        print(json.dumps(find_delivery(retained_messages(), sys.argv[2])))
