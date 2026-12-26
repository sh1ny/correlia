"""Probe only the owned evaluation stack and its throwaway network peer."""

from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack, contextmanager
import base64
import hashlib
import hmac
import http.client
import json
from pathlib import Path
import re
import socket
import ssl
import subprocess
import sys
import threading
import time
import uuid

IMAGE = 'python:3.13-alpine@sha256:2dafa4c95926379dcc636436837cce19e084c7c42cf65f141e011529febca06e'
PORTS = (18080, 18081, 18082, 5432, 4222, 8222, 1025, 8025, 19093)
# Where the tests publish the site. Inside the containers nginx still listens on 443.
SITE = 8443
PRIVATE = (1025, 8025, 19093)
PUBLISHED = {('127.0.0.1', '18080', '18080/tcp'), ('127.0.0.1', '18082', '18082/tcp')}
LISTED, UNLISTED = '192.0.2.2', '192.0.2.3'
FILE = Path(__file__).resolve()


def run(*args, **options):
    return subprocess.run(args, text=True, timeout=180, check=True, stdout=subprocess.PIPE, **options).stdout.strip()


def closed(target):
    """Requires a refusal or silence. A completed handshake is a failure whatever answers it."""
    try:
        with socket.create_connection(target, timeout=5):
            raise AssertionError(f'Unexpected TCP connection to {target!r}')
    except TimeoutError:
        return 'silent'
    except ConnectionRefusedError:
        return 'refused'


def reach(address, port):
    with socket.create_connection((address, int(port)), timeout=30) as control:
        assert control.recv(1) == b'+', address


def serve(address):
    """Answers every connection to a new port of [address] and returns that port."""
    listener = socket.socket(socket.AF_INET6 if ':' in address else socket.AF_INET)
    listener.bind((address, 0))
    listener.listen()

    def answer():
        while True:
            with listener.accept()[0] as connection:
                connection.sendall(b'+')

    threading.Thread(target=answer, daemon=True).start()
    return str(listener.getsockname()[1])


def listen(address):
    print(serve(address), flush=True)
    sys.stdin.read()


def peer(controls, routed, hosts, https=''):
    """Runs in the peer: [controls] must answer before and after the closed listeners.

    [https] is `open` or `closed` when the stack has the site, which then may answer only on
    [hosts] and only while it is open.
    """
    controls, routed, hosts = (json.loads(value) for value in (controls, routed, hosts))
    for address in routed:
        assert re.search(r'\bvia 192\.0\.2\.1\b', run('ip', 'route', 'get', address)), address
    # 443 stays closed everywhere: it is nginx's own port, which container addresses must refuse.
    ports = (*PORTS, 443, SITE) if https else (*PORTS, 443)
    targets = [(address, port) for address in hosts + routed for port in ports
               if https != 'open' or port != SITE or address in routed]
    for control in controls:
        reach(*control)
    with ThreadPoolExecutor(len(targets)) as pool:
        results = list(pool.map(closed, targets))
    for control in controls:
        reach(*control)
    print(f'The peer reached no listener: {results.count("refused")} refused and '
          f'{results.count("silent")} silent of {len(targets)}. Its IPv4 and IPv6 controls answered.')


def sibling(*addresses):
    """Runs on the stack's own bridge, where the demo's inbox and sender stay private."""
    with socket.create_connection(('correlia', 18082), timeout=30):
        pass
    for address in addresses:
        for port in PRIVATE:
            try:
                socket.create_connection((address, port), timeout=30).close()
            except ConnectionRefusedError:
                continue
            raise AssertionError(f'A bridge client reached {address}:{port}')


def signed(request):
    """Signs what [request] claims to send, which can differ from its body."""
    moment, name = str(int(time.time())), request['headers'].get('Idempotency-Key')
    digest = hashlib.sha256(name.encode()).hexdigest() if name else '-'
    message = f'{moment}.{digest}.{request.get("signs", request["body"])}'.encode()
    key = base64.urlsafe_b64decode(request['key'] + '=')
    return {'X-Correlia-Timestamp': moment,
            'X-Correlia-Signature': 'sha256=' + hmac.new(key, message, hashlib.sha256).hexdigest()}


