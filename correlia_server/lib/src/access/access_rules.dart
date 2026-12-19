/// Who may call each RPC and stream method (method-access, D9).
library;

/// The three ordered roles a person can hold.
enum PersonRole {
  /// Reads the console.
  viewer,

  /// Also acts on incidents.
  operator,

  /// Also manages people.
  admin;

  /// The stored role named [value], or null when it is not a known role.
  static PersonRole? parse(String value) => switch (value) {
    'viewer' => viewer,
    'operator' => operator,
    'admin' => admin,
    _ => null,
  };

  /// Whether this role is at least [needed].
  bool atLeast(PersonRole needed) => index >= needed.index;
}

/// The scope of a machine credential.
enum MachineScope {
  /// The incident operator credential file.
  incident,

  /// The dead-letter operator credential file.
  deadLetter,
}

/// One rule of the access table.
sealed class AccessRule {
  const AccessRule();
}

/// Anyone may call; no session is read.
final class PublicRule extends AccessRule {
  /// The rule.
  const PublicRule();
}

/// Anyone may call; the method ends only the session it names.
final class SignOutRule extends AccessRule {
  /// The rule.
  const SignOutRule();
}

/// A signed-in person; [minimum] null allows any known role.
final class PersonRule extends AccessRule {
  /// A rule needing at least [minimum], or any signed-in person.
  const PersonRule([this.minimum]);

  /// The lowest role allowed, or null for any signed-in person.
  final PersonRole? minimum;
}

/// An operator or admin as a person, or a machine with an incident
/// credential when the call carries an `Authorization` header.
final class PersonOrMachineRule extends AccessRule {
  /// The rule.
  const PersonOrMachineRule();
}

/// Only a machine whose credential has [scope].
final class MachineRule extends AccessRule {
  /// A rule for machines of [scope].
  const MachineRule({required this.scope});

  /// The credential scope required.
  final MachineScope scope;
}

/// A local tool: loopback, development or test, api or all process.
final class LocalRule extends AccessRule {
  /// The rule.
  const LocalRule();
}

const _viewer = PersonRule(PersonRole.viewer);
const _admin = PersonRule(PersonRole.admin);
const _signedIn = PersonRule();
const _incident = PersonOrMachineRule();
const _deadLetter = MachineRule(scope: MachineScope.deadLetter);

/// The access table: one rule for every RPC and stream method.
///
/// A method missing from this table is refused at the rule step.
const Map<String, AccessRule> methodAccess = {
  'alertConsole.snapshot': _viewer,
  'alertConsole.feed': _viewer,
  'alertConsole.wakeUps': _viewer,
  'incidentConsole.snapshot': _viewer,
  'incidentConsole.feed': _viewer,
  'incidentConsole.members': _viewer,
  'incidentConsole.refresh': _viewer,
  'icinga2Stream.status': _viewer,
  'incidentOperator.acknowledge': _incident,
  'incidentOperator.unacknowledge': _incident,
  'incidentOperator.close': _incident,
  'incidentOperator.merge': _incident,
  'incidentOperator.split': _incident,
  'incidentOperator.link': _incident,
  'incidentOperator.addNote': _incident,
  'incidentOperator.listNotes': _incident,
  'deadLetter.list': _deadLetter,
  'deadLetter.replay': _deadLetter,
  'deadLetter.replayBatch': _deadLetter,
  'deadLetter.status': _deadLetter,
  'mappingPreview.preview': LocalRule(),
  'ruleSimulator.simulate': LocalRule(),
  'signIn.requestCode': PublicRule(),
  'signIn.enterCode': PublicRule(),
  'signIn.signOut': SignOutRule(),
  'firstAdmin.requestCode': PublicRule(),
  'firstAdmin.enterCode': PublicRule(),
  'me.whoAmI': _signedIn,
  'sessions.listMine': _signedIn,
  'sessions.end': _signedIn,
  'sessions.endAllOthers': _signedIn,
  'people.list': _admin,
  'people.invite': _admin,
  'people.changeRole': _admin,
  'people.remove': _admin,
  'people.endSessions': _admin,
};

/// Parses a rule override line value such as `admin` or `viewer`, for the
/// test hook that changes a method's rule while a stream is open.
AccessRule? parseRuleName(String name) => switch (name) {
  'public' => const PublicRule(),
  'signOut' => const SignOutRule(),
  'signedIn' => _signedIn,
  'viewer' => _viewer,
  'operator' => const PersonRule(PersonRole.operator),
  'admin' => _admin,
  'personOrMachine' => _incident,
  'deadLetter' => _deadLetter,
  'localTool' => const LocalRule(),
  _ => null,
};
