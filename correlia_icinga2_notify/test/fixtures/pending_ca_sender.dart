import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:correlia_icinga2_notify/correlia_icinga2_notify.dart';
import 'package:correlia_icinga2_notify/src/custom_ca_file.dart';
import 'package:ffi/ffi.dart';

import '../../bin/main.dart' show exitWithSenderResult;
import '../manual_deadline.dart';
import '../sender_test.dart' show argv;

final class _PendingRead implements CaFileOperations {
  _PendingRead(this.started);

  final SendPort started;
  late int _writeFd;
  static final _libc = DynamicLibrary.process();
  static final _pipe = _libc
      .lookupFunction<Int Function(Pointer<Int>), int Function(Pointer<Int>)>(
        'pipe',
      );
  static final _read = _libc
      .lookupFunction<
        IntPtr Function(Int, Pointer<Uint8>, Size),
        int Function(int, Pointer<Uint8>, int)
      >('read');
  static final _close = _libc
      .lookupFunction<Int Function(Int), int Function(int)>(
        'close',
      );

  @override
  int open(String path) {
    final fds = malloc<Int>(2);
    try {
      if (_pipe(fds) != 0) throw StateError('Could not create the test pipe.');
      _writeFd = fds[1];
      return fds[0];
    } finally {
      malloc.free(fds);
    }
  }

  @override
  ({int mode, int size}) stat(int fd) => (mode: 0x81a4, size: 1);

  @override
  int read(int fd, Pointer<Uint8> buffer, int length) {
    // Keep the write end open with no bytes in it. Only process exit
    // should end this read.
    final thread = Link('/proc/thread-self').targetSync();
    started.send(('/proc/$thread/syscall', fd));
    _read(fd, buffer, 1);
    throw StateError('The pending native read returned.');
  }

  @override
  void close(int fd) {
    _close(fd);
    _close(_writeFd);
  }
}

Future<void> _waitForNativeRead(String syscallPath, int descriptor) async {
  final readNumber = Abi.current() == Abi.linuxArm64 ? 63 : 0;
  final syscall = File(syscallPath);
  // The worker has reached the read call site. Do not fire the deadline
  // until the kernel confirms it is blocked on the pipe's read descriptor.
  while (true) {
    final fields = (await syscall.readAsString()).split(' ');
    if (fields.length > 1 &&
        int.tryParse(fields[0]) == readNumber &&
        int.tryParse(fields[1]) == descriptor) {
      return;
    }
  }
}

Future<void> main(List<String> args) async {
  final started = ReceivePort();
  final pending = started.first;
  final ready = started.sendPort;
  final timer = ManualDeadline(const Duration(minutes: 2));
  final delivery = timer.hold(
    () => exitWithSenderResult(
      runSender(
        argv(
          baseUrl: args[0],
          over: {'--ca-file': '/creds/ca', '--token-file': args[1]},
        ),
        deadline: timer.duration,
        environmentIsEmpty: () => true,
        files: DiskFiles(customCaOperations: _PendingRead(ready)),
      ),
    ),
  );
  final (syscallPath, descriptor) = await pending as (String, int);
  await _waitForNativeRead(syscallPath, descriptor);
  timer.fire();
  await delivery;
}
