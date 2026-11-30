import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'custom_ca_file.dart';

/// What the sender needs to know about a path before it opens it.
final class FileInfo {
  /// Creates the description of one path.
  const FileInfo({required this.type, required this.mode, required this.size});

  /// The entry type after following symbolic links.
  final FileSystemEntityType type;

  /// The POSIX permission bits (the file-type bits may be present).
  final int mode;

  /// The size in bytes reported by `stat`.
  final int size;
}

/// The only way the sender touches the file system, asynchronous by design.
///
/// A blocked [open] must never stop the sender's deadline timer, so nothing
/// here may be a synchronous file call.
abstract interface class SenderFiles {
  /// Describes [path] without opening it; a missing path has type
  /// [FileSystemEntityType.notFound].
  Future<FileInfo> stat(String path);

  /// Opens [path] and yields at most [maxBytes] bytes of it.
  Stream<List<int>> open(String path, int maxBytes);

  /// Validates and reads [path] as a configured CA, at most [maxBytes] bytes.
  ///
  /// This I/O cannot block the sender's isolate or its deadline timer.
  Future<Uint8List> readCustomCa(String path, int maxBytes);
}

/// The real file system with asynchronous reads.
final class DiskFiles implements SenderFiles {
  /// Creates the disk-backed hooks.
  ///
  /// The `customCaOperations` argument substitutes the native operations
  /// inside the worker in tests.
  const DiskFiles({this._customCaOperations});

  final CaFileOperations? _customCaOperations;

  @override
  Future<FileInfo> stat(String path) async {
    final stat = await FileStat.stat(path);
    return FileInfo(type: stat.type, mode: stat.mode, size: stat.size);
  }

  @override
  Stream<List<int>> open(String path, int maxBytes) =>
      File(path).openRead(0, maxBytes);

  @override
  Future<Uint8List> readCustomCa(String path, int maxBytes) {
    final operations = _customCaOperations;
    return Isolate.run(
      () => readCustomCaFile(path, maxBytes, operations: operations),
    );
  }
}
