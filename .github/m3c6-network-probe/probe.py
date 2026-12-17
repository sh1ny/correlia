import errno
import json
from pathlib import Path
import signal
import socket
import subprocess
import sys
import threading
import uuid
from contextlib import ExitStack

IMAGE = 'python:3.13-alpine@sha256:8451adc2cf05f2fb0c76ef80e3a9f9b6866b1d20137f6d39e9dc955c41cb7f56'
PORTS = (18080, 18082)
SERVICES = ('owner', 'broker', 'init', 'app', 'inside', 'outside')
ROOT = Path(__file__).resolve().parent
SOCKETS = Path('/sockets')
LOOPBACK = b'127.0.0.1\n'


def unix_name(port):
    return str(SOCKETS / f'{port}.sock')


def listener(address):
    family = (socket.AF_UNIX if isinstance(address, str) else
              socket.AF_INET6 if ':' in address[0] else socket.AF_INET)
    server = socket.socket(family)
    if family != socket.AF_UNIX:
        server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    if family == socket.AF_INET6:
        server.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1)
    server.bind(address)
    server.listen()
    return server


def forward(source, destination):
    try:
        while data := source.recv(65536):
            destination.sendall(data)
        destination.shutdown(socket.SHUT_WR)
    except (BrokenPipeError, ConnectionResetError):
        pass


def serve(addresses, upstreams=()):
    def respond(client, peer, upstream):
        with client:
            if upstream is None:
                client.sendall(peer[0].encode() + b'\n')
                return
            with connect(upstream) as target:
                outbound = threading.Thread(target=forward, args=(client, target), daemon=True)
                outbound.start()
                forward(target, client)
                outbound.join()

    def accept(server, upstream):
        while True:
            client, peer = server.accept()
            threading.Thread(target=respond, args=(client, peer, upstream), daemon=True).start()

    with ExitStack() as stack:
        servers = [stack.enter_context(listener(address)) for address in addresses]
        for server, upstream in zip(servers, upstreams or [None] * len(servers), strict=True):
            threading.Thread(target=accept, args=(server, upstream), daemon=True).start()
        print('listening', flush=True)
        signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
        signal.pause()


def connect(address):
    if isinstance(address, str):
        client = socket.socket(socket.AF_UNIX)
        client.settimeout(30)
        client.connect(address)
        return client
    return socket.create_connection(address, timeout=30)


def read_peer(address):
    with connect(address) as client, client.makefile('rb') as reply:
        client.shutdown(socket.SHUT_WR)
        return reply.readline()


def healthy(addresses):
    for address in addresses:
        assert read_peer(address) == LOOPBACK, address


def denied(address, *errors):
    try:
        with connect(address):
            raise AssertionError(f'connected to {address!r}')
    except OSError as error:
        assert error.errno in errors, (address, error)


def peer_check(*args):
    for host, control in zip(args[::2], args[1::2], strict=True):
        with connect((host, int(control))) as client:
            assert client.recv(1) == b'+', host
        for port in (*PORTS, 15432, 14222):
            denied((host, port), errno.ECONNREFUSED)
        print(f'separate peer reached its control on {host} and got TCP refusal on all fixture ports')


def private_check(*gateways):
    assert [name for _, name in socket.if_nameindex()] == ['lo']
    healthy([('127.0.0.1', port) for port in (*PORTS, 15432, 14222)])
    for gateway in gateways:
        denied((gateway, PORTS[0]), errno.ENETUNREACH, errno.EHOSTUNREACH)
    print('private namespace has only lo, no route to peer gateways, and can dial all private dependencies')


