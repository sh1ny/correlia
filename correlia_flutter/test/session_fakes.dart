import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/console_session.dart';
import 'package:serverpod_auth_core_flutter/serverpod_auth_core_flutter.dart';

/// A server answer about [email].
CurrentPerson person(
  String email, {
  PersonRole role = PersonRole.viewer,
}) => CurrentPerson(
  id: UuidValue.fromString('5cb8d1a0-9d2f-4c80-9d0c-4d1e6a3f7b11'),
  email: email,
  role: role,
);

/// The masked result of an accepted code.
AuthSuccess accepted() => AuthSuccess(
  authStrategy: 'session',
  token: '',
  authUserId: UuidValue.fromString('5cb8d1a0-9d2f-4c80-9d0c-4d1e6a3f7b11'),
  scopeNames: const {},
);

/// The answer for a missing, expired or revoked cookie.
final noSession = ServerpodClientUnauthorized();

/// A call that never got an answer.
const lostReply = ServerpodClientNetworkException('connection closed');

/// Records every call and lets a test decide when and how each one ends.
///
/// Calls finish at once with their usual answer unless [hold] names them.
final class FakeSessionApi implements SessionApi {
  FakeSessionApi({this.who});

  /// The person the server knows this browser's cookie for.
  CurrentPerson? who;

  /// Failures by method name, thrown until removed.
  final failures = <String, Object>{};

  /// Whether the server confirms a sign-out.
  bool signOutConfirmed = true;

  /// Every call with its arguments, in order.
  final calls = <String>[];

  /// The sign-in metadata this browser keeps.
  AuthSuccess? stored;
  final _held = <String, Completer<void>>{};

  /// Makes the next call of [method] wait until the returned handle completes.
  Completer<void> hold(String method) => _held[method] = Completer<void>();

  /// How often [method] was called.
  int count(String method) =>
      calls.where((call) => call.split(' ').first == method).length;

  Future<T> _call<T>(
    String method,
    T Function() answer, [
    List<String> arguments = const [],
  ]) async {
    calls.add([method, ...arguments].join(' '));
    // The server decides its answer when the call arrives, not when it returns.
    final result = Future.sync(
      () => switch (failures[method]) {
        final failure? => throw failure,
        null => answer(),
      },
    )..ignore();
    await _held.remove(method)?.future;
    return result;
  }

  @override
  Future<void> restore() => _call('restore', () {});

  @override
  Future<void> store(AuthSuccess? result) =>
      _call(result == null ? 'clear' : 'store', () => stored = result);

  @override
  Future<CurrentPerson> currentPerson() =>
      _call('currentPerson', () => who ?? (throw noSession));

  @override
  Future<void> requestCode(String address) =>
      _call('requestCode', () {}, [address]);

  @override
  Future<AuthSuccess> signIn(String address, String code) =>
      _call('signIn', accepted, [address, code]);

  @override
  Future<void> requestFirstAdminCode(String token, String address) =>
      _call('requestFirstAdminCode', () {}, [token, address]);

  @override
  Future<AuthSuccess> claim(String token, String address, String code) =>
      _call('claim', accepted, [token, address, code]);

  @override
  Future<bool> signOutDevice() => _call('signOutDevice', () {
    if (signOutConfirmed) who = null;
    stored = null;
    return signOutConfirmed;
  });
}