def dial(address, source='', port=443):
    """A verified TLS connection to the site at [address], from [source] if this host has several."""
    connection = http.client.HTTPSConnection('alerts.example.org', timeout=120)
    connection.sock = ssl.create_default_context(cafile='ca.pem').wrap_socket(
        socket.create_connection((address, int(port)), timeout=120, source_address=(source, 0) if source else None),
        server_hostname=connection.host)
    return connection


def send(address, together='', source='', port=443):
    """Makes the site requests from standard input and prints their replies in order."""
    requests = json.load(sys.stdin)
    workers = len(requests) if together else 1
    start = threading.Barrier(workers)

    def ask(request):
        connection = dial(address, source, port)
        headers = request['headers'] | (signed(request) if 'key' in request else {})
        start.wait()
        connection.request(request['method'], request['path'], request['body'].encode() or None, headers)
        reply = connection.getresponse()
        text = '' if reply.status == 101 else reply.read().decode()
        connection.close()
        return {'status': reply.status, 'body': text,
                'headers': {name.lower(): value for name, value in reply.getheaders()}}

    with ThreadPoolExecutor(workers) as pool:
        print(json.dumps(list(pool.map(ask, requests))))


def live(address, source, port):
    """Follows the live alerts of the session on standard input while its two alerts arrive."""
    session, hook = json.load(sys.stdin)
    stream = dial(address, source, port)
    stream.request('GET', '/v1/websocket', headers={
        'Connection': 'Upgrade', 'Upgrade': 'websocket', 'Sec-WebSocket-Version': '13',
        'Sec-WebSocket-Key': 'dGhlIHNhbXBsZSBub25jZQ=='})
    # http.client closes its own socket after a 101 reply, so the frames need this one.
    frames = stream.sock.makefile('rwb')
    assert stream.getresponse().status == 101
    opening = json.dumps({'type': 'omsc', 'data': {
        'en': 'alertConsole', 'm': 'wakeUps', 'cid': str(uuid.uuid4()), 'args': '{}', 'is': [],
        'auth': f'Bearer {session}'}}).encode()
    # A client must mask its frames. A mask of zeros leaves the text as it is.
    frames.write(b'\x81\xfe' + len(opening).to_bytes(2, 'big') + bytes(4) + opening)
    frames.flush()

    def message(kind):
        while True:
            head = frames.read(2)
            size = int.from_bytes(frames.read(2), 'big') if head[1] == 126 else head[1]
            text = frames.read(size)
            if head[0] == 0x81 and json.loads(text)['type'] == kind:
                return text

    assert b'"success"' in message('omsr')
    for alert in hook:
        connection = dial(address, source, port)
        connection.request('POST', alert['path'], alert['body'].encode(), alert['headers'])
        assert connection.getresponse().status == 202
        message('msm')
    print('A live update followed each alert.')


def stack(project):
    """The running services of [project] with what Docker publishes and where they are."""
    label = f'label=com.docker.compose.project={project}'
    containers = json.loads(run('docker', 'inspect', *run('docker', 'ps', '-q', '--filter', label).split()))
    services = {item['Config']['Labels']['com.docker.compose.service']: item for item in containers}
    bindings = [(binding['HostIp'], binding['HostPort'], port) for item in containers
                for port, bound in (item['NetworkSettings']['Ports'] or {}).items() for binding in bound or []]
    [network] = json.loads(run('docker', 'network', 'inspect',
                               *run('docker', 'network', 'ls', '-q', '--filter', label).split()))
    gateways = [config['Gateway'] for config in network['IPAM']['Config'] if 'Gateway' in config]
    addresses = [attached['IPAddress'] for item in containers
                 for attached in item['NetworkSettings']['Networks'].values() if attached['IPAddress']]
    return services, bindings, network, gateways, addresses


