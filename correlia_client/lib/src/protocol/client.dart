/* AUTOMATICALLY GENERATED CODE DO NOT MODIFY */
/*   To generate run: "serverpod generate"    */

// ignore_for_file: implementation_imports
// ignore_for_file: library_private_types_in_public_api
// ignore_for_file: non_constant_identifier_names
// ignore_for_file: public_member_api_docs
// ignore_for_file: type_literal_in_constant_pattern
// ignore_for_file: use_super_parameters
// ignore_for_file: invalid_use_of_internal_member

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'dart:async' as _ida;
import 'package:correlia_client/src/protocol/alert_snapshot.dart' as _iwtce40m;
import 'package:correlia_client/src/protocol/console_incident_feed.dart'
    as _is3mhv3q;
import 'package:correlia_client/src/protocol/console_incident_member_refresh.dart'
    as _iizfhr57;
import 'package:correlia_client/src/protocol/console_incident_members.dart'
    as _in11s3mw;
import 'package:correlia_client/src/protocol/console_incident_snapshot.dart'
    as _idamnoci;
import 'package:correlia_client/src/protocol/feed_page.dart' as _ic2oo2k5;
import 'package:correlia_client/src/protocol/feed_wake_up.dart' as _in8k0z4e;
import 'package:correlia_client/src/protocol/icinga2_consumer_status.dart'
    as _ipqy5wv2;
import 'package:correlia_client/src/protocol/incident_action_result.dart'
    as _ilk6s4j5;
import 'package:correlia_client/src/protocol/incident_operator_notes_page.dart'
    as _i7tgk3sz;
import 'package:correlia_client/src/protocol/mapping_preview_result.dart'
    as _ioulm4x4;
import 'package:correlia_client/src/protocol/person_page.dart' as _i0ikcwby;
import 'package:correlia_client/src/protocol/person_summary.dart' as _i1zl4mtr;
import 'package:correlia_client/src/protocol/queue/queue_failure_filter.dart'
    as _ih5r8qrd;
import 'package:correlia_client/src/protocol/queue/queue_failure_kind.dart'
    as _if5snqex;
import 'package:correlia_client/src/protocol/queue/queue_failure_page.dart'
    as _ilgnlt55;
import 'package:correlia_client/src/protocol/queue/queue_replay_result.dart'
    as _i99t5m3a;
import 'package:correlia_client/src/protocol/queue/queue_status.dart'
    as _ihsacgcw;
import 'package:correlia_client/src/protocol/rule_simulation_result.dart'
    as _icgerf50;
import 'package:correlia_client/src/protocol/session_ended.dart' as _ipl80eag;
import 'package:correlia_client/src/protocol/session_summary.dart' as _iia8tv24;
import 'package:correlia_client/src/protocol/sign_out_outcome.dart'
    as _i2gxxhvz;
import 'package:correlia_client/src/protocol/signed_in_person.dart'
    as _ipxfl6ld;
import 'package:http/http.dart' as _i85jenna;
import 'package:serverpod_client/serverpod_client.dart' as _isc;
import 'protocol.dart' as _il2as5qe;

