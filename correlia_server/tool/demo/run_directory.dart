import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:correlia_server/src/runtime/demo_lifecycle.dart'
    show demoStopCommand;
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

const _startupLimit = Duration(seconds: 60);
// The native guard owns five seconds of reaping. Allow its signal handler
// and exit notification to run before treating the guard itself as wedged.
const _guardExitGrace = Duration(seconds: 6);
const _logChunk = 64 * 1024;
const _maxLine = 2 * 1024 * 1024;
const _python = '/usr/bin/python3';

/// Determines how a launched command closes when its parent disappears.
enum DemoLaunchMode {
  /// A one-shot command, reaped together with any adopted descendants.
  guard,

  /// A one-shot command whose own cancellation watches the stdin lease.
  managed,

  /// A guarded server that owns its stdin EOF and writes a clean receipt.
  server,

  /// The broker owns stdin EOF; its guard separately proves all writers exited.
  nats,
}

/// The result of reclaiming private demo directories.
typedef DemoSweep = ({List<String> removed, Map<String, String> retained});

/// The private root and shared lock held for one demo run.
///
/// A child exits 75 if it cannot take the shared lock. It exits 76 before
/// touching run files if the locked root is missing, retired or substituted.
final class DemoRun {
  DemoRun._({
    required this.id,
    required this.directory,
    required this.lockFile,
    required this.retained,
    required this._checkout,
    required this._helper,
    required this._rootIdentity,
    required this._lockIdentity,
    required this._holder,
  });

  /// Allocates a new private root after a bounded sweep.
  static Future<DemoRun> reserve(
    Directory checkout, {
    required File helper,
  }) async {
    final base = checkout.absolute;
    final holder = await _Shim.start(helper, ['reserve', base.path]);
    try {
      final value = jsonDecode(await holder.nextLine());
      if (value case {
        'id': final String id,
        'root': final List<Object?> rootId,
        'lock': final List<Object?> lockId,
        'retained': final Map<String, Object?> retained,
      }) {
        final runtime = p.join(base.path, '.serverpod');
        await holder.cancelMessages();
        return DemoRun._(
          id: id,
          directory: Directory(p.join(runtime, 'demo', id)),
          lockFile: File(p.join(runtime, 'demo-locks', '$id.lock')),
          retained: retained.cast<String, String>(),
          checkout: base,
          helper: helper,
          rootIdentity: rootId,
          lockIdentity: lockId,
          holder: holder,
        );
      }
      throw StateError('Invalid private run identity');
    } catch (_) {
      await holder.stop();
      rethrow;
    }
  }

  /// Safely reclaims idle private roots, optionally only the named run's root.
  static Future<DemoSweep> sweep(
    Directory checkout, {
    required File helper,
    String? id,
  }) async {
    final shim = await _Shim.start(helper, [
      'sweep',
      checkout.absolute.path,
      ?id,
    ]);
    try {
      final value = jsonDecode(await shim.nextLine());
      if (value case {
        'removed': final List<Object?> removed,
        'retained': final Map<String, Object?> retained,
      }) {
        await shim.cancelMessages();
        final status = await shim.exited.timeout(_startupLimit);
        if (status != 0) {
          throw StateError('Demo sweep failed with exit $status');
        }
        return (
          removed: removed.cast<String>(),
          retained: retained.cast<String, String>(),
        );
      }
      throw StateError('Invalid private sweep result');
    } finally {
      await shim.closeInput();
    }
  }

  /// The private run ID, never reused.
  final String id;

  /// The directory containing this run's writable files.
  final Directory directory;

  /// The inode locked by all run writers, never removed by the demo.
  final File lockFile;

  /// The roots left in place during this run's admission sweep.
  final Map<String, String> retained;

  final Directory _checkout;
  final File _helper;
  final List<Object?> _rootIdentity;
  final List<Object?> _lockIdentity;
  final _Shim _holder;

  /// Releases the parent's shared lock after the children are stopped.
  Future<void> release() async {
    await _holder.closeInput();
    if (await _holder.exited.timeout(_startupLimit) != 0) {
      throw StateError('Run $id did not release its shared lock cleanly');
    }
  }

  /// The exact token that must be written by a clean exit for [name].
  String attemptToken(String name) => '$id:$name';

  /// The private, attempt-specific receipt path passed to the target.
  File receipt(String name) =>
      File(p.join(directory.path, 'attempts', '$name.stop'));

  /// Binds the private server entry point to its native launch record.
  List<String> serverArguments(String name) => [
    _helper.absolute.path,
    _checkout.path,
    id,
    name,
  ];

