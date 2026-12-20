/// The one check of caller, action and resource (D9).
library;

import 'access_rules.dart';

/// Who is calling, as the credential step established it.
sealed class Caller {
  const Caller();
}

/// A caller of a public method; nothing about them is known.
final class AnonymousCaller extends Caller {
  /// The caller.
  const AnonymousCaller();
}

/// A signed-in person, from the cookie's live session.
final class PersonCaller extends Caller {
  /// A person with a known [role].
  const PersonCaller({
    required this.personId,
    required this.sessionId,
    required this.handle,
    required this.role,
  });

  /// The person's id.
  final int personId;

  /// The session's id.
  final int sessionId;

  /// The session's public handle.
  final String handle;

  /// The person's stored role.
  final PersonRole role;

  /// The incident operator actor reference of this person.
  String get actorReference => 'person:$personId';
}

/// A machine, from a valid `Authorization` bearer.
final class MachineCaller extends Caller {
  /// The machine [name] from its credential file, with that file's [scope].
  const MachineCaller(this.name, this.scope);

  /// The machine's name in its credential file.
  final String name;

  /// Which credential file named it.
  final MachineScope scope;
}

/// A sign-out caller: the cookie's secret, which the sign-out reads in its
/// own transaction once its arguments have passed their shape check.
final class SignOutCaller extends Caller {
  /// A sign-out carrying [cookieSecret], or none.
  const SignOutCaller(this.cookieSecret);

  /// The cookie's session secret as sent, or null for no cookie.
  final String? cookieSecret;
}

/// A local tool caller that passed the local rule.
final class LocalCaller extends Caller {
  /// The caller.
  const LocalCaller();
}

/// The method being called and the rule it is judged by.
final class AccessAction {
  /// The action of calling [method] under [rule].
  const AccessAction(this.method, this.rule);

  /// `endpoint.method`.
  final String method;

  /// The rule in force for [method].
  final AccessRule rule;
}

/// What the action is applied to. This change checks whole methods only;
/// change 2 adds team resources.
final class AccessResource {
  /// The whole method, with no narrower resource.
  const AccessResource.method();
}

/// The answer of [AccessCheck.decide].
sealed class AccessDecision {
  const AccessDecision();
}

/// The caller may not take the action.
final class Refused extends AccessDecision {
  /// A refusal for [reason], which reaches only the log.
  const Refused(this.reason);

  /// Why, for the log.
  final String reason;
}

/// The caller may take the action within [scope].
final class Allowed extends AccessDecision {
  /// An allow limited to [scope].
  const Allowed(this.scope);

  /// What incident-family code may show and change.
  final ResourceScope scope;
}

/// Which incidents an allowed caller may see and act on.
///
/// Production builds only [all] and [none]; readers answer every other scope
/// as under [none], so a partial scope fails closed until change 2.
abstract interface class ResourceScope {
  /// Every incident: readers answer as without a scope.
  static const ResourceScope all = _AllScope();

  /// No incident: lists are empty and named objects are not found.
  static const ResourceScope none = _NoneScope();

  /// Whether this scope is [all].
  bool get isAll;

  /// Whether this scope covers the incident [incidentId].
  bool covers(int incidentId);
}

final class _AllScope implements ResourceScope {
  const _AllScope();

  @override
  bool get isAll => true;

  @override
  bool covers(int incidentId) => true;
}

final class _NoneScope implements ResourceScope {
  const _NoneScope();

  @override
  bool get isAll => false;

  @override
  bool covers(int incidentId) => false;
}

/// Decides whether a caller may take an action on a resource.
// One method by design: change 2 wraps this entry point.
// ignore: one_member_abstracts
abstract interface class AccessCheck {
  /// Refuses, or allows with a scope.
  AccessDecision decide(
    Caller caller,
    AccessAction action,
    AccessResource resource,
  );
}

/// The production check: applies the action's rule and allows [ResourceScope.all].
final class RuleAccessCheck implements AccessCheck {
  /// The check.
  const RuleAccessCheck();

  @override
  AccessDecision decide(
    Caller caller,
    AccessAction action,
    AccessResource resource,
  ) {
    final allowed = switch ((action.rule, caller)) {
      (PublicRule() || SignOutRule(), _) => true,
      (PersonRule(:final minimum), PersonCaller(:final role)) =>
        minimum == null || role.atLeast(minimum),
      (PersonOrMachineRule(), PersonCaller(:final role)) => role.atLeast(
        PersonRole.operator,
      ),
      (PersonOrMachineRule(), MachineCaller(scope: MachineScope.incident)) =>
        true,
      (MachineRule(:final scope), MachineCaller(scope: final held)) =>
        scope == held,
      (LocalRule(), LocalCaller()) => true,
      _ => false,
    };
    return allowed ? const Allowed(ResourceScope.all) : const Refused('role');
  }
}

/// Whether readers of lists, pages, feeds, members and notes answer empty or
/// not found under [scope]: every scope but [ResourceScope.all].
bool readsAsEmpty(ResourceScope scope) => !scope.isAll;

/// Whether [scope] covers every incident an action's input names.
bool inputCovered(ResourceScope scope, Iterable<int> incidentIds) =>
    scope.isAll || incidentIds.every(scope.covers);

/// What a committed receipt becomes for a caller with [scope].
enum ReceiptVerdict {
  /// The stored result names an uncovered incident.
  notFound,

  /// The request matches: return the stored result.
  replay,

  /// The same request id with other inputs.
  conflict,
}

/// Applies [scope] to every incident a stored result [named], before the
/// request hash is compared.
ReceiptVerdict judgeReceipt(
  ResourceScope scope, {
  required Iterable<int> named,
  required bool hashMatches,
}) {
  if (!inputCovered(scope, named)) return ReceiptVerdict.notFound;
  return hashMatches ? ReceiptVerdict.replay : ReceiptVerdict.conflict;
}

/// How a [SwitchedAccessCheck] judges a call right now.
enum TestCheckMode {
  /// As [RuleAccessCheck] decides.
  rules,

  /// As [RuleAccessCheck] decides, with every allow narrowed to
  /// [ResourceScope.none].
  none,

  /// Every call refused.
  refuse,
}

/// A test check (MA5, MA5b): [RuleAccessCheck], changed by [mode], which is
/// read on every decision.
final class SwitchedAccessCheck implements AccessCheck {
  /// A check that judges each call as [mode] says at that moment.
  const SwitchedAccessCheck(this.mode);

  /// The mode in force, read on every decision.
  final TestCheckMode Function() mode;

  @override
  AccessDecision decide(
    Caller caller,
    AccessAction action,
    AccessResource resource,
  ) => switch ((
    mode(),
    const RuleAccessCheck().decide(caller, action, resource),
  )) {
    (TestCheckMode.refuse, _) => const Refused('test_refuse'),
    (TestCheckMode.none, Allowed()) => const Allowed(ResourceScope.none),
    (_, final decision) => decision,
  };
}
