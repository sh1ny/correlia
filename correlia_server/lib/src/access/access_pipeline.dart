/// The call order of D10, as pure Dart over injected ports.
library;

import '../runtime/process_options.dart';
import 'access_pool.dart' show CallDeadline;
import 'access_pools.dart' show CallDeadlines, processNow;
import 'access_check.dart';
import 'access_rules.dart';

/// What the request's `Authorization` header holds.
sealed class Authorization {
  const Authorization();
}

/// No `Authorization` header.
final class NoAuthorization extends Authorization {
  /// No header.
  const NoAuthorization();
}

/// One `Authorization: Bearer <token>` header; the token is not yet checked.
final class BearerAuthorization extends Authorization {
  /// A header carrying [token].
  const BearerAuthorization(this.token);

  /// The bearer token.
  final String token;
}

/// An `Authorization` header that is present but is not one bearer token.
final class MalformedAuthorization extends Authorization {
  /// A malformed, repeated or empty header.
  const MalformedAuthorization();
}

/// The facts of one call that the access steps judge.
final class CallFacts {
  /// Facts of a call to [method].
  const CallFacts({
    required this.method,
    required this.role,
    required this.ready,
    required this.authorization,
    required this.cookieSecret,
    required this.sessionHeader,
    required this.localAllowed,
  });

  /// `endpoint.method`.
  final String method;

  /// This process's role.
  final ProcessRole role;

  /// Whether this api or all process finished startup.
  final bool ready;

  /// The `Authorization` header.
  final Authorization authorization;

  /// The session cookie's value, read only when no `Authorization` header is
  /// present, as Serverpod does.
  final String? cookieSecret;

  /// The `Correlia-Session` header, or the stream's expected session.
  final String? sessionHeader;

  /// Whether the local rule holds: run mode, loopback peer and `Host`.
  final bool localAllowed;
}

/// What the session lookup found for a cookie.
sealed class SessionLookupResult {
  const SessionLookupResult();
}

/// No live session: no cookie, a malformed or unknown one, or an ended or
/// expired session.
final class NoSession extends SessionLookupResult {
  /// No session, for [reason].
  const NoSession(this.reason);

  /// `no_cookie`, `malformed`, `unknown`, `signed_out` or `expired`.
  final String reason;
}

/// The cookie's live session and its person.
final class FoundSession extends SessionLookupResult {
  /// A live session.
  const FoundSession({
    required this.personId,
    required this.sessionId,
    required this.handle,
    required this.storedRole,
    required this.touchDue,
  });

  /// The person.
  final int personId;

  /// The session.
  final int sessionId;

  /// The session's public handle.
  final String handle;

  /// The person's stored role, which may not be a known role.
  final String storedRole;

  /// Whether a use is due to be recorded.
  final bool touchDue;
}

/// The lookup could not answer: a failure, a timeout or no place.
final class LookupFailed extends SessionLookupResult {
  /// A failed lookup, for [reason].
  const LookupFailed(this.reason);

  /// Why, for the log.
  final String reason;
}

/// Reads the cookie's session and records its use.
abstract interface class SessionLookup {
  /// Finds the live session the cookie [cookieSecret] names.
  Future<SessionLookupResult> find(String cookieSecret);

  /// Records a due use of [session], best effort.
  Future<void> touch(FoundSession session);
}

/// Resolves machine bearer tokens.
// ignore: one_member_abstracts
abstract interface class MachineCredentials {
  /// The machine [bearer] names, or null for an unknown, malformed or
  /// unconfigured credential, or before startup.
  MachineCaller? resolve(String bearer);
}

/// How a refusal is answered; D31 maps each to its transport form.
enum AccessAnswer {
  /// HTTP 401, `authenticationFailed`, `AccessRefused(signedOut)`.
  unauthorized,

  /// HTTP 403, `authorizationDeclined`, `AccessRefused(forbidden)`.
  forbidden,

  /// HTTP 404, `endpointNotFound`.
  notFound,

  /// HTTP 503, `AccessUnavailable`.
  unavailable,

  /// The machine rules' typed `operator_access_denied`.
  operatorDenied,

  /// The local tools' console access error.
  consoleDenied,
}

/// The access steps' verdict.
sealed class AccessOutcome {
  const AccessOutcome();
}

/// The call may run as [caller] within [scope].
final class Proceed extends AccessOutcome {
  /// A call allowed for [caller].
  const Proceed(this.caller, this.scope);

  /// Who is calling.
  final Caller caller;

  /// What incident-family code may show and change.
  final ResourceScope scope;
}

/// The call is refused with [answer] at [stage].
final class Refusal extends AccessOutcome {
  /// A refusal.
  const Refusal(this.answer, this.stage, this.reason, {this.personId});

  /// The transport answer.
  final AccessAnswer answer;

  /// `role`, `startup`, `credential` or `rule`.
  final String stage;

  /// Why, for the log only.
  final String reason;

  /// The person a corrupt role belongs to, for the log.
  final int? personId;
}

/// Methods whose person rule skips the session header comparison.
const _headerExempt = {'me.whoAmI'};

