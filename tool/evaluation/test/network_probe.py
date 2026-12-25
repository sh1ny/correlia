"""Probe only the owned evaluation stack and its throwaway network peer."""

from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
import json
from pathlib import Path
import re
import socket
import subprocess
import sys
import threading
import uuid

IMAGE = 'python:3.13-alpine@sha256:2dafa4c95926379dcc636436837cce19e084c7c42cf65f141e011529febca06e'
PORTS = (18080, 18081, 18082, 5432, 4222, 8222, 1025, 8025, 19093)
PRIVATE = (1025, 8025, 19093)
PUBLISHED = {('127.0.0.1', '18080', '18080/tcp'), ('127.0.0.1', '18082', '18082/tcp')}
FILE = Path(__file__).resolve()


def run(*args):
    return subprocess.check_output(args, text=True, timeout=180).strip()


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


def peer(controls, routed, hosts):
    """Runs in the peer: [controls] must answer before and after the closed listeners."""
    controls, routed, hosts = (json.loads(value) for value in (controls, routed, hosts))
    for address in routed:
        assert re.search(r'\bvia 192\.0\.2\.1\b', run('ip', 'route', 'get', address)), address
    targets = [(address, port) for address in hosts + routed for port in PORTS]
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


def inspect(project):
    assert project.startswith('correlia-m3c6-')
    label = f'label=com.docker.compose.project={project}'
    containers = json.loads(run('docker', 'inspect', *run('docker', 'ps', '-q', '--filter', label).split()))
    services = {item['Config']['Labels']['com.docker.compose.service']: item for item in containers}
    assert set(services) == {'postgres', 'nats', 'correlia', 'mail', 'alertmanager'}, set(services)
    bindings = [(binding['HostIp'], binding['HostPort'], port) for item in containers
                for port, bound in (item['NetworkSettings']['Ports'] or {}).items() for binding in bound or []]
    assert sorted(bindings) == sorted(PUBLISHED), bindings

    [network] = json.loads(run('docker', 'network', 'inspect',
                               *run('docker', 'network', 'ls', '-q', '--filter', label).split()))
    assert network['Driver'] == 'bridge' and not network['Internal'] and not network['Options'], network
    gateways = [config['Gateway'] for config in network['IPAM']['Config']]
    app = services['correlia']
    addresses = [attached['IPAddress'] for item in containers
                 for attached in item['NetworkSettings']['Networks'].values() if attached['IPAddress']]
    assert len(addresses) == 4, addresses

    def client(name, mode, *args):
        return run('docker', 'run', '--rm', '--name', f'{project}-{name}', '--network', mode,
                   '--mount', f'type=bind,source={FILE},target=/probe.py,readonly', IMAGE, 'python', '/probe.py', *args)

    client('sibling', network['Name'], 'sibling', *addresses)

    namespace = project + '-veth'
    suffix = uuid.uuid4().hex[:8]
    host, guest = 'c6h' + suffix, 'c6g' + suffix

    def ip(*args):
        return run('sudo', 'ip', *args)

    with ExitStack() as stack:
        ip('netns', 'add', namespace)
        stack.callback(ip, 'netns', 'delete', namespace)
        ip('link', 'add', host, 'type', 'veth', 'peer', 'name', guest)
        stack.callback(ip, 'link', 'delete', host)
        ip('link', 'set', guest, 'netns', namespace)
        ip('addr', 'add', '192.0.2.1/30', 'dev', host)
        ip('-6', 'addr', 'add', 'fd63:36::1/64', 'dev', host, 'nodad')
        ip('link', 'set', host, 'up')
        ip('-n', namespace, 'addr', 'add', '192.0.2.2/30', 'dev', guest)
        ip('-n', namespace, '-6', 'addr', 'add', 'fd63:36::2/64', 'dev', guest, 'nodad')
        ip('-n', namespace, 'link', 'set', guest, 'up')
        ip('-n', namespace, 'route', 'add', 'default', 'via', '192.0.2.1')
        hosts = ['192.0.2.1', 'fd63:36::1']
        controls = [(address, serve(address)) for address in hosts]
        inside = ('sudo', 'ip', 'netns', 'exec', namespace, 'python3', str(FILE))
        print(run(*inside, 'peer', json.dumps(controls), json.dumps(addresses), json.dumps(hosts + gateways)))
        with subprocess.Popen([*inside, 'listen', '192.0.2.2'], text=True,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE) as listener:
            try:
                client('egress', f'container:{app["Id"]}', 'reach', '192.0.2.2', listener.stdout.readline().strip())
            finally:
                listener.stdin.close()
        print('Correlia reached the peer through the bridge.')


if __name__ == '__main__':
    {'inspect': inspect, 'peer': peer, 'sibling': sibling, 'listen': listen, 'reach': reach}[sys.argv[1]](*sys.argv[2:])