@contextmanager
def outside(project):
    """Adds another machine: a network namespace that reaches this host only over its own link."""
    namespace = project + '-veth'
    suffix = uuid.uuid4().hex[:8]
    host, guest = 'c6h' + suffix, 'c6g' + suffix

    def ip(*args):
        return run('sudo', 'ip', *args)

    with ExitStack() as cleanup:
        ip('netns', 'add', namespace)
        cleanup.callback(ip, 'netns', 'delete', namespace)
        ip('link', 'add', host, 'type', 'veth', 'peer', 'name', guest)
        cleanup.callback(ip, 'link', 'delete', host)
        ip('link', 'set', guest, 'netns', namespace)
        ip('addr', 'add', '192.0.2.1/29', 'dev', host)
        ip('-6', 'addr', 'add', 'fd63:36::1/64', 'dev', host, 'nodad')
        ip('link', 'set', host, 'up')
        for address in (LISTED, UNLISTED):
            ip('-n', namespace, 'addr', 'add', address + '/29', 'dev', guest)
        ip('-n', namespace, '-6', 'addr', 'add', 'fd63:36::2/64', 'dev', guest, 'nodad')
        ip('-n', namespace, 'link', 'set', guest, 'up')
        ip('-n', namespace, 'route', 'add', 'default', 'via', '192.0.2.1')
        yield (('sudo', 'ip', 'netns', 'exec', namespace, 'python3', str(FILE)), ['192.0.2.1', 'fd63:36::1'])


def remote(project, https):
    """Requires that another machine reaches only the site's port, and only while [https] is `open`."""
    assert project.startswith('correlia-m3c6-')
    _, bindings, _, gateways, addresses = stack(project)
    assert {port for _, port, _ in set(bindings) - PUBLISHED} == ({str(SITE)} if https == 'open' else set()), bindings
    with outside(project) as (inside, hosts):
        controls = [(address, serve(address)) for address in hosts]
        print(run(*inside, 'peer', json.dumps(controls), json.dumps(addresses), json.dumps(hosts + gateways), https))
        if https == 'open':
            requests, session, hook = json.load(sys.stdin)
            for source, statuses in ((LISTED, {200}), (UNLISTED, {403})):
                replies = json.loads(run(*inside, 'send', hosts[0], '', source, str(SITE), input=json.dumps(requests)))
                assert {reply['status'] for reply in replies} == statuses, (source, replies)
                print(f'{source} got {statuses} for {len(replies)} HTTPS requests.')
            print(run(*inside, 'live', hosts[0], LISTED, str(SITE), input=json.dumps([session, hook])))


def inspect(project):
    assert project.startswith('correlia-m3c6-')
    services, bindings, network, gateways, addresses = stack(project)
    assert set(services) == {'postgres', 'nats', 'correlia', 'mail', 'alertmanager'}, set(services)
    assert sorted(bindings) == sorted(PUBLISHED), bindings
    assert network['Driver'] == 'bridge' and not network['Internal'] and not network['Options'], network
    app = services['correlia']
    assert len(addresses) == 4, addresses

    def client(name, mode, *args):
        return run('docker', 'run', '--rm', '--name', f'{project}-{name}', '--network', mode,
                   '--mount', f'type=bind,source={FILE},target=/probe.py,readonly', IMAGE, 'python', '/probe.py', *args)

    client('sibling', network['Name'], 'sibling', *addresses)

    with outside(project) as (inside, hosts):
        controls = [(address, serve(address)) for address in hosts]
        print(run(*inside, 'peer', json.dumps(controls), json.dumps(addresses), json.dumps(hosts + gateways)))
        with subprocess.Popen([*inside, 'listen', '192.0.2.2'], text=True,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE) as listener:
            try:
                client('egress', f'container:{app["Id"]}', 'reach', '192.0.2.2', listener.stdout.readline().strip())
            finally:
                listener.stdin.close()
        print('Correlia reached the peer through the bridge.')


if __name__ == '__main__':
    {'inspect': inspect, 'peer': peer, 'sibling': sibling, 'listen': listen, 'reach': reach,
     'send': send, 'live': live, 'remote': remote}[sys.argv[1]](*sys.argv[2:])
