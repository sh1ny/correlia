import 'dart:io';

import 'package:serverpod_shared/log.dart' as framework;
import 'package:serverpod_shared/serverpod_shared.dart' show ExitException;
import 'package:test/test.dart';

import '../../../tool/demo/bind_observer.dart';

const _port = 18080;
const _startMessage =
    'Failed to bind socket, port $_port may already be in use.';
const _stopMessage = 'Error in request receiving shutdown "Server"';

SocketException _socketError({int errno = 98, int port = _port}) =>
    SocketException('bind', osError: OSError('bind error', errno), port: port);

final class _Log extends framework.Log {
  _Log(super.writer);

  bool failFlush = false;

  @override
  Future<void> flush() async {
    await super.flush();
    if (failFlush) throw StateError('failed framework log flush');
  }
}

void main() {
  late framework.MultiLogWriter writers;
  late _Log logger;
  late BindRollbackObserver observer;
  final failedStart = ExitException(
    1,
    'Failed to start the Serverpod servers, see logs for details.',
  );
  const ports = {_port: 'Server'};

  setUp(() {
    writers = framework.MultiLogWriter([]);
    logger = _Log(writers);
    observer = BindRollbackObserver(logger, writers);
  });

  tearDown(() => observer.detach());

  test(
    'Identical pre-ready listener error qualifies for process proof',
    () async {
      final error = _socketError();
      logger.error(_startMessage, error: error);
      final bind = await observer.startupFailure(failedStart, ports);
      expect(bind?.port, _port);
      logger.error(_stopMessage, error: error);
      expect(await observer.cachedShutdownError(bind!, error), isTrue);
    },
  );

  for (final (label, error) in [
    ('different errno', _socketError(errno: 13)),
    ('different port', _socketError(port: 18081)),
  ]) {
    test('A startup bind fault with $label cannot authorize reuse', () async {
      logger.error(_startMessage, error: error);
      expect(await observer.startupFailure(failedStart, ports), isNull);
    });
  }

  for (final before in [true, false]) {
    test(
      'An unrelated shutdown error ${before ? 'before' : 'after'} the bind report disqualifies it',
      () async {
        final error = _socketError();
        logger.error(_startMessage, error: error);
        final bind = (await observer.startupFailure(failedStart, ports))!;
        if (before) {
          logger.error('Cannot stop service', error: StateError('one'));
        }
        logger.error(_stopMessage, error: error);
        if (!before) {
          logger.error('Cannot close pool', error: StateError('two'));
        }
        // Even if Serverpod's final thrown exception matches, a different task
        // could have failed as well.
        expect(await observer.cachedShutdownError(bind, error), isFalse);
      },
    );
  }

  test(
    'Missing observer attachment cannot qualify a valid startup error',
    () async {
      writers.remove(observer);
      logger.error(_startMessage, error: _socketError());
      expect(await observer.startupFailure(failedStart, ports), isNull);
    },
  );

  test(
    'Lost coverage after the cached report does not qualify as rollback',
    () async {
      final error = _socketError();
      logger.error(_startMessage, error: error);
      final bind = (await observer.startupFailure(failedStart, ports))!;
      logger.error(_stopMessage, error: error);
      await logger.flush();
      writers.remove(observer);
      logger.error('Unobserved shutdown error', error: StateError('missed'));
      expect(await observer.cachedShutdownError(bind, error), isFalse);
    },
  );

  test(
    'Flush failure disqualifies an otherwise matching observation',
    () async {
      final error = _socketError();
      logger.error(_startMessage, error: error);
      final bind = (await observer.startupFailure(failedStart, ports))!;
      logger.error(_stopMessage, error: error);
      logger.failFlush = true;
      expect(await observer.cachedShutdownError(bind, error), isFalse);
    },
  );

  test(
    'An equal-looking but different exception cannot replace the cached error',
    () async {
      final error = _socketError();
      logger.error(_startMessage, error: error);
      final bind = (await observer.startupFailure(failedStart, ports))!;
      logger.error(_stopMessage, error: _socketError());
      expect(await observer.cachedShutdownError(bind, error), isFalse);
    },
  );

  test(
    'The cached error was not the corresponding listener stop failure',
    () async {
      final error = _socketError();
      logger.error(_startMessage, error: error);
      final bind = (await observer.startupFailure(failedStart, ports))!;
      logger.error(
        'Error in request receiving shutdown "Web Server"',
        error: error,
      );
      expect(await observer.cachedShutdownError(bind, error), isFalse);
    },
  );
}
