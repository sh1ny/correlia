import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

/// Where a command finds the embedded cluster of a data path (design D6).
sealed class EmbeddedTarget {
  const EmbeddedTarget();
}

/// A socket that passed every check before the connection.
final class EmbeddedSocket extends EmbeddedTarget {
  /// The socket of the cluster in [dataDir], listening as [port].
  const EmbeddedSocket({
    required this.socketFile,
    required this.port,
    required this.dataDir,
  });

  /// The socket file, as a path short enough for `sun_path`.
  final String socketFile;

  /// The port in the socket's name, `.s.PGSQL.<port>`.
  final int port;

  /// The canonical data directory, which `data_directory` must name.
  final String dataDir;
}

/// A check failed; [reason] names what and where, and no connection is made.
final class EmbeddedRefused extends EmbeddedTarget {
  /// A refusal for [reason].
  const EmbeddedRefused(this.reason);

  /// What failed, with the path it concerns.
  final String reason;
}

/// Finds and checks the socket of the embedded cluster whose data directory
/// is [dataPath], relative to [serverDir] when not absolute.
///
/// It resolves the data directory and the socket directory to canonical
/// paths and refuses a symbolic link in either, checks that `postmaster.pid`
/// names that data directory, that the socket directory lies inside the
/// data root (the directory holding `pgdata/` and `run/`), that it and every
/// parent up to the root are owned by the current user or root and not
/// writable by group or others, that the socket is a socket the current user
/// owns, that the PID is alive with that data directory as its working
/// directory, and that the PID holds a listening socket bound at that path.
/// Linux only (ADR 0014).
EmbeddedTarget findEmbeddedSocket(String dataPath, {String serverDir = '.'}) {
  try {
    return _find(dataPath, serverDir);
  } on FileSystemException catch (error) {
    return EmbeddedRefused(
      'the embedded cluster could not be inspected (${error.message})',
    );
  }
}

EmbeddedTarget _find(String dataPath, String serverDir) {
  final given = p.normalize(p.absolute(serverDir, dataPath));
  if (FileSystemEntity.isLinkSync(given)) {
    return EmbeddedRefused('the data directory $given is a symbolic link');
  }
  if (!Directory(given).existsSync()) {
    return EmbeddedRefused('no embedded cluster exists at $given');
  }
  final dataDir = Directory(given).resolveSymbolicLinksSync();
  final root = p.dirname(dataDir);
  final pidFile = File(p.join(dataDir, 'postmaster.pid'));
  if (!pidFile.existsSync()) {
    return EmbeddedRefused(
      'the embedded cluster at $dataDir is not running: it has no '
      'postmaster.pid',
    );
  }
  final lines = pidFile.readAsLinesSync();
  final pid = lines.isNotEmpty ? int.tryParse(lines[0].trim()) : null;
  final port = lines.length > 3 ? int.tryParse(lines[3].trim()) : null;
  if (pid == null || port == null || lines.length < 5) {
    return EmbeddedRefused('${pidFile.path} is not a complete lock file');
  }
  if (lines[1] != dataDir) {
    return EmbeddedRefused(
      '${pidFile.path} names another data directory, ${lines[1]}',
    );
  }
  final process = Directory('/proc/$pid');
  if (!process.existsSync()) {
    return EmbeddedRefused(
      '${pidFile.path} is stale: its process $pid is gone',
    );
  }
  final String cwd;
  try {
    cwd = Link('/proc/$pid/cwd').targetSync();
  } on FileSystemException {
    return EmbeddedRefused(
      'the process $pid named by ${pidFile.path} cannot be inspected',
    );
  }
  if (cwd != dataDir) {
    return EmbeddedRefused(
      'the process $pid named by ${pidFile.path} is not the postmaster of '
      '$dataDir',
    );
  }
  final socketGiven = p.normalize(p.join(dataDir, lines[4].trim()));
  if (FileSystemEntity.isLinkSync(socketGiven)) {
    return EmbeddedRefused(
      'the socket directory $socketGiven is a symbolic link',
    );
  }
  if (!Directory(socketGiven).existsSync()) {
    return EmbeddedRefused('the socket directory $socketGiven does not exist');
  }
  final socketDir = Directory(socketGiven).resolveSymbolicLinksSync();
  if (!p.isWithin(root, socketDir)) {
    return EmbeddedRefused(
      'the socket directory $socketDir is not inside the data root $root',
    );
  }
  final user = _geteuid();
  for (var dir = socketDir; ; dir = p.dirname(dir)) {
    final stat = _lstat(dir);
    if (stat == null || stat.type != _directory) {
      return EmbeddedRefused('$dir is not a directory');
    }
    if (stat.uid != user && stat.uid != 0) {
      return EmbeddedRefused(
        'the directory $dir belongs to another user; it must belong to the '
        'service user or root',
      );
    }
    if (stat.mode & 0x12 != 0) {
      return EmbeddedRefused(
        'the directory $dir is writable by group or others; '
        "'chmod go-w $dir' fixes it",
      );
    }
    if (dir == root) break;
  }
  final socketFile = p.join(socketDir, '.s.PGSQL.$port');
  final socketStat = _lstat(socketFile);
  if (socketStat == null || socketStat.type != _socket) {
    return EmbeddedRefused('there is no socket at $socketFile');
  }
  if (socketStat.uid != user) {
    return EmbeddedRefused('the socket $socketFile belongs to another user');
  }
  final held = <String>{};
  for (final entry in Directory('/proc/$pid/fd').listSync()) {
    try {
      final target = Link(entry.path).targetSync();
      if (target.startsWith('socket:[')) held.add(target);
    } on FileSystemException {
      // The descriptor closed while it was listed.
    }
  }
  if (!_holdsSocketAt(
    File('/proc/net/unix').readAsStringSync(),
    held,
    cwd,
    socketFile,
  )) {
    return EmbeddedRefused(
      'the postmaster $pid does not hold the socket at $socketFile',
    );
  }
  final relative = p.relative(socketFile);
  return EmbeddedSocket(
    socketFile: relative.length < socketFile.length ? relative : socketFile,
    port: port,
    dataDir: dataDir,
  );
}

