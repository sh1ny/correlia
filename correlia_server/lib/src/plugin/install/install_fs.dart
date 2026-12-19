import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../os/linux_libc.dart';
import 'install_usage.dart';
import 'layout.dart';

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
final class InstallFs {
  const InstallFs({this.observe, this.owner, this.identity});

  final void Function(String operation, String path)? observe;
  final int Function(String path, int uid)? owner;
  final FileIdentity Function(String path, FileIdentity actual)? identity;

  void sync(InstallFd file) {
    observe?.call('fsync', file.path);
    file.sync();
    observe?.call('synced', file.path);
  }

  /// Links only a fully prepared anonymous inode. An interrupted creation
  /// leaves neither a restrictive-mask lock nor a temporary name to clean.
  /// A racing creator owns the name if the link reports EEXIST.
  InstallFd? createLock(InstallFd root, String name) {
    observe?.call('O_TMPFILE', root.path);
    final file = root.anonymous();
    try {
      file.chmod(0x180);
      sync(file);
      observe?.call('lockPrepared', file.procPath);
      if (root.link(file, name)) return file;
    } on Object {
      file.close();
      rethrow;
    }
    file.close();
    return null;
  }

  /// Checks every tree before the first unlink. Restore owner bits only
  /// through a trusted parent and only after checking the child's mount,
  /// owner and write bits. Otherwise a bind or a swapped name could direct
  /// the chmod or cleanup outside the staging area.
  void cleanStaging(InstallFd root, Map<FileIdentity, String> sources) {
    final mount = root.stat().mount;
    final names = root.names().where(isStagingName).toList();
    for (final remove in [false, true]) {
      for (final name in names) {
        _walk(root, name, mount, sources, remove: remove, top: true);
      }
    }
  }

  void _walk(
    InstallFd parent,
    String name,
    int mount,
    Map<FileIdentity, String> sources, {
    required bool remove,
    bool top = false,
  }) {
    final stat = parent.statAt(name);
    final path = '${parent.path}/$name';
    if (stat == null) {
      throw FileSystemException('Staging path disappeared', path);
    }
    if (stat.mount != mount) throw FileSystemException('Different mount', path);
    if (!stat.isDirectory) {
      if (top) throw FileSystemException('Expected staging directory', path);
      if (sources[stat.identity] case final input?) {
        throw InstallUsage('$input: alias of staging file $path');
      }
      if (remove) parent.unlink(name);
      return;
    }
    validateLayoutDirectory(stat, path, uid: uid, mount: mount);
    if (stat.mode & 0x1c0 != 0x1c0) parent.chmodAt(name, stat.mode | 0x1c0);
    parent.directory(name).use((dir) {
      final opened = dir.stat();
      requireSameFile(stat, opened, path);
      validateLayoutDirectory(opened, path, uid: uid, mount: mount);
      for (final child in dir.names()) {
        _walk(dir, child, mount, sources, remove: remove);
      }
    });
    if (remove) parent.unlink(name, directory: true);
  }

  /// Moves a staged part without replacement or a transient second link.
  /// A crash cannot leave a multiply linked executable that blocks a retry.
  void publish(InstallFd source, InstallFd destination, String name) {
    final path = '${destination.path}/$name';
    observe?.call('publish', path);
    source.rename(name, destination, name);
    observe?.call('published', path);
  }

  void removeStaging(InstallFd root, String name) {
    _walk(root, name, root.stat().mount, const {}, remove: true, top: true);
  }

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
  bool _locked = false;
  final String path;

  /// Names this opened object, not the current occupant of [path].
  String get procPath => '/proc/self/fd/$_fd';

  Iterable<String> names() => Directory(procPath)
      .listSync(followLinks: false)
      .map((entity) => entity.path.substring(entity.path.lastIndexOf('/') + 1));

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
  void lock() {
    _check(_lock(_fd, 6), 'flock', path);
    _locked = true;
  }

  void rewind() => _check(_seek(_fd, 0, 0), 'lseek', path);

  /// Reuses a single native buffer. [consume] must finish with each slice
  /// before returning. No byte beyond [limit] reaches the consumer.
  void consume(int limit, void Function(Uint8List) consume) =>
      _chunks(limit, (buffer, n) => consume(buffer.asTypedList(n)));

  void copyTo(InstallFd file, int limit, {void Function()? onChunk}) {
    rewind();
    _chunks(limit, (buffer, n) {
      file._writeAll(buffer, n);
      onChunk?.call();
    });
  }

  void _chunks(int limit, void Function(Pointer<Uint8>, int) consume) =>
      using((arena) {
        const chunk = 64 * 1024;
        final buffer = arena<Uint8>(chunk);
        var total = 0;
        while (true) {
          final n = _check(_read(_fd, buffer, chunk), 'read', path);
          if (n == 0) break;
          total += n;
          if (total > limit) {
            throw FileSystemException('File exceeds size limit', path);
          }
          consume(buffer, n);
        }
      });

  Uint8List read(int limit) => using((arena) {
    final buffer = arena<Uint8>(limit);
    final n = _check(_read(_fd, buffer, limit), 'read', path);
    return Uint8List.fromList(buffer.asTypedList(n));
  });

  void write(List<int> bytes) => using((arena) {
    final buffer = arena<Uint8>(bytes.length);
    buffer.asTypedList(bytes.length).setAll(0, bytes);
    _writeAll(buffer, bytes.length);
  });

  void _writeAll(Pointer<Uint8> buffer, int length) {
    var offset = 0;
    while (offset < length) {
      final n = _check(
        _write(_fd, buffer + offset, length - offset),
        'write',
        path,
      );
      if (n == 0) throw FileSystemException('short write', path);
      offset += n;
    }
  }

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
    // A concurrent fork can retain a copy until exec despite O_CLOEXEC.
    // Release the open description's lock before dropping our descriptor.
    try {
      if (_locked) _check(_lock(fd, 8), 'flock unlock', path);
    } finally {
      _check(_close(fd), 'close', path);
    }
  }
}