/// Judges one call in the order of D10, after the filter and decoding.
///
/// [rules] gives the rule in force for a method (the access table unless a
/// test hook overrides it); a method without one is refused as forbidden
/// once the role and startup steps pass. The session is read only for a
/// person rule, sign-out, or [PersonOrMachineRule] without an
/// `Authorization` header.
Future<AccessOutcome> judgeCall(
  CallFacts facts, {
  required SessionLookup lookup,
  required MachineCredentials machines,
  required AccessCheck check,
  AccessRule? Function(String method)? rules,
}) async {
  final rule = (rules ?? _table)(facts.method);
  final action = rule == null ? null : AccessAction(facts.method, rule);
  const resource = AccessResource.method();
  final header = facts.authorization;
  final worker = facts.role == ProcessRole.worker;

  Refusal? roleAndStartup() {
    if (worker) return const Refusal(AccessAnswer.notFound, 'role', 'worker');
    if (!facts.ready) {
      return const Refusal(AccessAnswer.unavailable, 'startup', 'starting');
    }
    return null;
  }

  Future<AccessOutcome> machine(MachineScope needed) async {
    // A process whose key or origin does not match refuses machine calls
    // with their own typed answer (D29).
    if (!facts.ready) {
      return const Refusal(AccessAnswer.operatorDenied, 'startup', 'starting');
    }
    final caller = switch (header) {
      BearerAuthorization(:final token) => machines.resolve(token),
      _ => null,
    };
    if (caller == null || caller.scope != needed || action == null) {
      return const Refusal(
        AccessAnswer.operatorDenied,
        'credential',
        'machine_credential',
      );
    }
    return switch (check.decide(caller, action, resource)) {
      Allowed(:final scope) => Proceed(caller, scope),
      Refused(:final reason) => Refusal(
        AccessAnswer.operatorDenied,
        'rule',
        reason,
      ),
    };
  }

  switch (rule) {
    case null:
      return roleAndStartup() ??
          const Refusal(AccessAnswer.forbidden, 'rule', 'unlisted');
    case MachineRule(:final scope):
      return machine(scope);
    case PersonOrMachineRule() when header is! NoAuthorization:
      return machine(MachineScope.incident);
    case LocalRule():
      if (worker || !facts.ready || !facts.localAllowed) {
        return const Refusal(AccessAnswer.consoleDenied, 'role', 'local');
      }
      return switch (check.decide(const LocalCaller(), action!, resource)) {
        Allowed(:final scope) => Proceed(const LocalCaller(), scope),
        Refused(:final reason) => Refusal(
          AccessAnswer.consoleDenied,
          'rule',
          reason,
        ),
      };
    case PublicRule():
      return roleAndStartup() ??
          const Proceed(AnonymousCaller(), ResourceScope.all);
    case SignOutRule():
      if (roleAndStartup() case final refusal?) return refusal;
      // The sign-out reads its cookie's session only after the wrapper has
      // checked its arguments, inside its own transaction (D21).
      return Proceed(
        SignOutCaller(header is NoAuthorization ? facts.cookieSecret : null),
        ResourceScope.all,
      );
    case PersonRule() || PersonOrMachineRule():
      if (roleAndStartup() case final refusal?) return refusal;
      if (header is! NoAuthorization) {
        return const Refusal(
          AccessAnswer.unauthorized,
          'credential',
          'authorization_header',
        );
      }
      final secret = facts.cookieSecret;
      if (secret == null) {
        return const Refusal(
          AccessAnswer.unauthorized,
          'credential',
          'no_cookie',
        );
      }
      final found = switch (await _find(lookup, secret)) {
        LookupFailed(:final reason) => Refusal(
          AccessAnswer.unavailable,
          'credential',
          reason,
        ),
        NoSession(:final reason) => Refusal(
          AccessAnswer.unauthorized,
          'credential',
          reason,
        ),
        final FoundSession found => found,
      };
      if (found is Refusal) return found;
      found as FoundSession;
      if (facts.sessionHeader case final named?
          when named != found.handle && !_headerExempt.contains(facts.method)) {
        return const Refusal(
          AccessAnswer.unauthorized,
          'rule',
          'session_changed',
        );
      }
      final role = PersonRole.parse(found.storedRole);
      if (role == null) {
        return Refusal(
          AccessAnswer.forbidden,
          'rule',
          'unknown_role',
          personId: found.personId,
        );
      }
      final caller = PersonCaller(
        personId: found.personId,
        sessionId: found.sessionId,
        handle: found.handle,
        role: role,
      );
      switch (check.decide(caller, action!, resource)) {
        case Refused(:final reason):
          return Refusal(AccessAnswer.forbidden, 'rule', reason);
        case Allowed(:final scope):
          if (found.touchDue) await _touch(lookup, found);
          return Proceed(caller, scope);
      }
  }
}

AccessRule? _table(String method) => methodAccess[method];

Future<SessionLookupResult> _find(SessionLookup lookup, String secret) async {
  try {
    return await lookup.find(secret);
  } on Object catch (error) {
    return LookupFailed('lookup_failed: ${error.runtimeType}');
  }
}

/// The call deadline a due use needs left before it is written (D3).
const touchMargin = Duration(milliseconds: 500);

/// How long the whole write of a use may take, from asking for a
/// connection to settling its commit (D3).
const touchWindow = Duration(milliseconds: 250);

/// Records a due use of [found] best effort (D3): only with at least
/// [touchMargin] of the call's deadline left, under a deadline of its own of
/// [touchWindow], so the place connection's limits bound the whole write and
/// an unsettled connection is discarded. A failed write never fails the call.
Future<void> _touch(SessionLookup lookup, FoundSession found) async {
  final call = CallDeadlines.current;
  final clock = call?.clock ?? processNow;
  if (call != null && call.remaining < touchMargin) return;
  try {
    await CallDeadlines.run(
      CallDeadline(clock, touchWindow),
      () => lookup.touch(found),
    );
  } on Object {
    // A use is recorded best effort; the call still runs.
  }
}
