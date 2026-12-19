import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../os/linux_libc.dart';

final _open = libc
    .lookupFunction<
      Int Function(Int, Pointer<Utf8>, Int, VarArgs<(UnsignedInt,)>),
      int Function(int, Pointer<Utf8>, int, int)
    >('openat');
final _stat = libc
    .lookupFunction<
      Int Function(Int, Pointer<Utf8>, Int, UnsignedInt, Pointer<Uint8>),
      int Function(int, Pointer<Utf8>, int, int, Pointer<Uint8>)
    >('statx');
final _rename = libc
    .lookupFunction<
      Int Function(Int, Pointer<Utf8>, Int, Pointer<Utf8>, UnsignedInt),
      int Function(int, Pointer<Utf8>, int, Pointer<Utf8>, int)
    >('renameat2');
final _link = libc
    .lookupFunction<
      Int Function(Int, Pointer<Utf8>, Int, Pointer<Utf8>, Int),
      int Function(int, Pointer<Utf8>, int, Pointer<Utf8>, int)
    >('linkat');
final _mkdir = libc
    .lookupFunction<
      Int Function(Int, Pointer<Utf8>, UnsignedInt),
      int Function(int, Pointer<Utf8>, int)
    >('mkdirat');
final _unlink = libc
    .lookupFunction<
      Int Function(Int, Pointer<Utf8>, Int),
      int Function(int, Pointer<Utf8>, int)
    >('unlinkat');
final _chmodAt = libc
    .lookupFunction<
      Int Function(Int, Pointer<Utf8>, UnsignedInt, Int),
      int Function(int, Pointer<Utf8>, int, int)
    >('fchmodat');
final _chmod = libc
    .lookupFunction<Int Function(Int, UnsignedInt), int Function(int, int)>(
      'fchmod',
    );
final _sync = libc.lookupFunction<Int Function(Int), int Function(int)>(
  'fsync',
);
final _lock = libc
    .lookupFunction<Int Function(Int, Int), int Function(int, int)>('flock');
final _seek = libc
    .lookupFunction<
      Int64 Function(Int, Int64, Int),
      int Function(int, int, int)
    >('lseek');
final _close = libc.lookupFunction<Int Function(Int), int Function(int)>(
  'close',
);
final _uid = libc.lookupFunction<UnsignedInt Function(), int Function()>(
  'geteuid',
);
final _errno = libc
    .lookupFunction<Pointer<Int> Function(), Pointer<Int> Function()>(
      '__errno_location',
    );
final _read = libc
    .lookupFunction<
      IntPtr Function(Int, Pointer<Uint8>, Size),
      int Function(int, Pointer<Uint8>, int)
    >('read');
final _write = libc
    .lookupFunction<
      IntPtr Function(Int, Pointer<Uint8>, Size),
      int Function(int, Pointer<Uint8>, int)
    >('write');

const _cwd = -100;
const _closeOnExec = 0x80000;
const _search = 0x200000;
final _directory = switch (Abi.current()) {
  Abi.linuxX64 => 0x10000,
  Abi.linuxArm64 => 0x4000,
  _ => throw UnsupportedError('Expected Linux amd64 or arm64'),
};
final _noFollow = _directory << 1;

/// Linux device and inode, independent of any mount alias.
typedef FileIdentity = ({int major, int minor, int inode});

/// Metadata from one no-follow lookup or one opened descriptor.
final class InstallStat {
  // Offsets from Linux's fixed-size struct statx, identical on both ABIs.
  InstallStat._(Pointer<Uint8> data)
    : links = data.cast<Uint32>()[4],
      uid = data.cast<Uint32>()[5],
      _mode = data.cast<Uint16>()[14],
      identity = (
        major: data.cast<Uint32>()[34],
        minor: data.cast<Uint32>()[35],
        inode: data.cast<Uint64>()[4],
      ),
      size = data.cast<Uint64>()[5],
      mount = data.cast<Uint64>()[18];

  final int _mode;
  final int links, uid, size, mount;
  final FileIdentity identity;
  int get mode => _mode & 0xfff;
  bool get isFile => _mode & 0xf000 == 0x8000;
  bool get isDirectory => _mode & 0xf000 == 0x4000;
  bool get isLink => _mode & 0xf000 == 0xa000;
}

/// Descriptor-relative installation operations on Linux.
abstract final class InstallFs {
  static int get uid => _uid();

  /// Opens a starting directory. Only the final component is no-follow.
  static InstallFd directory(String path, {bool search = false}) =>
      InstallFd._openAt(_cwd, path, path, _directory | (search ? _search : 0));

  /// Unsupported atomic operations must never fall back to replacement.
  static FileSystemException failure(String operation, String path, int errno) {
    final unsupported =
        (operation == 'renameat2' || operation == 'O_TMPFILE') &&
        const {22, 38, 95}.contains(errno);
    return FileSystemException(
      '$operation ${unsupported ? 'unsupported' : 'failed'}',
      path,
      OSError(operation, errno),
    );
  }
}

Pointer<Utf8> _name(String value, Arena arena) {
  if (value.contains('\x00')) throw FileSystemException('NUL in path', value);
  return value.toNativeUtf8(allocator: arena);
}

