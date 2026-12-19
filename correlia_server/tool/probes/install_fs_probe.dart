import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

// Probe Linux and libc independently of the installer. Only the single-purpose
// mask children run under a different umask.
@Native<Int Function(Int, Pointer<Utf8>, Int, VarArgs<(UnsignedInt,)>)>(
  symbol: 'openat',
)
external int _open(int parent, Pointer<Utf8> name, int flags, int mode);
@Native<Int Function(Int)>(symbol: 'close')
external int _close(int fd);
@Native<Int Function(Int, Pointer<Utf8>, UnsignedInt)>(symbol: 'mkdirat')
external int _mkdir(int parent, Pointer<Utf8> name, int mode);
@Native<Int Function(Int, UnsignedInt)>(symbol: 'fchmod')
external int _chmod(int fd, int mode);
@Native<Int Function(Int, Pointer<Utf8>, UnsignedInt, Int)>(symbol: 'fchmodat')
external int _chmodAt(int fd, Pointer<Utf8> name, int mode, int flags);
@Native<Int Function(Int, Pointer<Utf8>, Int, Pointer<Utf8>, UnsignedInt)>(
  symbol: 'renameat2',
)
external int _rename(
  int fd,
  Pointer<Utf8> name,
  int to,
  Pointer<Utf8> target,
  int flags,
);
@Native<Int Function(Int, Pointer<Utf8>, Int, Pointer<Utf8>, Int)>(
  symbol: 'linkat',
)
external int _link(
  int fd,
  Pointer<Utf8> name,
  int to,
  Pointer<Utf8> target,
  int flags,
);
@Native<Int Function(Int, Pointer<Utf8>, Int, UnsignedInt, Pointer<Uint8>)>(
  symbol: 'statx',
)
external int _statx(
  int parent,
  Pointer<Utf8> name,
  int flags,
  int mask,
  Pointer<Uint8> data,
);
@Native<Int Function(Int, Pointer<Utf8>, Pointer<Uint8>, Int)>(
  symbol: 'fstatat',
)
external int _statAt(
  int fd,
  Pointer<Utf8> name,
  Pointer<Uint8> data,
  int flags,
);
@Native<Pointer<Int> Function()>(symbol: '__errno_location')
external Pointer<Int> _errno();
@Native<UnsignedInt Function()>(symbol: 'geteuid')
external int _uid();

const _cwd = -100;
const _createExclusive = 0x40 | 0x80 | 2;
const _fileMode = 0x180;
const _dirMode = 0x1c0;
final _directory = switch (Abi.current()) {
  Abi.linuxX64 => 0x10000,
  Abi.linuxArm64 => 0x4000,
  _ => throw UnsupportedError('Expected Linux amd64 or arm64'),
};

void _report(String check, Object result) =>
    stdout.writeln(jsonEncode({'check': check, 'result': result}));

int _require(String operation, int value) {
  if (value < 0) throw OSError(operation, _errno().value);
  return value;
}

void _expect(String check, Object actual, Object expected) {
  if (actual != expected) {
    throw StateError('$check: expected $expected, got $actual');
  }
  _report(check, actual);
}

String _command(String command, List<String> args) {
  final process = Process.runSync(command, args);
  if (process.exitCode != 0) {
    throw ProcessException(
      command,
      args,
      '${process.stderr}',
      process.exitCode,
    );
  }
  return process.stdout as String;
}

