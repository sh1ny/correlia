"""Checks a locally built Correlia image.

Usage: check.py <image>

Reads the final files from a stopped container and every saved layer. Exits 1 with
the reason when something is wrong. A reason names files, CPUs and kinds of input.
It never repeats file contents or checksums.
"""

import collections
import gzip
import hashlib
import json
from pathlib import Path
import platform
import struct
import subprocess
import sys
import tarfile

MACHINES = {'amd64': 62, 'arm64': 183}
HOST = {'x86_64': 'amd64', 'aarch64': 'arm64'}[platform.machine()]
# Tests plant files with this text wherever a source folder can hold private data.
CANARY = b'correlia-private-canary'
PLUGIN = 'output-nats'
ROOT = 'opt/correlia'
PASSWORDS = 'config/passwords.yaml'
RUNTIME_USER = 10001
LOCKFILE = '_correlia-plugins.lock.json'
# The installer keeps this empty file to stop two installs from running at once.
INSTALL_LOCK = '.correlia-plugins.lock'
SOURCE = Path(__file__).resolve().parents[2]
VERSION_FILE = SOURCE / 'plugins' / PLUGIN / 'VERSION'
PINS_FILE = SOURCE / 'plugins' / PLUGIN / 'SHA256SUMS'

NATIVE_FILES = {'bin/main', 'bin/correlia-plugins', 'evaluation', 'lib/libserverpod_argon2.so',
                'lib/libsqlite3.so', 'lib/libsqlite3_connection_pool.so'}

# A file, or a directory without data, or a link without data.
Entry = collections.namedtuple('Entry', 'data mode owner link', defaults=[None])


class Rejected(Exception):
    """The image must not be used."""


def require(condition, reason):
    if not condition:
        raise Rejected(reason)


def docker(*args):
    return subprocess.run(['docker', *args], check=True, stdout=subprocess.PIPE).stdout


def members(*args):
    """Yields each entry of the tar stream that a Docker command writes, with its data."""
    with subprocess.Popen(['docker', *args], stdout=subprocess.PIPE) as process:
        with tarfile.open(fileobj=process.stdout, mode='r|') as archive:
            for entry in archive:
                yield entry, archive.extractfile(entry).read() if entry.isfile() else None
        process.stdout.read()
    require(process.returncode == 0, f'docker {args[0]} failed')


def installed_files(image):
    """Returns the final tree below /opt/correlia by relative path. The directory itself is ''."""
    container = docker('create', '--pull', 'never', '--network', 'none', image).decode().strip()
    try:
        return {entry.name.rstrip('/').removeprefix(ROOT).lstrip('/'):
                Entry(data, entry.mode & 0o7777, (entry.uid, entry.gid), entry.linkname or None)
                for entry, data in members('export', container)
                if f'{entry.name.rstrip("/")}/'.startswith(f'{ROOT}/')}
    finally:
        docker('rm', container)


def require_machine(name, data, arch):
    require(len(data) >= 20 and data[:6] == b'\x7fELF\x02\x01', f'{name} is not a 64-bit ELF file')
    require(struct.unpack_from('<H', data, 18)[0] == MACHINES[arch], f'{name} is not built for {arch}')


def check_native(tree, arch):
    """Requires the server, its commands and every library to be built for [arch]."""
    native = {name: entry.data for name, entry in tree.items()
              if entry.data is not None and (name in NATIVE_FILES or name.startswith(('bin/', 'lib/')))}
    missing = sorted(NATIVE_FILES - set(native))
    require(not missing, f'the image is missing {", ".join(missing)}')
    for name, data in native.items():
        require_machine(name, data, arch)


def plugin_file(version, arch):
    return f'_installed/{PLUGIN}/{version}/linux_{arch}/{PLUGIN}'


def reviewed_pins(text):
    """Maps each platform to its checksum in the reviewed pins file."""
    return {name.partition('/')[0]: digest for digest, name in map(str.split, text.splitlines())}


