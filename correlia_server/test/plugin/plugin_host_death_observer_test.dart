import 'dart:async';

import 'package:test/test.dart';

import 'support/plugin_host_death_observer.dart';
import 'support/plugin_process_identity.dart';
import 'support/plugin_process_listing.dart';

void main() {
  const pollIn = 1;
  const pollHup = 0x10;
  final plugin = PluginProcessIdentity(pid: 42, startTime: 100);

  PluginProcessSnapshot snapshot(String state, {int startTime = 100}) =>
      PluginProcessSnapshot(
        identity: PluginProcessIdentity(pid: plugin.pid, startTime: startTime),
        parentPid: 1,
        state: state,
      );

  bool confirms(int events, PluginProcessSnapshot? sampled) =>
      confirmsWatchedPluginExit(plugin, events, sampled);

  for (final state in ['Z', 'X']) {
    test('accepts a confirmed exact child in state $state', () {
      expect(confirms(pollIn, snapshot(state)), isTrue);
    });
    test('rejects a reused PID in state $state', () {
      expect(confirms(pollIn, snapshot(state, startTime: 101)), isFalse);
    });
  }

  test('accepts an absent entry after the pidfd signals exit', () {
    expect(confirms(pollIn | pollHup, null), isTrue);
  });

  for (final state in ['R', 'S']) {
    test('rejects a live child in state $state despite a readable pidfd', () {
      expect(confirms(pollIn, snapshot(state)), isFalse);
    });
  }

  test('rejects state X without a readable pidfd', () {
    expect(confirms(0, snapshot('X')), isFalse);
    expect(confirms(pollHup, snapshot('X')), isFalse);
  });

  test('rejects an absent entry without a readable pidfd', () {
    expect(confirms(0, null), isFalse);
  });

  test('an exact exit without a valid stdin EOF marker fails proof', () {
    for (final marker in [null, 'stdin-eof', 'stdin-eof\nnot-stdin-eof\n']) {
      expect(() => requireStdinEofMarker(marker), throwsA(isA<StateError>()));
    }
    expect(requireStdinEofMarker('stdin-eof\n'), 'stdin-eof\n');
  });

  test('an expired guard still accepts an observed exit', () {
    final budget = remainingProofWait(
      const Duration(minutes: 2),
      const Duration(minutes: 3),
    );
    expect(budget, Duration.zero);
    requireWatchedPidfdObservation(pollIn, null, budget);
    expect(confirms(pollIn, null), isTrue);
  });

  test('an empty pidfd poll reports an explicit hang', () {
    expect(
      () => requireWatchedPidfdObservation(0, snapshot('S'), Duration.zero),
      throwsA(
        isA<TimeoutException>()
            .having((error) => error.duration, 'wait budget', Duration.zero)
            .having((error) => error.message, 'reason', contains('pidfd exit')),
      ),
    );
  });
}
