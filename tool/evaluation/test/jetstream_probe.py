"""Read the test-owned JetStream stream through its private loopback namespace."""

import base64
import hashlib
import json
import socket
import sys

STREAM = 'CORRELIA_EVENTS'


def main():
    with socket.create_connection(('127.0.0.1', 4222), timeout=30) as conn, conn.makefile('rb') as lines:
        assert lines.readline().startswith(b'INFO ')
        conn.sendall(b'CONNECT {"verbose":false,"pedantic":false,"headers":false}\r\nSUB _INBOX.fixture 1\r\n')

        def request(subject, data):
            value = json.dumps(data).encode()
            conn.sendall(f'PUB {subject} _INBOX.fixture {len(value)}\r\n'.encode() + value + b'\r\n')
            while line := lines.readline():
                if line == b'PING\r\n':
                    conn.sendall(b'PONG\r\n')
                elif line.startswith(b'MSG _INBOX.fixture 1 '):
                    count = int(line.rsplit(maxsplit=1)[-1])
                    result = json.loads(lines.read(count))
                    assert lines.read(2) == b'\r\n'
                    assert 'error' not in result, result.get('error')
                    return result
                elif line.startswith(b'-ERR'):
                    raise RuntimeError('Test-owned broker rejected its fixture request')
            raise RuntimeError('Test-owned broker closed its fixture connection')

        info = request(f'$JS.API.STREAM.INFO.{STREAM}', {})
        if sys.argv[1] == '--max-message-size':
            configuration = info['config']
            configuration['max_msg_size'] = int(sys.argv[2])
            updated = request(f'$JS.API.STREAM.UPDATE.{STREAM}', configuration)
            assert updated['config']['max_msg_size'] == int(sys.argv[2])
            return
        if sys.argv[1] == '--replace-subject':
            configuration = info['config']
            configuration['subjects'] = [sys.argv[2]]
            updated = request(f'$JS.API.STREAM.UPDATE.{STREAM}', configuration)
            assert updated['config']['subjects'] == [sys.argv[2]]
            return
        if sys.argv[1] == '--inspect':
            print(json.dumps(info['config']))
            return
        state = info['state']
        if sys.argv[1] == '--digests':
            print(json.dumps([
                hashlib.sha256(base64.b64decode(
                    request(f'$JS.API.STREAM.MSG.GET.{STREAM}', {'seq': seq})['message']['data'])).hexdigest()
                for seq in range(state['first_seq'], state['last_seq'] + 1)
            ]))
            return
        wanted = set(sys.argv[2:]) if sys.argv[1] == '--message-ids' else None
        found = []
        for seq in range(state['first_seq'], state['last_seq'] + 1):
            message = request(f'$JS.API.STREAM.MSG.GET.{STREAM}', {'seq': seq})['message']
            data = base64.b64decode(message['data'])
            if wanted is not None:
                identity = json.loads(data)['id']
                if identity in wanted:
                    found.append(identity)
            elif sys.argv[1].encode() in data:
                print(f'{message["seq"]} {message["subject"]}')
                return
        if wanted is not None:
            print(json.dumps(found))
            return
        raise AssertionError('No retained message contained the fixture alert or incident')


if __name__ == '__main__':
    main()