void _probe(Directory root, String? mask) => using((arena) {
  Pointer<Utf8> path(String name) => name.toNativeUtf8(allocator: arena);
  int open(int parent, String name, int flags, [int mode = 0]) {
    final fd = _require(
      'openat $name',
      _open(parent, path(name), flags | 0x80000, mode),
    );
    arena.onReleaseAll(() => _require('close', _close(fd)));
    return fd;
  }

  final dir = open(_cwd, root.path, _directory);
  final data = arena<Uint8>(256);
  int modeAt(int parent, String name) {
    _require('fstatat $name', _statAt(parent, path(name), data, 0x100));
    // Linux struct stat.st_mode offsets for the two supported ABIs.
    return data.cast<Uint32>()[Abi.current() == Abi.linuxX64 ? 6 : 4] & 0xfff;
  }

  int mountId(int fd) {
    _require('statx', _statx(fd, path(''), 0x1000, 0x1000, data));
    if (data.cast<Uint32>().value & 0x1000 == 0) {
      throw StateError('STATX_MNT_ID unavailable');
    }
    return data.cast<Uint64>()[18];
  }

  if (mask != null) {
    final allowed = ~int.parse(mask, radix: 8);
    final fd = open(dir, 'file', _createExclusive, _fileMode);
    _expect(
      '$mask file initial',
      modeAt(dir, 'file').toRadixString(8),
      (_fileMode & allowed).toRadixString(8),
    );
    _require('fchmod', _chmod(fd, _fileMode));
    _expect('$mask file restored', modeAt(dir, 'file').toRadixString(8), '600');
    final child = path('child');
    _require('mkdirat', _mkdir(dir, child, _dirMode));
    _expect(
      '$mask directory initial',
      modeAt(dir, 'child').toRadixString(8),
      (_dirMode & allowed).toRadixString(8),
    );
    _require('fchmodat', _chmodAt(dir, child, _dirMode, 0));
    _expect(
      '$mask directory restored',
      modeAt(open(dir, 'child', _directory), '.').toRadixString(8),
      '700',
    );
    return;
  }

  final mount = mountId(dir);
  _expect(
    'statx mount differs from proc',
    mount != mountId(open(_cwd, '/proc', _directory)),
    true,
  );
  _report('STATX_MNT_ID', mount);
  open(dir, 'a', _createExclusive, _fileMode);
  open(dir, 'b', _createExclusive, _fileMode);
  final target = path('renamed');
  final rename = _rename(dir, path('a'), dir, target, 1);
  if (rename < 0 && const {22, 38, 95}.contains(_errno().value)) {
    _report('RENAME_NOREPLACE', 'unsupported');
  } else {
    _require('renameat2', rename);
    _report('RENAME_NOREPLACE absent', 'ok');
    final repeat = _rename(dir, path('b'), dir, target, 1);
    _expect('RENAME_NOREPLACE EEXIST', repeat < 0 ? _errno().value : 0, 17);
  }
  final anonymous = _open(
    dir,
    path('.'),
    0x400000 | _directory | 2 | 0x80000,
    _fileMode,
  );
  if (anonymous < 0 && const {22, 38, 95}.contains(_errno().value)) {
    _report('O_TMPFILE', 'unsupported');
  } else {
    _require('O_TMPFILE', anonymous);
    arena.onReleaseAll(() => _require('close', _close(anonymous)));
    int publish() => _link(
      _cwd,
      path('/proc/self/fd/$anonymous'),
      dir,
      path('linked'),
      0x400,
    );
    _require('linkat', publish());
    _report('O_TMPFILE linkat absent', 'ok');
    final repeat = publish();
    _expect('linkat EEXIST', repeat < 0 ? _errno().value : 0, 17);
  }

  final other = _uid() == 0 ? 1 : 0;
  final mapped = File('/proc/self/uid_map').readAsLinesSync().any((line) {
    final [start, _, count] = line
        .trim()
        .split(RegExp(r'\s+'))
        .map(int.parse)
        .toList();
    return start <= other && other < start + count;
  });
  _expect('second UID $other mapped', mapped, true);
  final acl = Directory('${root.path}/acl')..createSync();
  _command('setfacl', ['-dm', 'u:$other:rw', acl.path]);
  open(dir, 'acl/file', _createExclusive, _fileMode);
  final entries = _command('getfacl', ['-cn', '${acl.path}/file']).split('\n');
  _expect('ACL mask', entries.contains('mask::---'), true);
  _expect(
    'ACL named user denied',
    entries.any(
      (line) =>
          line.startsWith('user:$other:rw-') && line.endsWith('#effective:---'),
    ),
    true,
  );
  _expect('ACL mode', modeAt(dir, 'acl/file').toRadixString(8), '600');
});

void main(List<String> args) {
  try {
    if (args case ['--mask', final mask, final path]) {
      _probe(Directory(path), mask);
      return;
    }
    final root = Directory(args.single).absolute.createTempSync('install-fs-');
    try {
      _command('setfacl', ['-k', root.path]);
      _probe(root, null);
      for (final mask in ['0777', '0077', '0002']) {
        final child = root.createTempSync('mask-');
        final result = Process.runSync('/bin/sh', [
          '-c',
          r'umask "$1"; shift; exec "$@"',
          'probe',
          mask,
          Platform.resolvedExecutable,
          Platform.script.toFilePath(),
          '--mask',
          mask,
          child.path,
        ]);
        stdout.write(result.stdout);
        if (result.exitCode != 0) {
          throw StateError('mask $mask: ${result.stderr}');
        }
      }
    } finally {
      root.deleteSync(recursive: true);
    }
  } on Object catch (error) {
    _report('failed', error.toString());
    exitCode = 1;
  }
}
