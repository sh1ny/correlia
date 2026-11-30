import 'dart:ffi';
import 'dart:math';

import 'package:correlia_icinga2_notify/src/custom_ca_file.dart';
import 'package:correlia_icinga2_notify/src/failure.dart';
import 'package:test/test.dart';

const _path = '/ca.pem';
const _limit = 5;
const _fd = 37;

final class _FileOperations implements CaFileOperations {
  int descriptor = _fd;
  ({int mode, int size})? metadata = (mode: 0x81a4, size: 0);
  List<int> content = [];
  bool failRead = false;
  int consumed = 0;
  final calls = <(String, Object)>[];
  final requested = <int>[];

  @override
  int open(String path) {
    calls.add(('open', path));
    return descriptor;
  }

  @override
  ({int mode, int size})? stat(int fd) {
    calls.add(('stat', fd));
    return metadata;
  }

  @override
  int read(int fd, Pointer<Uint8> buffer, int length) {
    calls.add(('read', fd));
    requested.add(length);
    if (failRead && consumed != 0) return -1;
    // The file can return less than requested without reaching EOF.
    final count = min(2, min(length, content.length - consumed));
    for (var i = 0; i < count; ++i) {
      buffer[i] = content[consumed++];
    }
    return count;
  }

  @override
  void close(int fd) => calls.add(('close', fd));
}

Matcher _configError(String line) => isA<SenderExit>()
    .having((error) => error.code, 'code', 2)
    .having((error) => error.line, 'line', '$line --ca-file');

void main() {
  test('one_open_supplies_metadata_and_the_returned_bytes', () {
    final ops = _FileOperations()..content = [1, 2, 3, 4, 5];
    expect(readCustomCaFile(_path, _limit, operations: ops), ops.content);
    expect(ops.calls, [
      ('open', _path),
      ('stat', _fd),
      ('read', _fd),
      ('read', _fd),
      ('read', _fd),
      ('read', _fd),
      ('close', _fd),
    ]);
  });

  test('metadata_rejection_does_not_read_ca_bytes', () {
    for (final (mode, size, line) in [
      (0x41b6, 6, 'not_regular'), // A directory with both other checks invalid.
      (0x81b6, 6, 'ca_mode'),
      (0x81a4, 6, 'too_large'),
    ]) {
      final ops = _FileOperations()..metadata = (mode: mode, size: size);
      expect(
        () => readCustomCaFile(_path, _limit, operations: ops),
        throwsA(_configError(line)),
      );
      expect(ops.calls, [('open', _path), ('stat', _fd), ('close', _fd)]);
    }
  });

  test('short_reads_stop_at_the_configured_ca_byte_limit', () {
    final ops = _FileOperations()..content = [1, 2, 3, 4, 5, 6, 7];
    expect(
      () => readCustomCaFile(_path, _limit, operations: ops),
      throwsA(_configError('too_large')),
    );
    expect(ops.requested, [6, 4, 2]);
    expect(ops.consumed, 6);
    expect(ops.calls, [
      ('open', _path),
      ('stat', _fd),
      ('read', _fd),
      ('read', _fd),
      ('read', _fd),
      ('close', _fd),
    ]);
  });

  test('descriptor_cleanup_on_open_metadata_and_read_errors', () {
    final failedOpen = _FileOperations()..descriptor = -1;
    final failedStat = _FileOperations()..metadata = null;
    final failedRead = _FileOperations()
      ..content = [1, 2, 3]
      ..failRead = true;
    for (final (ops, calls) in [
      (failedOpen, [('open', _path)]),
      (failedStat, [('open', _path), ('stat', _fd), ('close', _fd)]),
      (
        failedRead,
        [
          ('open', _path),
          ('stat', _fd),
          ('read', _fd),
          ('read', _fd),
          ('close', _fd),
        ],
      ),
    ]) {
      expect(
        () => readCustomCaFile(_path, _limit, operations: ops),
        throwsA(_configError('unreadable')),
      );
      expect(ops.calls, calls);
    }
  });
}
