/// Who may use a listed call, and what a test has to prove about it.
enum CallRule {
  /// Nobody has to be signed in. The rules of the call itself answer.
  open,

  /// Every active person, about their own session or saved views only.
  self,

  /// Every active person, limited to the work their teams may see.
  read,

  /// Operator rights in every incident the call names.
  work,

  /// Installation operators and admins, about the whole installation.
  tool,

  /// Like [tool], but a stored event follows the rule of [read].
  storedTool,

  /// Installation admins only. No role in a team helps.
  admin;

  /// Whether the answer depends on the team of the work it names.
  bool get isScoped => switch (this) {
    read || work || storedTool => true,
    open || self || tool || admin => false,
  };
}

/// Every call the owner approved, with its module, endpoint, method and kind.
///
/// Written out here, so the server's own list cannot vouch for itself.
const approvedCalls = <String, CallRule>{
  'alertConsole.feed': .read,
  'alertConsole.snapshot': .read,
  'alertConsole.wakeUps (stream)': .self,
  'codeSignIn.requestCode': .open,
  'codeSignIn.signIn': .open,
  'deadLetter.list': .admin,
  'deadLetter.replay': .admin,
  'deadLetter.replayBatch': .admin,
  'deadLetter.status': .admin,
  'firstAdmin.claim': .open,
  'firstAdmin.requestCode': .open,
  'icinga2Stream.status': .tool,
  'incidentConsole.choices': .read,
  'incidentConsole.feed': .read,
  'incidentConsole.members': .read,
  'incidentConsole.refresh': .read,
  'incidentConsole.removeView': .self,
  'incidentConsole.saveView': .self,
  'incidentConsole.snapshot': .read,
  'incidentOperator.acknowledge': .work,
  'incidentOperator.addNote': .work,
  'incidentOperator.close': .work,
  'incidentOperator.link': .work,
  'incidentOperator.listNotes': .work,
  'incidentOperator.merge': .work,
  'incidentOperator.split': .work,
  'incidentOperator.unacknowledge': .work,
  'mappingPreview.preview': .tool,
  'me.get': .self,
  'people.changeRole': .admin,
  'people.invite': .admin,
  'people.remove': .admin,
  'ruleSimulator.simulate': .storedTool,
  'serverpod_auth_core.status.signOutDevice': .self,
  'teams.create': .admin,
  'teams.listMembers': .admin,
  'teams.rename': .admin,
  'teams.search': .admin,
  'teams.setMember': .admin,
};

/// The approved calls whose rule passes [test].
Set<String> callsWhere(bool Function(CallRule) test) => {
  for (final MapEntry(:key, :value) in approvedCalls.entries)
    if (test(value)) key,
};