int _check(int result, String operation, String path) {
  if (result < 0) throw InstallFs.failure(operation, path, _errno().value);
  return result;
}

/// An owned descriptor. [path] is diagnostic only after opening.
final class InstallFd {
  InstallFd._(this._fd, this.path);
  int _fd;
  final String path;

  /// Names this opened object, not the current occupant of [path].
  String get procPath => '/proc/self/fd/$_fd';

  static InstallFd _openAt(
    int parent,
    String name,
    String path,
    int flags, {
    int mode = 0,
    String operation = 'openat',
  }) => using((arena) {
    final fd = _open(
      parent,
      _name(name, arena),
      flags | _noFollow | _closeOnExec,
      mode,
    );
    return InstallFd._(_check(fd, operation, path), path);
  });

  String _child(String name) {
    if (name.isEmpty || name.contains('/')) {
      throw FileSystemException('Expected one path component', name);
    }
    return path == '/' ? '/$name' : '$path/$name';
  }

  /// Opens one component for search, or for reading and syncing.
  InstallFd directory(String name, {bool search = false}) =>
      _openAt(_fd, name, _child(name), _directory | (search ? _search : 0));

  /// Opens an existing file without waiting on a FIFO.
  InstallFd open(String name) => _openAt(_fd, name, _child(name), 0x800);

  /// Creates an owner-only file with O_RDWR | O_CREAT | O_EXCL.
  InstallFd create(String name, {int mode = 0x180}) =>
      _openAt(_fd, name, _child(name), 2 | 0x40 | 0x80, mode: mode);

  InstallFd anonymous() => _openAt(
    _fd,
    '.',
    path,
    0x400000 | _directory | 2,
    mode: 0x180,
    operation: 'O_TMPFILE',
  );

  InstallStat stat() => _statAt('', path)!;
  InstallStat? statAt(String name) => _statAt(name, _child(name));

  InstallStat? _statAt(String name, String target) => using((arena) {
    const required = 0x130f; // TYPE, MODE, NLINK, UID, INO, SIZE, MNT_ID.
    final data = arena<Uint8>(256);
    final result = _stat(
      _fd,
      _name(name, arena),
      name.isEmpty ? 0x1000 : 0x100,
      required,
      data,
    );
    if (result < 0) {
      final errno = _errno().value;
      if (errno == 2 && name.isNotEmpty) return null;
      throw InstallFs.failure('statx', target, errno);
    }
    if (data.cast<Uint32>().value & required != required) {
      throw FileSystemException('statx incomplete metadata', target);
    }
    return InstallStat._(data);
  });

  void mkdir(String name) => using((arena) {
    final target = _child(name);
    _check(_mkdir(_fd, _name(name, arena), 0x1c0), 'mkdirat', target);
  });

  void chmodAt(String name, int mode) => using((arena) {
    final target = _child(name);
    _check(_chmodAt(_fd, _name(name, arena), mode, 0), 'fchmodat', target);
  });

  void unlink(String name, {bool directory = false}) => using((arena) {
    final target = _child(name);
    _check(
      _unlink(_fd, _name(name, arena), directory ? 0x200 : 0),
      'unlinkat',
      target,
    );
  });

  void rename(
    String name,
    InstallFd dest,
    String target, {
    bool replace = false,
  }) => using((arena) {
    _child(name);
    final to = dest._child(target);
    _check(
      _rename(
        _fd,
        _name(name, arena),
        dest._fd,
        _name(target, arena),
        replace ? 0 : 1,
      ),
      'renameat2',
      to,
    );
  });

  /// Returns false only if another installer published this name first.
  bool link(InstallFd source, String name) => using((arena) {
    final target = _child(name);
    final result = _link(
      _cwd,
      _name('/proc/self/fd/${source._fd}', arena),
      _fd,
      _name(name, arena),
      0x400,
    );
    if (result == 0) return true;
    final errno = _errno().value;
    if (errno == 17) return false;
    throw InstallFs.failure('linkat', target, errno);
  });

  void chmod(int mode) => _check(_chmod(_fd, mode), 'fchmod', path);
  void sync() => _check(_sync(_fd), 'fsync', path);
  void lock() => _check(_lock(_fd, 6), 'flock', path);
  void rewind() => _check(_seek(_fd, 0, 0), 'lseek', path);

  Uint8List read(int limit) => using((arena) {
    final buffer = arena<Uint8>(limit);
    final n = _check(_read(_fd, buffer, limit), 'read', path);
    return Uint8List.fromList(buffer.asTypedList(n));
  });

  void write(List<int> bytes) => using((arena) {
    final buffer = arena<Uint8>(bytes.length);
    buffer.asTypedList(bytes.length).setAll(0, bytes);
    var offset = 0;
    while (offset < bytes.length) {
      final n = _check(
        _write(_fd, buffer + offset, bytes.length - offset),
        'write',
        path,
      );
      if (n == 0) throw FileSystemException('short write', path);
      offset += n;
    }
  });

  /// Closes the descriptor whether [action] succeeds or throws.
  T use<T>(T Function(InstallFd) action) {
    try {
      return action(this);
    } finally {
      close();
    }
  }

  void close() {
    if (_fd < 0) return;
    final fd = _fd;
    _fd = -1;
    _check(_close(fd), 'close', path);
  }
}
