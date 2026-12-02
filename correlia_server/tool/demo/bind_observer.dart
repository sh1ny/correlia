import 'dart:io';

import 'package:serverpod/serverpod.dart'
    show
        DiagnosticEvent,
        DiagnosticEventContext,
        DiagnosticEventHandler,
        ExceptionEvent,
        OriginSpace;
import 'package:serverpod_shared/log.dart' as framework;
import 'package:serverpod_shared/serverpod_shared.dart' show ExitException;

const _startExit =
    'Failed to start the Serverpod servers, see logs for details.';
const _addressInUse = 98;

/// The selected listener which failed before Serverpod finished starting.
final class BindFault {
  const BindFault._(
    this.port,
    this._task,
    this._error,
    this.verifiesCachedError,
  );

  /// The failed address's selected port.
  final int port;
  final String _task;
  final SocketException _error;

  /// Whether Serverpod exposed the typed error in the ordered log chain.
  final bool verifiesCachedError;
}

/// Proof of the cached bind error in the pinned Serverpod's own log chain.
///
/// This does not prove that the private postmaster or any writer stopped.
/// The separate run ownership checks must also pass before retrying.
final class BindRollbackObserver extends framework.LogWriter
    implements DiagnosticEventHandler {
  /// Attaches before startup and stays attached until teardown finishes.
  BindRollbackObserver(this._logger, this._writers) {
    _writers.add(this);
  }

  final framework.Log _logger;
  final framework.MultiLogWriter _writers;
  final _errors = <framework.LogEntry>[];
  ExceptionEvent? _reportedBind;
  framework.LogEntry? _barrier;
  bool _observedBarrier = false;

  /// Removes only this attempt's writer from the framework chain.
  void detach() => _writers.remove(this);

  /// Checks the typed startup failure and takes the teardown boundary.
  /// [listeners] maps selected ports to Serverpod request-stop task names.
  Future<BindFault?> startupFailure(
    Object? error,
    Map<int, String> listeners,
  ) async {
    if (error is! ExitException ||
        error.exitCode != 1 ||
        error.message != _startExit ||
        !await _drain('startup') ||
        _errors.length != 1) {
      return null;
    }
    final entry = _errors.single;
    if (entry.error case final SocketException socket
        when socket.osError?.errorCode == _addressInUse &&
            entry.message == _bindMessage(socket.port)) {
      if ((socket.port, listeners[socket.port]) case (
        final int port,
        final String task,
      )) {
        _errors.clear();
        return BindFault._(port, task, socket, true);
      }
    }
    // WebServer formats its log with no exception object. The pinned
    // diagnostic dispatcher queues the original event before start returns.
    // Only the ordinary successful-shutdown path may use this observation.
    if (entry.error == null && entry.message.startsWith('WebServer: ')) {
      await Future<void>(() {});
      if (_reportedBind
          case ExceptionEvent(
            exception: final SocketException socket,
            :final message,
          )
          when _errors.length == 1 &&
              socket.osError?.errorCode == _addressInUse &&
              message == _bindMessage(socket.port) &&
              entry.message == 'WebServer: $message $socket') {
        if (socket.port case final int port
            when listeners[port] == 'Web Server') {
          return BindFault._(port, 'Web Server', socket, false);
        }
      }
    }
    return null;
  }

  /// Whether this was the sole teardown error and is the same exception object.
  Future<bool> cachedShutdownError(BindFault fault, Object? error) async =>
      identical(error, fault._error) &&
      fault.verifiesCachedError &&
      await _drain('shutdown') &&
      _errors.length == 1 &&
      _errors.single.message ==
          'Error in request receiving shutdown "${fault._task}"' &&
      identical(_errors.single.error, fault._error);

  Future<bool> _drain(String phase) async {
    final marker = framework.LogEntry(
      time: DateTime.now(),
      level: framework.LogLevel.info,
      message: 'demo: checked the $phase log observation',
      scope: _logger.currentScope,
    );
    _barrier = marker;
    _observedBarrier = false;
    _logger(framework.LogLevel.info, () => marker);
    try {
      await _logger.flush();
      return _observedBarrier;
    } catch (_) {
      // A broken log observation can never authorize retry. The caller still
      // reports and preserves the original lifecycle failure.
      return false;
    } finally {
      _barrier = null;
    }
  }

  @override
  void handleEvent(
    DiagnosticEvent event, {
    required OriginSpace space,
    required DiagnosticEventContext context,
  }) {
    if (event case final ExceptionEvent report
        when space == OriginSpace.framework &&
            report.exception is SocketException) {
      _reportedBind = report;
    }
  }

  @override
  Future<void> log(framework.LogEntry entry) async {
    if (identical(entry, _barrier)) _observedBarrier = true;
    if (entry.level == framework.LogLevel.error && _errors.length < 2) {
      _errors.add(entry);
    }
  }

  @override
  Future<void> openScope(framework.LogScope scope) async {}

  @override
  Future<void> closeScope(
    framework.LogScope scope, {
    required bool success,
    required Duration duration,
    Object? error,
    StackTrace? stackTrace,
  }) async {}

  @override
  Future<void> close() async => detach();
}

String _bindMessage(int? port) =>
    'Failed to bind socket, port $port may already be in use.';
