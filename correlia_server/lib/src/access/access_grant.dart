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

  /// Who is calling.
  final Caller caller;

  /// What incident-family code may show and change.
  final ResourceScope scope;
}