  /// Proves a stopped server attempt and publishes verified rollback, if any.
  ///
  /// Only the exact guard's exit and selected ports may supply final proof.
  Future<({bool clean, int? bindPort, bool intentional})> verifyServerStop(
    String name,
    DemoChild child,
    Iterable<int> ports,
  ) async {
    final server = child.targetIdentity!;
    await child.exited.timeout(_startupLimit);
    final shim = await _Shim.start(_helper, [
      'server-stop',
      _checkout.path,
      id,
      name,
      '${server.pid}',
      '${server.started}',
      for (final port in ports) '$port',
    ]);
    try {
      final result = jsonDecode(await shim.nextLine());
      final status = await shim.exited.timeout(_startupLimit);
      if ((status, result) case (
        0,
        {
          'clean': final bool clean,
          'bindPort': final int? port,
          'intentional': final bool intentional,
        },
      )) {
        return (clean: clean, bindPort: port, intentional: intentional);
      }
      throw StateError('Could not prove shutdown of $name; kept run $id');
    } finally {
      await shim.closeInput();
      await shim.cancelMessages();
    }
  }

  /// Starts a pinned child outside the terminal's foreground process group.
  Future<DemoChild> launch(
    String name,
    DemoLaunchMode mode,
    String executable,
    List<String> arguments, {
    Directory? workingDirectory,
    Map<String, String>? environment,
    Duration startupTimeout = _startupLimit,
  }) async {
    final clock = Stopwatch()..start();
    final shim = await _Shim.start(
      _helper,
      [
        'launch',
        _checkout.path,
        id,
        mode.name,
        name,
        jsonEncode(_lockIdentity),
        jsonEncode(_rootIdentity),
        executable,
        ...arguments,
      ],
      workingDirectory: workingDirectory,
      environment: environment,
      timeout: startupTimeout,
    );
    ({int pid, int started})? target;
    if (mode == DemoLaunchMode.server || mode == DemoLaunchMode.nats) {
      try {
        final value = jsonDecode(
          await shim.nextLine(timeout: startupTimeout - clock.elapsed),
        );
        if (value case {
          'pid': final int pid,
          'started': final int started,
          'attempt': final String token,
        } when pid > 0 && started >= 0 && token == attemptToken(name)) {
          target = (pid: pid, started: started);
        } else {
          throw StateError('Invalid Correlia child process identity');
        }
      } catch (_) {
        await shim.stop(mode: mode);
        rethrow;
      }
    }
    await shim.cancelMessages();
    return DemoChild._(
      shim,
      File(p.join(directory.path, '$name.out')),
      File(p.join(directory.path, '$name.log')),
      target,
      mode,
    );
  }
}

/// A demo child with bounded captured output and an exact signal handle.
final class DemoChild {
  DemoChild._(
    this._shim,
    this.stdoutFile,
    this.stderrFile,
    this.targetIdentity,
    this._mode,
  );

  final _Shim _shim;
  final DemoLaunchMode _mode;

  /// The managed server or broker PID and its Linux start ticks before `exec`.
  final ({int pid, int started})? targetIdentity;

  /// The server or broker PID, or the launcher PID for other commands.
  int get pid => targetIdentity?.pid ?? _shim.process.pid;

  /// The complete process exit code. A guard also reaps its own log drain.
  Future<int> get exited => _shim.exited;

  /// The file holding the bounded captured stdout bytes.
  final File stdoutFile;

  /// The file holding the bounded captured stderr bytes.
  final File stderrFile;

  /// Closes the parent end of the child's stdin pipe once.
  Future<void> closeInput() => _shim.closeInput();

  /// Sends the private stop command before EOF to an exact broker or server.
  Future<void> requestIntentionalStop() => _shim.requestIntentionalStop();

  /// Stops the exact owned child, escalating only through its pinned handle.
  Future<int> stop({Duration grace = const Duration(seconds: 30)}) =>
      _shim.stop(grace: grace, mode: _mode);

  /// Waits for a matching stdout or diagnostic line, without a pipe to the parent.
  Future<String> waitForLine(
    Pattern pattern, {
    bool diagnostic = false,
    Duration timeout = _startupLimit,
    @visibleForTesting Future<void> Function()? afterEmptyReadForTest,
  }) async {
    final deadline = Stopwatch()..start();
    final file = diagnostic ? stderrFile : stdoutFile;
    final line = BytesBuilder(copy: false);
    RandomAccessFile? input;
    var done = false;
    unawaited(exited.then((_) => done = true));
    try {
      while (deadline.elapsed < timeout || done) {
        // A read already in flight can observe EOF just before the log drain
        // appends its last bytes. Only EOF from a read started after exit is final.
        final readingAfterExit = done;
        if (input == null && file.existsSync()) input = await file.open();
        final block = await input?.read(_logChunk);
        if (block != null && block.isNotEmpty) {
          var begin = 0;
          for (var index = 0; index < block.length; index++) {
            if (block[index] != 10) continue;
            line.add(Uint8List.sublistView(block, begin, index));
            if (line.length > _maxLine) {
              throw StateError('Demo child line exceeds the output bound');
            }
            final decoded = utf8.decode(line.takeBytes(), allowMalformed: true);
            if (pattern.allMatches(decoded).isNotEmpty) return decoded;
            begin = index + 1;
          }
          if (begin < block.length) {
            line.add(Uint8List.sublistView(block, begin));
          }
          if (line.length > _maxLine) {
            throw StateError('Demo child line exceeds the output bound');
          }
          continue;
        }
        if (readingAfterExit) break;
        if (afterEmptyReadForTest case final afterEmptyRead?) {
          await afterEmptyRead();
        }
        if (done) continue;
        final left = timeout - deadline.elapsed;
        if (left <= Duration.zero) break;
        const tick = Duration(milliseconds: 25);
        await Future<void>.delayed(left < tick ? left : tick);
      }
      throw StateError('Child $pid did not print $pattern in ${file.path}');
    } finally {
      await input?.close();
    }
  }
}