/// The alert snapshot, durable feed and wake-ups, for signed-in viewers.
/// {@category Endpoint}
class EndpointAlertConsole extends _isc.EndpointRef {
  EndpointAlertConsole(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'alertConsole';

  /// Returns a bounded firing-alert snapshot and its handover cursor.
  _ida.Future<_iwtce40m.AlertSnapshot> snapshot() =>
      caller.callServerEndpoint<_iwtce40m.AlertSnapshot>(
        'alertConsole',
        'snapshot',
        {},
      );

  /// Reads a page of durable activity and its current alert views.
  _ida.Future<_ic2oo2k5.FeedPage> feed(
    String cursor,
    int limit,
  ) => caller.callServerEndpoint<_ic2oo2k5.FeedPage>(
    'alertConsole',
    'feed',
    {
      'cursor': cursor,
      'limit': limit,
    },
  );

  /// Emits wake-ups while this client is subscribed.
  ///
  /// [expectedSession] is the session handle the console expects; the
  /// guarded dispatch refuses the open when the cookie's session has
  /// another one.
  _ida.Stream<_in8k0z4e.FeedWakeUp> wakeUps(String expectedSession) =>
      caller.callStreamingServerEndpoint<
        _ida.Stream<_in8k0z4e.FeedWakeUp>,
        _in8k0z4e.FeedWakeUp
      >(
        'alertConsole',
        'wakeUps',
        {'expectedSession': expectedSession},
        {},
      );
}

/// Dedicated opt-in operator calls, separate from ingest and console access.
/// {@category Endpoint}
class EndpointDeadLetter extends _isc.EndpointRef {
  EndpointDeadLetter(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'deadLetter';

  /// Lists a bounded page of sanitized active failures.
  _ida.Future<_ilgnlt55.QueueFailurePage> list(
    _ih5r8qrd.QueueFailureFilter filter, {
    required int limit,
    String? continuation,
  }) => caller.callServerEndpoint<_ilgnlt55.QueueFailurePage>(
    'deadLetter',
    'list',
    {
      'filter': filter,
      'limit': limit,
      'continuation': continuation,
    },
  );

  /// Requeues one exact failure occurrence when still eligible.
  _ida.Future<_i99t5m3a.QueueReplayResult> replay(
    _if5snqex.QueueFailureKind kind,
    int occurrence,
  ) => caller.callServerEndpoint<_i99t5m3a.QueueReplayResult>(
    'deadLetter',
    'replay',
    {
      'kind': kind,
      'occurrence': occurrence,
    },
  );

  /// Requeues eligible failures in one filtered and bounded page.
  _ida.Future<_i99t5m3a.QueueReplayResult> replayBatch(
    _ih5r8qrd.QueueFailureFilter filter, {
    required int limit,
    String? continuation,
  }) => caller.callServerEndpoint<_i99t5m3a.QueueReplayResult>(
    'deadLetter',
    'replayBatch',
    {
      'filter': filter,
      'limit': limit,
      'continuation': continuation,
    },
  );

  /// Reports shared queue pressure and the last committed maintenance outcome.
  _ida.Future<_ihsacgcw.QueueStatus> status() =>
      caller.callServerEndpoint<_ihsacgcw.QueueStatus>(
        'deadLetter',
        'status',
        {},
      );
}

/// The first administrator's sign-in with a setup token (D17).
/// {@category Endpoint}
class EndpointFirstAdmin extends _isc.EndpointRef {
  EndpointFirstAdmin(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'firstAdmin';

  /// Asks for a first-admin code for [address] with the setup [token].
  ///
  /// The answer is the same whether or not the claim's limit let the
  /// request through; a wrong, replaced or ended token answers
  /// `token_refused`.
  _ida.Future<void> requestCode(
    String token,
    String address,
  ) => caller.callServerEndpoint<void>(
    'firstAdmin',
    'requestCode',
    {
      'token': token,
      'address': address,
    },
  );

  /// Exchanges [code] for the first administrator's session; the reply
  /// sets the session cookie.
  _ida.Future<_ipxfl6ld.SignedInPerson> enterCode(
    String token,
    String address,
    String code,
  ) => caller.callServerEndpoint<_ipxfl6ld.SignedInPerson>(
    'firstAdmin',
    'enterCode',
    {
      'token': token,
      'address': address,
      'code': code,
    },
  );
}

/// Operator status for Icinga2 Event Streams.
/// {@category Endpoint}
class EndpointIcinga2Stream extends _isc.EndpointRef {
  EndpointIcinga2Stream(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'icinga2Stream';

  /// Reads one source without renewing its lease or changing any counters.
  _ida.Future<_ipqy5wv2.Icinga2ConsumerStatus?> status(
    _isc.UuidValue sourceId,
  ) => caller.callServerEndpoint<_ipqy5wv2.Icinga2ConsumerStatus?>(
    'icinga2Stream',
    'status',
    {'sourceId': sourceId},
  );
}

/// The read-only incident list and activity, for signed-in viewers.
/// {@category Endpoint}
class EndpointIncidentConsole extends _isc.EndpointRef {
  EndpointIncidentConsole(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'incidentConsole';

  /// Returns the current incident list, exact counts and durable cursor.
  _ida.Future<_idamnoci.ConsoleIncidentSnapshot> snapshot() =>
      caller.callServerEndpoint<_idamnoci.ConsoleIncidentSnapshot>(
        'incidentConsole',
        'snapshot',
        {},
      );

  /// Returns the next activity page with the current incident list and counts.
  _ida.Future<_is3mhv3q.ConsoleIncidentFeed> feed(
    String cursor,
    int limit,
  ) => caller.callServerEndpoint<_is3mhv3q.ConsoleIncidentFeed>(
    'incidentConsole',
    'feed',
    {
      'cursor': cursor,
      'limit': limit,
    },
  );

  /// Returns a page through one incident's accepted membership interval.
  _ida.Future<_in11s3mw.ConsoleIncidentMembers> members(
    String incidentId, {
    String? cursor,
    String? afterPlacement,
    String? throughPlacement,
    List<String>? excludedIds,
    int? limit,
  }) => caller.callServerEndpoint<_in11s3mw.ConsoleIncidentMembers>(
    'incidentConsole',
    'members',
    {
      'incidentId': incidentId,
      'cursor': cursor,
      'afterPlacement': afterPlacement,
      'throughPlacement': throughPlacement,
      'excludedIds': excludedIds,
      'limit': limit,
    },
  );

  /// Refreshes already loaded alerts and, optionally, the incident's links.
  _ida.Future<_iizfhr57.ConsoleIncidentMemberRefresh> refresh(
    String incidentId,
    List<String> alertIds, {
    required bool includeRelated,
  }) => caller.callServerEndpoint<_iizfhr57.ConsoleIncidentMemberRefresh>(
    'incidentConsole',
    'refresh',
    {
      'incidentId': incidentId,
      'alertIds': alertIds,
      'includeRelated': includeRelated,
    },
  );
}

/// Opt-in incident actions and private notes for verified machine operators.
/// {@category Endpoint}
class EndpointIncidentOperator extends _isc.EndpointRef {
  EndpointIncidentOperator(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'incidentOperator';

  /// Takes ownership for the machine authenticated on this call.
  _ida.Future<_ilk6s4j5.IncidentActionResult> acknowledge({
    required String incidentId,
    required String expectedVersion,
    required String requestId,
  }) => caller.callServerEndpoint<_ilk6s4j5.IncidentActionResult>(
    'incidentOperator',
    'acknowledge',
    {
      'incidentId': incidentId,
      'expectedVersion': expectedVersion,
      'requestId': requestId,
    },
  );

  /// Clears ownership without changing status or membership.
  _ida.Future<_ilk6s4j5.IncidentActionResult> unacknowledge({
    required String incidentId,
    required String expectedVersion,
    required String requestId,
  }) => caller.callServerEndpoint<_ilk6s4j5.IncidentActionResult>(
    'incidentOperator',
    'unacknowledge',
    {
      'incidentId': incidentId,
      'expectedVersion': expectedVersion,
      'requestId': requestId,
    },
  );

  /// Closes the incident without detaching still-firing members.
  _ida.Future<_ilk6s4j5.IncidentActionResult> close({
    required String incidentId,
    required String expectedVersion,
    required String requestId,
  }) => caller.callServerEndpoint<_ilk6s4j5.IncidentActionResult>(
    'incidentOperator',
    'close',
    {
      'incidentId': incidentId,
      'expectedVersion': expectedVersion,
      'requestId': requestId,
    },
  );

  /// Moves all firing members to a distinct open incident of the same rule.
  _ida.Future<_ilk6s4j5.IncidentActionResult> merge({
    required String incidentId,
    required String expectedVersion,
    required String targetIncidentId,
    required String targetExpectedVersion,
    required String requestId,
  }) => caller.callServerEndpoint<_ilk6s4j5.IncidentActionResult>(
    'incidentOperator',
    'merge',
    {
      'incidentId': incidentId,
      'expectedVersion': expectedVersion,
      'targetIncidentId': targetIncidentId,
      'targetExpectedVersion': targetExpectedVersion,
      'requestId': requestId,
    },
  );

  /// Moves one firing member into a new non-admitting incident.
  _ida.Future<_ilk6s4j5.IncidentActionResult> split({
    required String incidentId,
    required String expectedVersion,
    required String alertId,
    required String requestId,
  }) => caller.callServerEndpoint<_ilk6s4j5.IncidentActionResult>(
    'incidentOperator',
    'split',
    {
      'incidentId': incidentId,
      'expectedVersion': expectedVersion,
      'alertId': alertId,
      'requestId': requestId,
    },
  );

  /// Links two distinct incidents without changing membership or lifecycle.
  _ida.Future<_ilk6s4j5.IncidentActionResult> link({
    required String incidentId,
    required String expectedVersion,
    required String relatedIncidentId,
    required String relatedExpectedVersion,
    required String requestId,
  }) => caller.callServerEndpoint<_ilk6s4j5.IncidentActionResult>(
    'incidentOperator',
    'link',
    {
      'incidentId': incidentId,
      'expectedVersion': expectedVersion,
      'relatedIncidentId': relatedIncidentId,
      'relatedExpectedVersion': relatedExpectedVersion,
      'requestId': requestId,
    },
  );

  /// Appends private text and returns its version, never its body.
  _ida.Future<_ilk6s4j5.IncidentActionResult> addNote({
    required String incidentId,
    required String expectedVersion,
    required String requestId,
    required String body,
  }) => caller.callServerEndpoint<_ilk6s4j5.IncidentActionResult>(
    'incidentOperator',
    'addNote',
    {
      'incidentId': incidentId,
      'expectedVersion': expectedVersion,
      'requestId': requestId,
      'body': body,
    },
  );

  /// Lists private notes after an exclusive incident version cursor.
  _ida.Future<_i7tgk3sz.IncidentOperatorNotesPage> listNotes({
    required String incidentId,
    String? afterVersion,
    int? limit,
  }) => caller.callServerEndpoint<_i7tgk3sz.IncidentOperatorNotesPage>(
    'incidentOperator',
    'listNotes',
    {
      'incidentId': incidentId,
      'afterVersion': afterVersion,
      'limit': limit,
    },
  );
}

/// Read-only preview of an active or draft generic mapping on the local console.
/// {@category Endpoint}
class EndpointMappingPreview extends _isc.EndpointRef {
  EndpointMappingPreview(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'mappingPreview';

  /// Maps [sample] against the active generic source or the supplied draft.
  _ida.Future<_ioulm4x4.MappingPreviewResult> preview(
    String sourceId,
    String sample, {
    String? draftMapping,
  }) => caller.callServerEndpoint<_ioulm4x4.MappingPreviewResult>(
    'mappingPreview',
    'preview',
    {
      'sourceId': sourceId,
      'sample': sample,
      'draftMapping': draftMapping,
    },
  );
}

/// The signed-in person's own account.
/// {@category Endpoint}
class EndpointMe extends _isc.EndpointRef {
  EndpointMe(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'me';

  /// Who the cookie's session belongs to.
  _ida.Future<_ipxfl6ld.SignedInPerson> whoAmI() =>
      caller.callServerEndpoint<_ipxfl6ld.SignedInPerson>(
        'me',
        'whoAmI',
        {},
      );
}

/// Administrators manage the people who may sign in.
/// {@category Endpoint}
class EndpointPeople extends _isc.EndpointRef {
  EndpointPeople(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'people';

  /// A page of at most [limit] people (1 to 100), after [cursor], in
  /// address order, or with [namePrefix] in name order; [addressPrefix]
  /// or [namePrefix], not both, keeps the people whose address or name
  /// starts with it, ignoring case.
  _ida.Future<_i0ikcwby.PersonPage> list(
    int limit, {
    String? cursor,
    String? addressPrefix,
    String? namePrefix,
  }) => caller.callServerEndpoint<_i0ikcwby.PersonPage>(
    'people',
    'list',
    {
      'limit': limit,
      'cursor': cursor,
      'addressPrefix': addressPrefix,
      'namePrefix': namePrefix,
    },
  );

  /// Invites [address] as [role], with [displayName] if given.
  _ida.Future<_i1zl4mtr.PersonSummary> invite(
    String address,
    String role, {
    String? displayName,
  }) => caller.callServerEndpoint<_i1zl4mtr.PersonSummary>(
    'people',
    'invite',
    {
      'address': address,
      'role': role,
      'displayName': displayName,
    },
  );

  /// Gives person [personId] the role [role].
  _ida.Future<void> changeRole(
    int personId,
    String role,
  ) => caller.callServerEndpoint<void>(
    'people',
    'changeRole',
    {
      'personId': personId,
      'role': role,
    },
  );

  /// Removes person [personId] and ends their sessions.
  _ida.Future<void> remove(int personId) => caller.callServerEndpoint<void>(
    'people',
    'remove',
    {'personId': personId},
  );

  /// Ends every session of person [personId] and voids their pending
  /// code; refused with `own_account` for the caller's own id.
  _ida.Future<void> endSessions(int personId) =>
      caller.callServerEndpoint<void>(
        'people',
        'endSessions',
        {'personId': personId},
      );
}

/// Read-only simulation of one event, with an opt-in correlation preview.
/// {@category Endpoint}
class EndpointRuleSimulator extends _isc.EndpointRef {
  EndpointRuleSimulator(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'ruleSimulator';

  /// Shows every rule and condition decision for one event.
  ///
  /// The input is exactly one of [eventJson] (a CloudEvent JSON document) or
  /// [eventId] with [observedAt] and an optional [disposition] (a stored
  /// event). [draftMatcher] is an optional matcher section as JSON text; without
  /// it the active snapshot's rules run. Input and lookup failures are a
  /// [SimulationError] in the result. The console access policy throws, and an
  /// infrastructure failure, such as a database timeout, reaches the caller as
  /// an RPC error.
  ///
  /// [includeCorrelation] previews the published rules; [draftCorrelation]
  /// supplies a replacement JSON section and implies opt-in.
  _ida.Future<_icgerf50.RuleSimulationResult> simulate({
    String? eventJson,
    String? eventId,
    String? observedAt,
    String? disposition,
    String? draftMatcher,
    bool? includeCorrelation,
    String? draftCorrelation,
  }) => caller.callServerEndpoint<_icgerf50.RuleSimulationResult>(
    'ruleSimulator',
    'simulate',
    {
      'eventJson': eventJson,
      'eventId': eventId,
      'observedAt': observedAt,
      'disposition': disposition,
      'draftMatcher': draftMatcher,
      'includeCorrelation': includeCorrelation,
      'draftCorrelation': draftCorrelation,
    },
  );
}

/// The signed-in person's own sessions.
/// {@category Endpoint}
class EndpointSessions extends _isc.EndpointRef {
  EndpointSessions(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'sessions';

  /// The caller's live sessions, newest first.
  _ida.Future<List<_iia8tv24.SessionSummary>> listMine() =>
      caller.callServerEndpoint<List<_iia8tv24.SessionSummary>>(
        'sessions',
        'listMine',
        {},
      );

  /// Ends the caller's session named [handle]; when that is the caller's
  /// current session, it ends as a sign-out does and the reply clears the
  /// cookie.
  _ida.Future<_ipl80eag.SessionEnded> end(String handle) =>
      caller.callServerEndpoint<_ipl80eag.SessionEnded>(
        'sessions',
        'end',
        {'handle': handle},
      );

  /// Ends every other session of the caller.
  _ida.Future<void> endAllOthers() => caller.callServerEndpoint<void>(
    'sessions',
    'endAllOthers',
    {},
  );
}

/// Sign-in by emailed code, and sign-out (accounts-and-sign-in).
///
/// The guarded dispatch has already checked the arguments' shape and read
/// the cookie's session before [signOut] runs.
/// {@category Endpoint}
class EndpointSignIn extends _isc.EndpointRef {
  EndpointSignIn(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'signIn';

  /// Asks for a sign-in code for [address].
  ///
  /// The answer is the same whether or not the address is invited (D5).
  _ida.Future<void> requestCode(String address) =>
      caller.callServerEndpoint<void>(
        'signIn',
        'requestCode',
        {'address': address},
      );

  /// Exchanges [code] for a session of [address]; the reply sets the
  /// session cookie.
  _ida.Future<_ipxfl6ld.SignedInPerson> enterCode(
    String address,
    String code,
  ) => caller.callServerEndpoint<_ipxfl6ld.SignedInPerson>(
    'signIn',
    'enterCode',
    {
      'address': address,
      'code': code,
    },
  );

  /// Ends the cookie's session when its handle is [expectedSession].
  _ida.Future<_i2gxxhvz.SignOutOutcome> signOut(
    String expectedSession,
    String expectedInstallation,
  ) => caller.callServerEndpoint<_i2gxxhvz.SignOutOutcome>(
    'signIn',
    'signOut',
    {
      'expectedSession': expectedSession,
      'expectedInstallation': expectedInstallation,
    },
  );
}

class Client extends _isc.ServerpodClientShared {
  Client(
    String host, {
    dynamic securityContext,
    Duration? streamingConnectionTimeout,
    Duration? connectionTimeout,
    Function(
      _isc.MethodCallContext,
      Object,
      StackTrace,
    )?
    onFailedCall,
    Function(_isc.MethodCallContext)? onSucceededCall,
    bool? disconnectStreamsOnLostInternetConnection,
    _i85jenna.Client? httpClientOverride,
  }) : super(
         host,
         _il2as5qe.Protocol(),
         securityContext: securityContext,
         streamingConnectionTimeout: streamingConnectionTimeout,
         connectionTimeout: connectionTimeout,
         onFailedCall: onFailedCall,
         onSucceededCall: onSucceededCall,
         disconnectStreamsOnLostInternetConnection:
             disconnectStreamsOnLostInternetConnection,
         httpClientOverride: httpClientOverride,
       ) {
    alertConsole = EndpointAlertConsole(this);
    deadLetter = EndpointDeadLetter(this);
    firstAdmin = EndpointFirstAdmin(this);
    icinga2Stream = EndpointIcinga2Stream(this);
    incidentConsole = EndpointIncidentConsole(this);
    incidentOperator = EndpointIncidentOperator(this);
    mappingPreview = EndpointMappingPreview(this);
    me = EndpointMe(this);
    people = EndpointPeople(this);
    ruleSimulator = EndpointRuleSimulator(this);
    sessions = EndpointSessions(this);
    signIn = EndpointSignIn(this);
  }

  late final EndpointAlertConsole alertConsole;

  late final EndpointDeadLetter deadLetter;

  late final EndpointFirstAdmin firstAdmin;

  late final EndpointIcinga2Stream icinga2Stream;

  late final EndpointIncidentConsole incidentConsole;

  late final EndpointIncidentOperator incidentOperator;

  late final EndpointMappingPreview mappingPreview;

  late final EndpointMe me;

  late final EndpointPeople people;

  late final EndpointRuleSimulator ruleSimulator;

  late final EndpointSessions sessions;

  late final EndpointSignIn signIn;

  @override
  Map<String, _isc.EndpointRef> get endpointRefLookup => {
    'alertConsole': alertConsole,
    'deadLetter': deadLetter,
    'firstAdmin': firstAdmin,
    'icinga2Stream': icinga2Stream,
    'incidentConsole': incidentConsole,
    'incidentOperator': incidentOperator,
    'mappingPreview': mappingPreview,
    'me': me,
    'people': people,
    'ruleSimulator': ruleSimulator,
    'sessions': sessions,
    'signIn': signIn,
  };

  @override
  Map<String, _isc.ModuleEndpointCaller> get moduleLookup => {};
}
