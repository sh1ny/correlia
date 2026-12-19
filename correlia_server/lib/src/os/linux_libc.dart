import 'dart:ffi';
import 'dart:io';

/// Linux process and filesystem operations share the glibc ABI.
final libc = DynamicLibrary.open('libc.so.6');
final _pidfdOpen = libc
    .lookupFunction<Int32 Function(Int32, Uint32), int Function(int, int)>(
      'pidfd_open',
    );
final _pidfdSend = libc
    .lookupFunction<
      Int32 Function(Int32, Int32, Pointer<Void>, Uint32),
      int Function(int, int, Pointer<Void>, int)
    >('pidfd_send_signal');
final _fdClose = libc.lookupFunction<Int32 Function(Int32), int Function(int)>(
  'close',
);

/// A handle to one process, valid across exec but never reused for another PID.
final class Pidfd {
  Pidfd._(this._fd);

  /// Pins [pid] while the caller still controls its startup gate.
  factory Pidfd.open(int pid) {
    final handle = _pidfdOpen(pid, 0);
    if (handle < 0) throw StateError('Could not pin launcher $pid');
    return Pidfd._(handle);
  }

  int _fd;

  /// Sends [signal] to the pinned process if it still exists.
  void send(ProcessSignal signal) {
    if (_fd >= 0) _pidfdSend(_fd, signal.signalNumber, nullptr, 0);
  }

  /// Releases the handle without signalling its process.
  void close() {
    if (_fd < 0) return;
    _fdClose(_fd);
    _fd = -1;
  }
}