def check(engine, compose_version):
    def docker(*args):
        return subprocess.check_output(['docker', *args], text=True, timeout=240).strip()

    actual = (docker('version', '--format', '{{.Server.Version}}'),
              docker('compose', 'version', '--short').removeprefix('v'))
    assert actual == (engine, compose_version), actual
    print(f'Engine {actual[0]}, Compose {actual[1]}', flush=True)
    project = f'correlia-m3c6-probe-{uuid.uuid4().hex[:12]}'
    network = f'{project}-peer'
    def compose(*args):
        return docker('compose', '-p', project, '-f', str(ROOT / 'compose.yaml'), *args)

    def inspect(*args):
        return json.loads(docker('inspect', *args))

    def inventory():
        ids = [compose('ps', '-a', '-q', service) for service in SERVICES]
        return dict(zip(SERVICES, inspect(*ids), strict=True))

    def up():
        compose('up', '--wait', '--wait-timeout', '155')
        items = inventory()
        owner = items['owner']['Id']
        assert items['owner']['HostConfig']['NetworkMode'] == 'none'
        assert set(items['owner']['NetworkSettings']['Networks']) == {'none'}
        assert items['outside']['HostConfig']['NetworkMode'] == 'host'
        for service in ('broker', 'init', 'app', 'inside'):
            assert items[service]['HostConfig']['NetworkMode'] == f'container:{owner}', service
            assert not items[service]['NetworkSettings']['Networks'], service
        for name, item in items.items():
            assert not item['HostConfig']['PortBindings'], name
            assert not any((item['NetworkSettings']['Ports'] or {}).values()), name
            for attached in item['NetworkSettings']['Networks'].values():
                assert not attached['IPAddress'] and not attached['GlobalIPv6Address'], name
        assert items['owner']['State']['Health']['Status'] == 'healthy'
        assert items['broker']['State']['Health']['Status'] == 'healthy'
        assert items['init']['State']['ExitCode'] == 0
        assert items['init']['State']['FinishedAt'] <= items['app']['State']['StartedAt']
        healthy([('127.0.0.1', port) for port in PORTS])
        print(f'Compose completed init before app start; both host ports {PORTS} returned real peer 127.0.0.1', flush=True)

    def stop():
        compose('stop', '-t', '12')
        items = inventory()
        for first, later in [('outside', 'inside'), ('inside', 'app'), ('app', 'broker'), ('broker', 'owner')]:
            assert items[first]['State']['FinishedAt'] <= items[later]['State']['FinishedAt'], (first, later)
        for name, item in items.items():
            assert not item['State']['Running'] and item['State']['ExitCode'] == 0, name
        print('Compose stopped all fixture services cleanly in reverse dependency order')

    with ExitStack() as stack:
        stack.callback(compose, 'down', '-v', '-t', '12')
        up()
        docker('network', 'create', '--ipv6', network)
        stack.callback(docker, 'network', 'rm', network)
        gateways = [item['Gateway'] for item in inspect(network)[0]['IPAM']['Config']]
        assert len(gateways) == 2 and sum(':' in host for host in gateways) == 1, gateways
        controls = [stack.enter_context(listener((host, 0))) for host in gateways]
        def control(server):
            with server.accept()[0] as client:
                client.sendall(b'+')
        for server in controls:
            threading.Thread(target=control, args=(server,), daemon=True).start()
        args = [str(x) for server in controls for x in server.getsockname()[:2]]
        print(docker('run', '--rm', '--name', f'{project}-peer-client', '--network', network,
                     '-v', f'{ROOT / "probe.py"}:/probe.py:ro', IMAGE, 'python', '/probe.py', 'peer', *args))
        print(compose('exec', '-T', 'app', 'python', '/probe.py', 'private', *gateways))
        stop()
        compose('down', '-v', '-t', '12')
        up()
        stop()
        print('recreated stack passed process ordering and both loopback probes')


def main(mode, *args):
    ports = [int(arg) for arg in args] if mode in ('serve', 'healthy', 'healthy-unix') else PORTS
    local = [('127.0.0.1', port) for port in ports]
    if mode == 'serve':
        serve(local)
    elif mode == 'healthy':
        healthy(local)
    elif mode == 'healthy-unix':
        healthy([unix_name(port) for port in ports])
    elif mode == 'initialize':
        healthy([('127.0.0.1', 15432), ('127.0.0.1', 14222)])
        (SOCKETS / 'initialized').touch()
    elif mode == 'app':
        assert (SOCKETS / 'initialized').is_file()
        serve([('0.0.0.0', port) for port in ports])
    elif mode == 'inside':
        serve([unix_name(port) for port in ports], local)
    elif mode == 'outside':
        serve(local, [unix_name(port) for port in ports])
    elif mode == 'peer':
        peer_check(*args)
    elif mode == 'private':
        private_check(*args)
    elif mode == 'check':
        check(*args)
    else:
        raise ValueError(mode)


if __name__ == '__main__':
    main(*sys.argv[1:])
