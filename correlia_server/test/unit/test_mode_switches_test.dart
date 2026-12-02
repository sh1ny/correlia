import 'dart:async';
import 'dart:io';

import 'package:correlia_server/src/runtime/test_mode_switches.dart';
import 'package:test/test.dart';

const _env = {
  'CORRELIA_TEST_ROOT_LOCK': '/tmp/root/owner.lock',
  'CORRELIA_TEST_ROOT_LOCK_TIMEOUT': '30',
  'CORRELIA_TEST_STOP_PROBE': '1',
  'CORRELIA_TEST_STOP_GATE': '/tmp/root/stop.gate',
  'CORRELIA_TEST_PORT_START_GATE': '/tmp/root/port.gate',
  'CORRELIA_TEST_SUBSYSTEM_START_GATE': '/tmp/root/subsystem.gate',
  'CORRELIA_TEST_FAIL_START_GATE': '1',
};

void main() {
  group('TestModeSwitches', () {
    for (final mode in ['development', 'staging', 'production']) {
      test('are ignored in run mode $mode', () {
        final switches = TestModeSwitches.fromEnvironment(mode, _env);
        expect(switches.rootLock, isNull);
        expect(switches.stopProbe, isFalse);
        expect(switches.stopGate, isNull);
        expect(switches.portStartGate, isNull);
        expect(switches.subsystemStartGate, isNull);
        expect(switches.failStartGate, isFalse);
      });
    }

    test('are read in run mode test', () {
      final switches = TestModeSwitches.fromEnvironment('test', _env);
      expect(switches.rootLock, '/tmp/root/owner.lock');
      expect(switches.rootLockTimeout, const Duration(seconds: 30));
      expect(switches.stopProbe, isTrue);
      expect(switches.stopGate, '/tmp/root/stop.gate');
      expect(switches.portStartGate, '/tmp/root/port.gate');
      expect(switches.subsystemStartGate, '/tmp/root/subsystem.gate');
      expect(switches.failStartGate, isTrue);
    });

    test('stop probe needs the value 1', () {
      final switches = TestModeSwitches.fromEnvironment('test', {
        'CORRELIA_TEST_STOP_PROBE': 'true',
      });
      expect(switches.stopProbe, isFalse);
    });
  });

  group('acquireRootLock', () {
    test('holds a lock on the file', () async {
      final dir = Directory.systemTemp.createTempSync('correlia_lock_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/owner.lock';
      final held = await acquireRootLock(path, const Duration(seconds: 5));
      expect(File(path).existsSync(), isTrue);
      await held.close();
    });

    test('a timeout names the root and the lock', () async {
      final dir = Directory.systemTemp.createTempSync('correlia_lock_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final never = Completer<void>();
      await expectLater(
        acquireRootLock(
          '${dir.path}/owner.lock',
          const Duration(milliseconds: 20),
          lock: (_) => never.future,
        ),
        throwsA(
          isA<RootLockTimeout>().having(
            (e) => e.toString(),
            'message',
            allOf(contains(dir.path), contains('owner.lock')),
          ),
        ),
      );
    });
  });
}
