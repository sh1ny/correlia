/// The sign-in service of an api or all process.
library;

import 'package:serverpod/serverpod.dart';

import 'sign_in_codes.dart';

/// Finds the [SignInService] of a Serverpod instance.
abstract final class SignInRuntime {
  static final _services = Expando<SignInService>('correlia sign-in');

  /// Registers [service] for [pod].
  static void attach(Serverpod pod, SignInService service) =>
      _services[pod] = service;

  /// The service of [pod], or null on a worker or before startup.
  static SignInService? of(Serverpod pod) => _services[pod];
}
