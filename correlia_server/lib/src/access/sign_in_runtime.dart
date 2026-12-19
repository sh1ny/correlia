/// The sign-in service of an api or all process.
library;

import 'package:serverpod/serverpod.dart';

import 'access_pools.dart';
import 'session_manager.dart';
import 'sign_in_codes.dart';
import 'sign_out.dart';

/// Finds the [SignInService] of a Serverpod instance.
abstract final class SignInRuntime {
  static final _services = Expando<SignInService>('correlia sign-in');

  /// Registers [service] for [pod].
  static void attach(Serverpod pod, SignInService service) =>
      _services[pod] = service;

  /// The service of [pod], or null on a worker or before startup.
  static SignInService? of(Serverpod pod) => _services[pod];

  static final _signOuts = Expando<SignOutService>('correlia sign-out');

  /// Registers [service] as [pod]'s sign-out.
  static void attachSignOut(Serverpod pod, SignOutService service) =>
      _signOuts[pod] = service;

  /// The sign-out of [pod], or null on a worker or before startup.
  static SignOutService? signOutOf(Serverpod pod) => _signOuts[pod];

  static final _sessions = Expando<SessionManager>('correlia sessions');

  /// Registers [manager] as [pod]'s session manager.
  static void attachSessions(Serverpod pod, SessionManager manager) =>
      _sessions[pod] = manager;

  /// The session manager of [pod], or null on a worker or before startup.
  static SessionManager? sessionsOf(Serverpod pod) => _sessions[pod];

  static final _pools = Expando<AccessPools>('correlia access pools');

  /// Registers [pools] as [pod]'s own connections (D28).
  static void attachPools(Serverpod pod, AccessPools pools) =>
      _pools[pod] = pools;

  /// The own connections of [pod], or null on a worker or before startup.
  static AccessPools? poolsOf(Serverpod pod) => _pools[pod];
}
