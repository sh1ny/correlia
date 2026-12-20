/// What the guarded dispatch decided for a call, read by method bodies.
library;

import 'package:serverpod/serverpod.dart';

import 'access_check.dart';

/// The caller and scope the access step allowed for one call (D19).
///
/// Method bodies read their caller from here, never from request headers.
final class AccessGrant {
  const AccessGrant._(this.caller, this.scope);

  static final _grants = Expando<AccessGrant>('correlia access grant');

  /// Records that [session]'s call runs as [caller] within [scope].
  static void record(Session session, Caller caller, ResourceScope scope) {
    _grants[session] = AccessGrant._(caller, scope);
  }

  /// The grant of [session]'s call, or null for a call that did not pass the
  /// guarded dispatch, such as a test that builds the endpoints directly.
  static AccessGrant? of(Session session) => _grants[session];

  /// The scope of a call without a grant in the test run mode, set only by
  /// in-process tests that build the endpoints without the guarded dispatch.
  static ResourceScope? fallbackForTest;

  /// Who is calling.
  final Caller caller;

  /// What incident-family code may show and change.
  final ResourceScope scope;
}

/// The scope of [session]'s call: its grant's, or for a call that did not
/// pass the guarded dispatch, which is judged as before, the scope all.
///
/// In the test run mode, such a call takes [AccessGrant.fallbackForTest]
/// when a test set it.
ResourceScope scopeOf(Session session) =>
    AccessGrant.of(session)?.scope ??
    (session.serverpod.runMode == 'test'
        ? AccessGrant.fallbackForTest
        : null) ??
    ResourceScope.all;
