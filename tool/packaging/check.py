"""Checks the staged candidate inputs and the saved image of one CPU.

Usage:
  check.py context <plugin build context>
  check.py stage <stage directory>
  check.py archive <stage directory> <OCI archive> <amd64|arm64>

Prints one line of JSON, or exits 1 with the reason. A reason names files, CPUs
and kinds of input. It never repeats file contents or checksums.
"""

import gzip
import hashlib
import io
import json
from pathlib import Path
import re
import stat
import struct
import sys
import tarfile

MACHINES = {'amd64': 62, 'arm64': 183}
# Tests plant files with this text wherever a checkout can hold private data.
CANARY = b'correlia-private-canary'
PLUGIN = 'output-nats'
ROOT = 'opt/correlia'
PASSWORDS = 'config/passwords.yaml'
RUNTIME_USER = 10001
LOCKFILE = '_correlia-plugins.lock.json'
# The installer keeps this empty file to stop two installs from running at once.
INSTALL_LOCK = '.correlia-plugins.lock'
CHUNK = 1024 * 1024
VERSION_FILE = Path(__file__).resolve().parents[2] / 'plugins' / PLUGIN / 'VERSION'

NATIVE_FILES = {'bin/main', 'bin/correlia-plugins', 'evaluation', 'lib/libserverpod_argon2.so',
                'lib/libsqlite3.so', 'lib/libsqlite3_connection_pool.so'}
COMMON_FILES = {'config/production.yaml', 'migrations/migration_registry.txt', 'web/app/index.html',
                'web/app/flutter_bootstrap.js', 'web/app/main.dart.js',
                'web/app/canvaskit/canvaskit.wasm', 'web/app/assets/assets/config.json'}
MIGRATION_FILES = ('definition.json', 'definition.sql', 'definition_project.json', 'migration.json',
                   'migration.sql')
MANIFEST_TYPE = 'application/vnd.oci.image.manifest.v1+json'


class Rejected(Exception):
    """The inputs or the image must not be used."""


def require(condition, reason):
    if not condition:
        raise Rejected(reason)


class Scanner(io.RawIOBase):
    """Passes a stream through, hashes it and refuses a canary."""

    def __init__(self, stream, location):
        self.stream, self.location = stream, location
        self.digest, self.size, self.tail = hashlib.sha256(), 0, b''

    def readable(self):
        return True

    def readinto(self, buffer):
        data = self.stream.read(len(buffer))
        require(CANARY not in self.tail + data, f'private build input leaked to {self.location}')
        self.tail = (self.tail + data)[-len(CANARY):]
        self.digest.update(data)
        self.size += len(data)
        buffer[:len(data)] = data
        return len(data)

    def finish(self):
        while self.read(CHUNK):
            pass
        return self.digest.hexdigest()


def file_digest(path, location):
    with path.open('rb') as stream:
        return Scanner(stream, location).finish()


def require_machine(path, name, arch):
    with path.open('rb') as stream:
        header = stream.read(20)
    require(len(header) == 20 and header[:6] == b'\x7fELF\x02\x01', f'{name} is not a 64-bit ELF file')
    require(struct.unpack_from('<H', header, 18)[0] == MACHINES[arch], f'{name} is not built for {arch}')


def files_below(directory):
    require(directory.is_dir(), f'{directory.name} is missing from the staged inputs')
    found = {}
    for path in sorted(directory.rglob('*')):
        name = path.relative_to(directory).as_posix()
        require(not path.is_symlink() and (path.is_dir() or path.is_file()), f'{name} is not a regular file')
        if path.is_file():
            found[name] = path
    return found


def require_files(found, needed, where):
    missing = sorted(set(needed) - set(found))
    require(not missing, f'{where} is missing {", ".join(missing)}')


def plugin_file(version, arch):
    return f'_installed/{PLUGIN}/{version}/linux_{arch}/{PLUGIN}'


