import 'dart:io';

import 'package:correlia_server/server.dart' show run;
import 'package:correlia_server/src/runtime/demo_lifecycle.dart';
import 'package:correlia_server/src/runtime/role_runtime.dart';
import 'package:serverpod_shared/log.dart' as framework;

import 'bind_observer.dart';

/// The private development entry point. The launcher binds it to a run.
Future<void> main(List<String> args) async {
  if (args case [
    final helper,
    final base,
    final id,
    final attempt,
    final api,
    final web,
    final insights,
    final role,
  ]) {
    await run(
      ['--mode', 'development', '--apply-migrations', role],
      demo: _Lifecycle(helper, base, id, attempt, {
        int.parse(api): 'Server',
        int.parse(web): 'Web Server',
        int.parse(insights): 'Service Server',
      }),
    );
    return;
  }
  stderr.writeln(
    'The private demo server requires its launch identity and ports.',
  );
  exitCode = 2;
}

final class _Lifecycle implements DemoLifecycle {
  _Lifecycle(this._helper, this._base, this._id, this._attempt, this._ports);

  final String _helper;
  final String _base;
  final String _id;
  final String _attempt;
  final Map<int, String> _ports;
  final _observer = BindRollbackObserver(framework.log, framework.logWriter);
  BindFault? _fault;
  String? _witness;

  @override
  Directory get serverDirectory => Directory.current;

  @override
  BindRollbackObserver get diagnostics => _observer;

  @override
  Future<void> beforeShutdown(StartResult start) async {
    if (start case StartFailed(component: 'serverpod', :final error)) {
      _fault = await _observer.startupFailure(error, _ports);
      if (_fault?.verifiesCachedError == true) {
        _witness = await _evidence('witness');
      }
    }
  }

  @override
  Future<void> afterShutdown(
    Object? shutdownError, {
    required bool intentional,
  }) async {
    try {
      if (shutdownError == null) {
        await _evidence(intentional ? 'clean-intentional' : 'clean', [
          if (_fault case final BindFault fault) '${fault.port}',
        ]);
      } else if ((_fault, _witness) case (
        final BindFault fault,
        final String witness,
      )) {
        if (await _observer.cachedShutdownError(fault, shutdownError)) {
          await _evidence('rollback', ['${fault.port}', witness]);
        }
      }
    } finally {
      _observer.detach();
    }
  }

  Future<String> _evidence(
    String action, [
    List<String> args = const [],
  ]) async {
    final result = await Process.run('/usr/bin/python3', [
      '-I',
      '-S',
      '-B',
      _helper,
      'server-evidence',
      action,
      _base,
      _id,
      _attempt,
      ...args,
    ]);
    if (result.exitCode != 0) {
      throw StateError('Server attempt $_attempt $action: ${result.stderr}');
    }
    return (result.stdout as String).trim();
  }
}