def check_plugins(tree, version, pins):
    """Requires one installed version with both platforms, the reviewed bytes and a matching lock."""
    found = {name.removeprefix('plugins/'): entry for name, entry in tree.items()
             if name.startswith('plugins/') and entry.data is not None}
    expected = {LOCKFILE, INSTALL_LOCK, *(plugin_file(version, arch) for arch in MACHINES)}
    missing = sorted(expected - set(found))
    require(not missing, f'the plugin directory is missing {", ".join(missing)}')
    require(set(found) == expected, 'the plugin directory has a file outside the installed version')
    platforms = {}
    for arch in MACHINES:
        name = plugin_file(version, arch)
        require_machine(name, found[name].data, arch)
        platforms[f'linux_{arch}'] = {'sha256': hashlib.sha256(found[name].data).hexdigest()}
    lock = {'format': 1, 'plugins': [{'name': PLUGIN, 'platforms': platforms,
                                      'protocol': 'correlia.plugin.v1', 'version': version}]}
    canonical = json.dumps(lock, sort_keys=True, separators=(',', ':')).encode() + b'\n'
    require(found[LOCKFILE].data == canonical, 'the plugin lockfile does not match the installed files')
    require({name: value['sha256'] for name, value in platforms.items()} == pins,
            'the installed plugin differs from its reviewed checksum')
    require(not found[INSTALL_LOCK].data, 'the install lock must be empty')


def check_access(tree):
    """Requires root's files to be readable only, and the plugin tree to be private to the server's user."""
    link = tree.get(PASSWORDS)
    require(link is not None and link.link == '/run/correlia/passwords.yaml',
            'the image must link its passwords file to the private inputs')
    for name, entry in tree.items():
        installed = f'{name}/'.startswith('plugins/')
        owner = RUNTIME_USER if installed else 0
        require(entry.owner == (owner, owner), f'{name or ROOT} has the wrong owner')
        if installed:
            mode = 0o600 if name in (f'plugins/{LOCKFILE}', f'plugins/{INSTALL_LOCK}') else 0o700
            require(entry.mode == mode, f'{name} must have mode {mode:04o}')
        elif name != PASSWORDS:
            require(entry.mode & 0o022 == 0 and entry.mode & 0o004, f'{name or ROOT} must be readable but not writable')


def check_config(image):
    [details] = json.loads(docker('image', 'inspect', image))
    runtime = details['Config']
    require((details['Os'], details['Architecture']) == ('linux', HOST), f'the image is not for linux/{HOST}')
    require(runtime.get('User') == f'{RUNTIME_USER}:{RUNTIME_USER}', 'the image does not run as the fixed user')
    require(not runtime.get('ExposedPorts') and not runtime.get('Volumes'), 'the image declares ports or volumes')
    require(f'CORRELIA_PLUGIN_DIR=/{ROOT}/plugins' in runtime['Env'], 'the image does not name its plugin directory')


def scan(data, location):
    """Refuses a planted value, also inside gzip data."""
    require(CANARY not in data, f'a private build input leaked to {location}')
    # A layer in another format would hide its files from this scan.
    require(data[:4] != b'\x28\xb5\x2f\xfd', f'{location} has a compression that this check cannot read')
    if data[:2] == b'\x1f\x8b':
        scan(gzip.decompress(data), location)


def scan_saved_image(image):
    """Scans the config, the history and every layer, so a file that a later layer deleted counts too."""
    for entry, data in members('image', 'save', image):
        if data is not None:
            scan(data, 'the saved image')


def check_image(image):
    check_config(image)
    tree = installed_files(image)
    check_native(tree, HOST)
    check_plugins(tree, VERSION_FILE.read_text().strip(), reviewed_pins(PINS_FILE.read_text()))
    check_access(tree)
    scan_saved_image(image)


if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    try:
        check_image(sys.argv[1])
    except Rejected as error:
        raise SystemExit(f'Rejected: {error}') from None
    print(f'{sys.argv[1]} passed for linux/{HOST}')
