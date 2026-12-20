"""Probe only the owned evaluation stack and its throwaway network peer."""

from contextlib import ExitStack
import errno
import json
from pathlib import Path
import socket
import subprocess
import sys
import threading
import uuid

IMAGE = 'python:3.13-alpine@sha256:8451adc2cf05f2fb0c76ef80e3a9f9b6866b1d20137f6d39e9dc955c41cb7f56'
# The console API, relay and web ports, the database, the broker, and the
# mail catcher's inbox and SMTP ports.
PORTS = (18080, 18081, 18082, 5432, 4222, 18025, 1025)
FILE = Path(__file__).resolve()


def run(*args, cwd=None):
    return subprocess.check_output(args, cwd=cwd, text=True, timeout=180).strip()


def refused(address, *errnos):
    try:
        with socket.create_connection(address, timeout=30):
            raise AssertionError(f'Unexpected TCP connection to {address!r}')
    except OSError as error:
        assert error.errno in errnos, (address, error)


def peer(*endpoints):
    for address, port in zip(endpoints[::2], endpoints[1::2], strict=True):
        with socket.create_connection((address, int(port)), timeout=30) as control:
            assert control.recv(1) == b'+', address
        for listener in PORTS:
            refused((address, listener), errno.ECONNREFUSED)
        print(f'{address} reached its positive control and refused all {len(PORTS)} listener probes')


def private(*endpoints):
    assert [name for _, name in socket.if_nameindex()] == ['lo']
    ports = set()
    for protocol in ('tcp', 'tcp6'):
        for entry in Path(f'/proc/net/{protocol}').read_text().splitlines()[1:]:
            _, address, _, state, *_ = entry.split()
            if state == '0A':
                ports.add(int(address.rsplit(':', 1)[1], 16))
    assert set(PORTS) - {18081} <= ports and 18081 not in ports, ports
    for port in (5432, 4222, 18025, 1025):
        with socket.create_connection(('127.0.0.1', port), timeout=30):
            pass
    for address, port in zip(endpoints[::2], endpoints[1::2], strict=True):
        refused((address, int(port)), errno.ENETUNREACH, errno.EHOSTUNREACH)
    try:
        socket.getaddrinfo('example.com.', 443)
    except socket.gaierror as err:
        assert err.errno == socket.EAI_AGAIN, err
    else:
        raise AssertionError('The private namespace resolved an external DNS name')
    print(f'Only loopback is configured. Live private TCP ports: {sorted(ports)}. No external IPv4, IPv6 or DNS path.')


def controls(addresses, stack):
    endpoints = []

    def control(server):
        with server.accept()[0] as connection:
            connection.sendall(b'+')

    for address in addresses:
        family = socket.AF_INET6 if ':' in address else socket.AF_INET
        listener = stack.enter_context(socket.socket(family))
        listener.bind((address, 0))
        listener.listen(1)
        threading.Thread(target=control, args=(listener,), daemon=True).start()
        endpoints.extend([address, str(listener.getsockname()[1])])
    return endpoints


def separate_namespace(project):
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
        endpoints = controls(['192.0.2.1', 'fd63:36::1'], stack)
        print(ip('netns', 'exec', namespace, 'python3', str(FILE), 'peer', *endpoints))


def inspect(directory, project):
    assert project.startswith('correlia-m3c6-')
    compose = ('docker', 'compose', '-p', project)
    def service(name):
        identity = run(*compose, 'ps', '-q', name, cwd=directory)
        return json.loads(run('docker', 'inspect', identity))[0]

    owner = service('postgres')
    app = service('correlia')
    assert owner['HostConfig']['NetworkMode'] == 'none'
    assert set(owner['NetworkSettings']['Networks']) == {'none'}
    for name in ('nats', 'correlia', 'inside-relay', 'mailpit'):
        item = service(name)
        assert item['HostConfig']['NetworkMode'] == f'container:{owner["Id"]}', name
        assert not item['NetworkSettings']['Networks'], name
    assert service('host-relay')['HostConfig']['NetworkMode'] == 'host'
    for item in (owner, app, service('nats'), service('inside-relay'), service('mailpit'), service('host-relay')):
        assert not item['HostConfig']['PortBindings'], item['Name']
        for network in item['NetworkSettings']['Networks'].values():
            assert not network['IPAddress'] and not network['GlobalIPv6Address'], item['Name']

    network = project + '-peer'
    client = project + '-wire-probe'
    with ExitStack() as stack:
        run('docker', 'network', 'create', '--ipv6', network)
        stack.callback(run, 'docker', 'network', 'rm', network)
        peer_config = json.loads(run('docker', 'network', 'inspect', network))[0]
        addresses = [config['Gateway'] for config in peer_config['IPAM']['Config']]
        assert len(addresses) == 2 and sum(':' in addr for addr in addresses) == 1, addresses
        endpoints = controls(addresses, stack)
        for name, mode, action in [(client, network, 'peer'), (client + '-private', f'container:{app["Id"]}', 'private')]:
            print(run('docker', 'run', '--rm', '--name', name, '--network', mode,
                      '--mount', f'type=bind,source={FILE},target=/probe.py,readonly',
                      IMAGE, 'python', '/probe.py', action, *endpoints))
    separate_namespace(project)


if __name__ == '__main__':
    {'inspect': inspect, 'peer': peer, 'private': private}[sys.argv[1]](*sys.argv[2:])