def check_plugins(tree, version):
    """Requires one installed version with both platforms and a matching lock."""
    found = files_below(tree)
    expected = {LOCKFILE, INSTALL_LOCK, *(plugin_file(version, arch) for arch in MACHINES)}
    require_files(found, expected, 'the plugin directory')
    require(set(found) == expected, 'the plugin directory has a file outside the installed version')
    platforms = {}
    for arch in MACHINES:
        path = found[plugin_file(version, arch)]
        require_machine(path, plugin_file(version, arch), arch)
        platforms[f'linux_{arch}'] = {'sha256': file_digest(path, 'the plugin directory')}
    lock = {'format': 1, 'plugins': [{'name': PLUGIN, 'platforms': platforms,
                                      'protocol': 'correlia.plugin.v1', 'version': version}]}
    canonical = json.dumps(lock, sort_keys=True, separators=(',', ':')).encode() + b'\n'
    require(found[LOCKFILE].read_bytes() == canonical, 'the plugin lockfile does not match the installed files')
    require(found[INSTALL_LOCK].stat().st_size == 0, 'the install lock must be empty')
    for path in [tree, *tree.rglob('*')]:
        mode = 0o600 if path.name in (LOCKFILE, INSTALL_LOCK) else 0o700
        require(stat.S_IMODE(path.stat().st_mode) == mode,
                f'{path.relative_to(tree.parent)} must have mode {mode:04o}')
    return platforms


def check_private(directory, location):
    for path in sorted(directory.rglob('*')):
        if path.is_file():
            file_digest(path, location)


def check_stage(stage, version):
    """Checks every staged file and returns the checksum of each plugin platform."""
    check_private(stage, 'the staged inputs')
    extra = {path.name for path in stage.iterdir()} - {*MACHINES, 'common', 'plugins'}
    require(not extra, f'unexpected staged input {", ".join(sorted(extra))}')
    common = files_below(stage / 'common')
    require_files(common, COMMON_FILES, 'the common runtime')
    registry = common['migrations/migration_registry.txt'].read_text()
    versions = re.findall(r'^\d{17}[\w-]*$', registry, re.MULTILINE)
    require(versions, 'the migration registry is empty')
    require_files(common, [f'migrations/{version}/{name}' for version in versions for name in MIGRATION_FILES],
                  'the common runtime')
    require(any(name.startswith('schema/') for name in common), 'the common runtime is missing its schema')
    for arch in MACHINES:
        native = files_below(stage / arch)
        require_files(native, NATIVE_FILES, f'the {arch} runtime')
        for name, path in native.items():
            require_machine(path, f'{arch}/{name}', arch)
    return check_plugins(stage / 'plugins', version)


def staged_files(stage, arch):
    """Maps each path below /opt/correlia in the image to its staged file."""
    return {**files_below(stage / 'common'), **files_below(stage / arch),
            **{f'plugins/{name}': path for name, path in files_below(stage / 'plugins').items()}}


def read_blob(archive, descriptor, location):
    """Returns a small JSON blob after checking its size and digest."""
    algorithm, _, digest = descriptor['digest'].partition(':')
    require(algorithm == 'sha256', f'{location} uses an unexpected digest')
    try:
        stream = archive.extractfile(f'blobs/sha256/{digest}')
    except KeyError:
        raise Rejected(f'{location} is missing from the archive') from None
    data = stream.read()
    require(hashlib.sha256(data).hexdigest() == digest, f'{location} does not match its digest')
    return json.loads(data)


def only_manifest(archive, arch):
    """Returns the one image manifest and config, which must be for [arch]."""
    index = json.load(archive.extractfile('index.json'))
    descriptors = index.get('manifests', [])
    require(len(descriptors) == 1, 'the archive must hold exactly one image manifest')
    descriptor = descriptors[0]
    require(descriptor.get('mediaType') == MANIFEST_TYPE, 'the archive points to another index, not to an image')
    manifest = read_blob(archive, descriptor, 'the image manifest')
    require(manifest.get('mediaType', MANIFEST_TYPE) == MANIFEST_TYPE and 'manifests' not in manifest,
            'the archive points to another index, not to an image')
    config = read_blob(archive, manifest['config'], 'the image config')
    for source, platform in (('config', config), ('manifest descriptor', descriptor.get('platform'))):
        if platform is None:
            continue
        require((platform.get('os'), platform.get('architecture')) == ('linux', arch),
                f'the image {source} is not for linux/{arch}')
    require(config.get('history'), 'the image has no history')
    return descriptor, manifest, config