final class _Shim {
  _Shim(this.process, this._handle, this._messages, this._diagnostics) {
    exited = process.exitCode.whenComplete(_handle.close);
  }

  static Future<_Shim> start(
    File helper,
    List<String> args, {
    Directory? workingDirectory,
    Map<String, String>? environment,
    Duration timeout = _startupLimit,
  }) async {
    final clock = Stopwatch()..start();
    final token = Random.secure().nextInt(1 << 32).toRadixString(16);
    final process = await Process.start(
      _python,
      ['-I', '-S', '-B', helper.absolute.path, token, ...args],
      workingDirectory: workingDirectory?.path,
      environment: environment,
      includeParentEnvironment: environment == null,
    );
    final messages = StreamIterator(
      process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    final diagnostics = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    Future<void> expect(String line) async {
      if (!await messages.moveNext().timeout(timeout - clock.elapsed)) {
        throw StateError(
          'Demo launcher failed before handshake: ${await diagnostics.timeout(timeout - clock.elapsed)}',
        );
      }
      if (messages.current != line) {
        throw StateError('Unexpected demo launcher handshake');
      }
    }

    _Pidfd? handle;
    try {
      await expect('handle $token');
      handle = _Pidfd.open(process.pid);
      process.stdin.writeln(token);
      await process.stdin.flush().timeout(timeout - clock.elapsed);
      await expect('pinned $token');
      return _Shim(process, handle, messages, diagnostics);
    } catch (_) {
      // Without a completed handshake, even a pidfd is not signal authority.
      handle?.close();
      await process.stdin.close();
      await messages.cancel();
      rethrow;
    }
  }

  final Process process;
  final _Pidfd _handle;
  final StreamIterator<String> _messages;
  final Future<String> _diagnostics;
  late final Future<int> exited;
  Future<void>? _closing;

  Future<String> nextLine({Duration timeout = _startupLimit}) async {
    final clock = Stopwatch()..start();
    if (!await _messages.moveNext().timeout(timeout)) {
      throw StateError(
        'Demo ${process.pid}: ${await _diagnostics.timeout(timeout - clock.elapsed)}',
      );
    }
    return _messages.current;
  }

  Future<void> cancelMessages() => _messages.cancel();

  Future<void> requestIntentionalStop() async {
    if (_closing != null) return;
    process.stdin.write(demoStopCommand);
    await process.stdin.flush().timeout(_startupLimit);
  }

  Future<void> closeInput() => _closing ??= _close();

  Future<void> _close() async {
    try {
      await process.stdin.close();
    } on FileSystemException {
      // The exact process exit is authoritative when its pipe is gone.
    }
  }

  Future<int> stop({
    Duration grace = const Duration(seconds: 30),
    DemoLaunchMode? mode,
  }) async {
    await closeInput();
    // A one-shot guard starts reaping when it sees EOF, not when we send it.
    final eofGrace = mode == DemoLaunchMode.guard && grace < _guardExitGrace
        ? _guardExitGrace
        : grace;
    try {
      return await exited.timeout(eofGrace);
    } on TimeoutException {
      final guarded = mode != null && mode != DemoLaunchMode.guard;
      if (guarded) {
        _handle.send(ProcessSignal.sigterm);
        try {
          return await exited.timeout(_guardExitGrace);
        } on TimeoutException {
          // A wedged guard cannot provide writer-stop proof.
        }
      }
      _handle.send(ProcessSignal.sigkill);
      return exited.timeout(Duration(seconds: guarded ? 1 : 5));
    }
  }
}

final _libc = DynamicLibrary.open('libc.so.6');
final _pidfdOpen = _libc
    .lookupFunction<Int32 Function(Int32, Uint32), int Function(int, int)>(
      'pidfd_open',
    );
final _pidfdSend = _libc
    .lookupFunction<
      Int32 Function(Int32, Int32, Pointer<Void>, Uint32),
      int Function(int, int, Pointer<Void>, int)
    >('pidfd_send_signal');
final _fdClose = _libc.lookupFunction<Int32 Function(Int32), int Function(int)>(
  'close',
);

final class _Pidfd {
  _Pidfd._(this._fd);

  factory _Pidfd.open(int pid) {
    final handle = _pidfdOpen(pid, 0);
    if (handle < 0) throw StateError('Demo could not pin launcher $pid');
    return _Pidfd._(handle);
  }

  int _fd;

  void send(ProcessSignal signal) {
    if (_fd >= 0) _pidfdSend(_fd, signal.signalNumber, nullptr, 0);
  }

  void close() {
    if (_fd < 0) return;
    _fdClose(_fd);
    _fd = -1;
  }
}
