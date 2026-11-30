import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'failure.dart';

const _unreadable = SenderExit.config('unreadable --ca-file');
const _tooLarge = SenderExit.config('too_large --ca-file');
const _fileTypeMask = 0xf000;
const _regularFile = 0x8000;
const _groupOrOtherWrite = 0x12;

/// Linux file operations used by the configured CA reader.
abstract interface class CaFileOperations {
  /// Opens [path] read-only, or returns a negative value on failure.
  int open(String path);

  /// Returns metadata for [fd], or `null` on failure.
  ({int mode, int size})? stat(int fd);

  /// Reads up to [length] bytes into [buffer], returning a count or an error.
  int read(int fd, Pointer<Uint8> buffer, int length);

  /// Releases [fd].
  void close(int fd);
}

/// Runs a configured CA read outside the sender's isolate.
Future<Uint8List> readCaInWorker(FutureOr<Uint8List> Function() read) =>
    Isolate.run(read);

/// Checks and reads the configured CA on one descriptor.
Uint8List readCustomCaFile(
  String path,
  int maxBytes, {
  CaFileOperations operations = const _LinuxCaFileOperations(),
}) {
  final fd = operations.open(path);
  if (fd < 0) throw _unreadable;
  try {
    final metadata = operations.stat(fd);
    if (metadata == null) throw _unreadable;
    final (:mode, :size) = metadata;
    if (mode & _fileTypeMask != _regularFile) {
      throw const SenderExit.config('not_regular --ca-file');
    }
    if (mode & _groupOrOtherWrite != 0) {
      throw const SenderExit.config('ca_mode --ca-file');
    }
    if (size > maxBytes) throw _tooLarge;

    final capacity = maxBytes + 1;
    final buffer = malloc<Uint8>(capacity);
    try {
      var length = 0;
      while (length < capacity) {
        final count = operations.read(fd, buffer + length, capacity - length);
        if (count < 0) throw _unreadable;
        if (count == 0) return Uint8List.fromList(buffer.asTypedList(length));
        length += count;
      }
      throw _tooLarge;
    } finally {
      malloc.free(buffer);
    }
  } finally {
    operations.close(fd);
  }
}

final class _LinuxCaFileOperations implements CaFileOperations {
  const _LinuxCaFileOperations();

  // O_RDONLY | O_NOCTTY | O_NONBLOCK | O_CLOEXEC on Linux x64 and arm64.
  static const _openFlags = 0x100 | 0x800 | 0x80000;
  static final _libc = DynamicLibrary.process();
  // Keep the blocking calls non-leaf (the lookupFunction default).
  static final _open = _libc
      .lookupFunction<
        Int Function(Pointer<Utf8>, Int, VarArgs<(UnsignedInt,)>),
        int Function(Pointer<Utf8>, int, int)
      >('open');
  static final _syscall = _libc
      .lookupFunction<
        Long Function(Long, VarArgs<(Int, Pointer<Void>)>),
        int Function(int, int, Pointer<Void>)
      >('syscall');
  static final _read = _libc
      .lookupFunction<
        IntPtr Function(Int, Pointer<Uint8>, Size),
        int Function(int, Pointer<Uint8>, int)
      >('read');
  static final _close = _libc
      .lookupFunction<Int Function(Int), int Function(int)>(
        'close',
      );

  // Kernel fstat numbers and stat layouts, not libc's struct stat layouts.
  // st_size is at byte 48 on both architectures.
  static final _statLayout = switch (Abi.current()) {
    Abi.linuxX64 => (5, 144, 24),
    Abi.linuxArm64 => (80, 128, 16),
    _ => throw UnsupportedError('Expected Linux x64 or arm64'),
  };

  @override
  int open(String path) {
    final nativePath = path.toNativeUtf8(allocator: malloc);
    try {
      return _open(nativePath, _openFlags, 0);
    } finally {
      malloc.free(nativePath);
    }
  }

  @override
  ({int mode, int size})? stat(int fd) {
    final (number, bytes, modeOffset) = _statLayout;
    final buffer = malloc<Uint8>(bytes);
    try {
      if (_syscall(number, fd, buffer.cast()) != 0) return null;
      return (
        mode: (buffer + modeOffset).cast<Uint32>().value,
        size: (buffer + 48).cast<Int64>().value,
      );
    } finally {
      malloc.free(buffer);
    }
  }

  @override
  int read(int fd, Pointer<Uint8> buffer, int length) =>
      _read(fd, buffer, length);

  @override
  void close(int fd) {
    _close(fd);
  }
}