/// Whether one of the sockets in [held] (`socket:[<inode>]`) is listed in
/// [unixTable] (`/proc/net/unix`) as bound at [socketFile]. A relative bound
/// name is resolved against [cwd], the postmaster's working directory, where
/// it was bound.
bool _holdsSocketAt(
  String unixTable,
  Set<String> held,
  String cwd,
  String socketFile,
) {
  for (final line in unixTable.split('\n').skip(1)) {
    final fields = line.trim().split(RegExp(r'\s+'));
    if (fields.length < 8) continue;
    if (!held.contains('socket:[${fields[6]}]')) continue;
    final bound = fields.sublist(7).join(' ');
    if (p.normalize(p.join(cwd, bound)) == socketFile) return true;
  }
  return false;
}

/// Makes the embedded data root of [dataPath] (the directory holding
/// `pgdata/` and `run/`) and its socket directory `run/` mode 0700 before
/// the cluster starts (design D6). Each is created that way when missing;
/// an existing one the current user owns loses group and other write. It
/// changes no other directory, and a directory that another user owns is
/// left as it is for the commands' check to name. Returns what failed, or
/// null.
String? secureDataRoot(String dataPath, {String serverDir = '.'}) {
  final root = p.dirname(p.normalize(p.absolute(serverDir, dataPath)));
  try {
    if (!Directory(root).existsSync()) {
      Directory(p.dirname(root)).createSync(recursive: true);
    }
    return _secureDirectory(root) ?? _secureDirectory(p.join(root, 'run'));
  } on FileSystemException catch (error) {
    return 'the data root $root could not be prepared (${error.message})';
  }
}

/// Creates [path] mode 0700 when missing, or removes group and other write
/// from it when the current user owns it. Returns what failed, or null.
String? _secureDirectory(String path) {
  if (_lstat(path) == null) {
    // mkdir with mode 0700: a umask never adds group or other bits.
    // Dart's own create and createTemp give 0777 less the umask.
    final made = using(
      (arena) => _mkdir(path.toNativeUtf8(allocator: arena), 0x1c0),
    );
    if (made != 0 && _lstat(path) == null) {
      return 'the directory $path could not be created';
    }
  }
  final stat = _lstat(path);
  if (stat == null || stat.type != _directory) {
    return '$path is not a directory';
  }
  if (stat.uid != _geteuid() || stat.mode & 0x12 == 0) return null;
  final failed = using(
    (arena) => _chmod(path.toNativeUtf8(allocator: arena), stat.mode & ~0x12),
  );
  return failed == 0 ? null : 'the mode of $path could not be changed';
}

const _directory = 0x4000;
const _socket = 0xc000;

/// The type bits, permission bits and owner of [path], not following a
/// final symbolic link; null when it cannot be read.
({int type, int mode, int uid})? _lstat(String path) => using((arena) {
  const atCwd = -100;
  const noFollow = 0x100;
  const fields = 0x0b; // STATX_TYPE | STATX_MODE | STATX_UID.
  final info = arena<Uint8>(256);
  final result = _statx(
    atCwd,
    path.toNativeUtf8(allocator: arena),
    noFollow,
    fields,
    info,
  );
  final stat = info.cast<_StatxHeader>().ref;
  if (result != 0 || stat.mask & fields != fields) return null;
  return (type: stat.mode & 0xf000, mode: stat.mode & 0xfff, uid: stat.uid);
});

// Linux statx returns a 256-byte struct; only this first part is read.
final class _StatxHeader extends Struct {
  @Uint32()
  external int mask;
  @Uint32()
  external int blockSize;
  @Uint64()
  external int attributes;
  @Uint32()
  external int links;
  @Uint32()
  external int uid;
  @Uint32()
  external int gid;
  @Uint16()
  external int mode;
}

final _libc = DynamicLibrary.process();
final _statx = _libc
    .lookupFunction<
      Int Function(Int, Pointer<Utf8>, Int, UnsignedInt, Pointer<Uint8>),
      int Function(int, Pointer<Utf8>, int, int, Pointer<Uint8>)
    >('statx');
final _geteuid = _libc.lookupFunction<UnsignedInt Function(), int Function()>(
  'geteuid',
);
final _mkdir = _libc
    .lookupFunction<
      Int Function(Pointer<Utf8>, UnsignedInt),
      int Function(Pointer<Utf8>, int)
    >('mkdir');
final _chmod = _libc
    .lookupFunction<
      Int Function(Pointer<Utf8>, UnsignedInt),
      int Function(Pointer<Utf8>, int)
    >('chmod');
