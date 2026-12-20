/// Access check doubles that hand a caller a chosen scope (D9).
///
/// Production builds only the scopes `all` and `none`. Tests that need part
/// of a pair in scope use [SetScope], defined in the test tree only.
library;

import 'package:correlia_server/src/access/access_check.dart';
import 'package:correlia_server/src/access/access_rules.dart';

/// A check that allows every call within [scope].
final class ScopeCheck implements AccessCheck {
  /// Allows with [scope].
  const ScopeCheck(this.scope);

  /// The scope every allow carries.
  final ResourceScope scope;

  @override
  AccessDecision decide(
    Caller caller,
    AccessAction action,
    AccessResource resource,
  ) => Allowed(scope);
}

/// A scope that covers a fixed set of incident ids.
final class SetScope implements ResourceScope {
  /// Covers [ids].
  const SetScope(this.ids);

  /// The covered incident ids.
  final Set<int> ids;

  @override
  bool get isAll => false;

  @override
  bool covers(int incidentId) => ids.contains(incidentId);
}

/// The scope [check] gives a signed-in admin calling [method], as the
/// guarded dispatch passes it to the method body.
ResourceScope grantedScope(AccessCheck check, String method) {
  const admin = PersonCaller(
    personId: 1,
    sessionId: 1,
    handle: 'scope-double',
    role: PersonRole.admin,
  );
  return switch (check.decide(
    admin,
    AccessAction(method, methodAccess[method]!),
    const AccessResource.method(),
  )) {
    Allowed(:final scope) => scope,
    Refused(:final reason) => throw StateError('refused: $reason'),
  };
}
