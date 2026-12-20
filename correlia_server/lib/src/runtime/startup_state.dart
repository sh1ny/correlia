import 'package:serverpod/serverpod.dart';

/// What `/startupz` needs to know beyond Serverpod's own `start()` check.
///
/// Serverpod's startup indicator passes as soon as `start()` returns, which is
/// before the role's subsystems have started and before the shutdown callback
/// exists. This state is ready only when both are true.
final class StartupState {
  /// Whether the single shutdown callback has been registered.
  bool shutdownCallbackRegistered = false;

  /// Whether every subsystem of the role has started.
  bool subsystemsStarted = false;

  /// The start check that holds the process not ready, such as
  /// `console_origin_port`, or null.
  String? blockedBy;

  /// Whether every subsystem started and the process is ready to be
  /// stopped. Webhook admission waits only for this; a start check such as
  /// `console_origin_port` does not hold it (D14).
  bool get isStarted => shutdownCallbackRegistered && subsystemsStarted;

  /// Whether the process is ready to serve and ready to be stopped.
  bool get isReady => isStarted && blockedBy == null;
}

/// The Correlia startup indicator, added through
/// `HealthConfig.additionalStartupIndicators`.
final class CorreliaStartupIndicator extends HealthIndicator<bool> {
  /// Creates an indicator reading [state].
  const CorreliaStartupIndicator(this.state);

  /// The state this indicator reports.
  final StartupState state;

  @override
  String get name => 'correlia:startup';

  @override
  Future<HealthCheckResult> check() async => state.isReady
      ? pass(observedValue: true)
      : fail(
          observedValue: false,
          output: switch (state) {
            StartupState(:final String blockedBy) => blockedBy,
            StartupState(shutdownCallbackRegistered: false) =>
              'shutdown callback is not registered yet',
            _ => 'subsystems are still starting',
          },
        );
}

/// Checks the shared disk watermark without affecting liveness or startup.
final class CorreliaStorageIndicator extends HealthIndicator<bool> {
  /// Uses the same sampled condition as webhook and pull admission.
  const CorreliaStorageIndicator(this._underPressure);

  final Future<bool> Function() _underPressure;

  @override
  String get name => 'correlia:storage';

  @override
  Future<HealthCheckResult> check() async {
    try {
      return await _underPressure()
          ? fail(
              observedValue: false,
              output: 'database storage watermark reached',
            )
          : pass(observedValue: true);
    } catch (_) {
      return fail(
        observedValue: false,
        output: 'database storage sample unavailable',
      );
    }
  }
}

/// The access checks of an api or all process (D24, D29): the key, the
/// console origin and first-admin setup.
final class CorreliaAccessIndicator extends HealthIndicator<bool> {
  /// Creates an indicator reading the unmet check from [unmet].
  const CorreliaAccessIndicator(this._unmet);

  final String? Function() _unmet;

  @override
  String get name => 'correlia:access';

  @override
  Future<HealthCheckResult> check() async => switch (_unmet()) {
    null => pass(observedValue: true),
    final check => fail(observedValue: false, output: check),
  };
}

/// The health checks of a Correlia process: the startup state, and for an
/// api or all process the access checks ([access], the unmet access check)
/// and the storage watermark ([underPressure]).
///
/// Serverpod keeps each indicator's result for `cacheTtl` by its name. A
/// probe just before the process logs "Ready to serve" would then answer
/// the next probe with the old failure, so nothing is kept: every probe
/// reads the state as it is. A probe in flight is still shared.
HealthConfig correliaHealthConfig({
  required StartupState startup,
  String? Function()? access,
  Future<bool> Function()? underPressure,
}) => HealthConfig(
  cacheTtl: Duration.zero,
  additionalStartupIndicators: [
    CorreliaStartupIndicator(startup),
    if (access != null) CorreliaAccessIndicator(access),
  ],
  additionalReadinessIndicators: [
    // A start check that holds the process also holds readiness (D14).
    CorreliaStartupIndicator(startup),
    if (access != null) CorreliaAccessIndicator(access),
    if (underPressure != null) CorreliaStorageIndicator(underPressure),
  ],
);