def apply_layer(archive, descriptor, tree):
    """Adds one scanned layer to [tree], honouring deletions."""
    blob = archive.extractfile('blobs/sha256/' + descriptor['digest'].removeprefix('sha256:'))
    kind = descriptor['mediaType']
    require(kind.endswith(('.tar', '.tar+gzip')), 'the image has a layer this check cannot read')
    content = Scanner(gzip.GzipFile(fileobj=blob) if kind.endswith('+gzip') else blob, 'an image layer')
    with tarfile.open(fileobj=content, mode='r|') as layer:
        for entry in layer:
            name = entry.name.removeprefix('./').strip('/')
            parent, _, base = name.rpartition('/')
            if base == '.wh..wh..opq' or base.startswith('.wh.'):
                hidden = parent if base == '.wh..wh..opq' else f'{parent}/{base[4:]}'.lstrip('/')
                for path in [p for p in tree if p.startswith(hidden + '/') or p == hidden != parent]:
                    del tree[path]
                continue
            digest = None
            if entry.isfile():
                digest = Scanner(layer.extractfile(entry), 'an image layer').finish()
            tree[name] = (entry, digest)
    content.finish()


def check_archive(stage, path, arch):
    """Checks the saved image before anything loads it. Returns its digest."""
    with tarfile.open(path, 'r:') as archive:
        for member in archive:
            if member.isfile():
                Scanner(archive.extractfile(member), 'a saved image blob').finish()
        descriptor, manifest, config = only_manifest(archive, arch)
        tree = {}
        for layer in manifest['layers']:
            apply_layer(archive, layer, tree)
    runtime = config['config']
    require(runtime.get('User') == f'{RUNTIME_USER}:{RUNTIME_USER}', 'the image does not run as the fixed user')
    require(not runtime.get('ExposedPorts') and not runtime.get('Volumes'), 'the image declares ports or volumes')
    require(f'CORRELIA_PLUGIN_DIR=/{ROOT}/plugins' in runtime['Env'], 'the image does not name its plugin directory')

    expected = staged_files(stage, arch)
    shipped = {name.removeprefix(ROOT + '/'): value for name, value in tree.items() if name.startswith(ROOT + '/')}
    link, _ = shipped.pop(PASSWORDS, (None, None))
    require(link is not None and link.issym() and link.linkname == '/run/correlia/passwords.yaml',
            'the image must link its passwords file to the private inputs')
    files = {name: digest for name, (entry, digest) in shipped.items() if not entry.isdir()}
    require_files(files, expected, 'the image')
    require(set(files) == set(expected), 'the image has files that were not staged')
    for name, digest in files.items():
        require(digest == file_digest(expected[name], 'the staged inputs'), f'{name} differs from its staged file')
    parents = {name: tree[name] for name in ('opt', ROOT) if name in tree}
    require(ROOT in parents, 'the image has no runtime directory')
    for name, (entry, _) in {**parents, **shipped}.items():
        installed = name == 'plugins' or name.startswith('plugins/')
        owner = RUNTIME_USER if installed else 0
        require((entry.uid, entry.gid) == (owner, owner), f'{name} has the wrong owner')
        if installed:
            mode = 0o600 if name in (f'plugins/{LOCKFILE}', f'plugins/{INSTALL_LOCK}') else 0o700
            require(entry.mode & 0o7777 == mode, f'{name} must have mode {mode:04o}')
        else:
            require(entry.mode & 0o022 == 0 and entry.mode & 0o004, f'{name} must be readable but not writable')
    return descriptor['digest']


def main(args):
    if len(args) == 2 and args[0] == 'context':
        check_private(Path(args[1]), 'the plugin build context')
        return {'context': 'checked'}
    if len(args) == 2 and args[0] == 'stage':
        version = VERSION_FILE.read_text().strip()
        check_stage(Path(args[1]), version)
        return {'stage': 'checked', PLUGIN: version}
    if len(args) == 4 and args[0] == 'archive' and args[3] in MACHINES:
        return {'image': check_archive(Path(args[1]), Path(args[2]), args[3]), 'platform': f'linux/{args[3]}'}
    raise SystemExit(__doc__)


if __name__ == '__main__':
    try:
        print(json.dumps(main(sys.argv[1:])))
    except Rejected as error:
        raise SystemExit(f'Rejected: {error}') from None
