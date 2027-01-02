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
import 'package:correlia_client/src/protocol/console_choice_kind.dart'
    as _iprd6ptg;
import 'package:correlia_client/src/protocol/console_incident_feed.dart'
    as _is3mhv3q;
import 'package:correlia_client/src/protocol/console_incident_member_refresh.dart'
    as _iizfhr57;
import 'package:correlia_client/src/protocol/console_incident_members.dart'
    as _in11s3mw;
import 'package:correlia_client/src/protocol/console_incident_query.dart'
    as _i4wzpmwz;
import 'package:correlia_client/src/protocol/console_incident_snapshot.dart'
    as _idamnoci;
import 'package:correlia_client/src/protocol/console_name_result.dart'
    as _ivn2g9st;
import 'package:correlia_client/src/protocol/current_person.dart' as _iayg33a8;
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
import 'package:correlia_client/src/protocol/person_role.dart' as _i6wpe16v;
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
import 'package:correlia_client/src/protocol/team_info.dart' as _i0yygsj8;
import 'package:correlia_client/src/protocol/team_member_page.dart'
    as _i2a601sk;
import 'package:http/http.dart' as _i85jenna;
import 'package:serverpod_auth_core_client/serverpod_auth_core_client.dart'
    as _iacc;
import 'package:serverpod_auth_idp_client/serverpod_auth_idp_client.dart'
    as _iaic;
import 'package:serverpod_client/serverpod_client.dart' as _isc;
import 'protocol.dart' as _il2as5qe;

/// The alert list, its activity and its wake-ups for signed-in people.
/// {@category Endpoint}
class EndpointAlertConsole extends _isc.EndpointRef {
  EndpointAlertConsole(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'alertConsole';

  /// Returns the firing alerts the person may read, bounded, and a handover cursor.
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

  /// Emits wake-ups while this client is subscribed and its session lasts.
  ///
  /// Listening is not activity: an open stream never keeps an idle session
  /// alive. The checks behind it look for the exact session that opened it, so
  /// another session of the same person cannot stand in for that one.
  _ida.Stream<_in8k0z4e.FeedWakeUp> wakeUps() =>
      caller.callStreamingServerEndpoint<
        _ida.Stream<_in8k0z4e.FeedWakeUp>,
        _in8k0z4e.FeedWakeUp
      >(
        'alertConsole',
        'wakeUps',
        {},
        {},
      );
}

/// Signs invited people in with an emailed code.
/// {@category Endpoint}
class EndpointCodeSignIn extends _isc.EndpointRef {
  EndpointCodeSignIn(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'codeSignIn';

  /// Asks for a sign-in code.
  ///
  /// The answer comes before the server looks at the address. It is the same
  /// whether or not the address was invited, and when the server is too busy
  /// to look. It proves neither that a mail was sent nor that a code was
  /// saved: a crash can lose the request. Ask again when no mail comes.
  _ida.Future<void> requestCode(String email) =>
      caller.callServerEndpoint<void>(
        'codeSignIn',
        'requestCode',
        {'email': email},
      );

  /// Signs in with the newest code sent to [email].
  _ida.Future<_iacc.AuthSuccess> signIn(
    String email,
    String code,
  ) => caller.callServerEndpoint<_iacc.AuthSuccess>(
    'codeSignIn',
    'signIn',
    {
      'email': email,
      'code': code,
    },
  );
}

/// Queue work for signed-in admins.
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

/// Lets the installer become the first admin.
/// {@category Endpoint}
class EndpointFirstAdmin extends _isc.EndpointRef {
  EndpointFirstAdmin(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'firstAdmin';

  /// Asks for a code for [email], with the token from the server log.
  _ida.Future<void> requestCode(
    String token,
    String email,
  ) => caller.callServerEndpoint<void>(
    'firstAdmin',
    'requestCode',
    {
      'token': token,
      'email': email,
    },
  );

  /// Becomes the first admin with the same token and the emailed [code].
  _ida.Future<_iacc.AuthSuccess> claim(
    String token,
    String email,
    String code,
  ) => caller.callServerEndpoint<_iacc.AuthSuccess>(
    'firstAdmin',
    'claim',
    {
      'token': token,
      'email': email,
      'code': code,
    },
  );
}

/// Icinga2 Event Streams status for signed-in operators and admins.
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

/// The incident list, its activity and its members for signed-in people.
/// {@category Endpoint}
class EndpointIncidentConsole extends _isc.EndpointRef {
  EndpointIncidentConsole(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'incidentConsole';

  /// Returns the incidents the person may read, exact counts and a cursor.
  ///
  /// With a [query] the window holds only its matches, in its order. A wrong
  /// text or opening time is refused before the read takes a place.
  _ida.Future<_idamnoci.ConsoleIncidentSnapshot> snapshot({
    _i4wzpmwz.ConsoleIncidentQuery? query,
  }) => caller.callServerEndpoint<_idamnoci.ConsoleIncidentSnapshot>(
    'incidentConsole',
    'snapshot',
    {'query': query},
  );

  /// Returns the next activity page with the current incident list and counts.
  ///
  /// A [query] changes the window only, never the activity or its updates.
  _ida.Future<_is3mhv3q.ConsoleIncidentFeed> feed(
    String cursor,
    int limit, {
    _i4wzpmwz.ConsoleIncidentQuery? query,
  }) => caller.callServerEndpoint<_is3mhv3q.ConsoleIncidentFeed>(
    'incidentConsole',
    'feed',
    {
      'cursor': cursor,
      'limit': limit,
      'query': query,
    },
  );

  /// Returns the first 50 names of [kind] that start with [prefix].
  ///
  /// Only names that the person may read take part. A wrong prefix is refused
  /// before the read takes a place.
  _ida.Future<_ivn2g9st.ConsoleNameResult> choices(
    _iprd6ptg.ConsoleChoiceKind kind,
    String prefix,
  ) => caller.callServerEndpoint<_ivn2g9st.ConsoleNameResult>(
    'incidentConsole',
    'choices',
    {
      'kind': kind,
      'prefix': prefix,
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

  /// Saves the incident list at the address [description] as [name] for the
  /// caller, who may have ten.
  ///
  /// The address is kept as it is. It is never opened or checked here, so a
  /// caller learns nothing about what it names.
  _ida.Future<void> saveView(
    String name,
    String description,
  ) => caller.callServerEndpoint<void>(
    'incidentConsole',
    'saveView',
    {
      'name': name,
      'description': description,
    },
  );

  /// Removes the caller's own saved view [id].
  ///
  /// An ID means something only together with the signed-in person. Anyone
  /// else's ID, a wrong one and one that is already gone get the same success.
  _ida.Future<void> removeView(String id) => caller.callServerEndpoint<void>(
    'incidentConsole',
    'removeView',
    {'id': id},
  );
}

/// Incident actions and private notes, for operators of every incident named.
/// {@category Endpoint}
class EndpointIncidentOperator extends _isc.EndpointRef {
  EndpointIncidentOperator(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'incidentOperator';

  /// Takes ownership for the person who makes this call.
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

/// Read-only preview of an active or draft generic mapping, for signed-in
/// operators and admins.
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

/// Tells signed-in people who they are.
/// {@category Endpoint}
class EndpointMe extends _isc.EndpointRef {
  EndpointMe(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'me';

  /// Returns the caller's own address and current role.
  _ida.Future<_iayg33a8.CurrentPerson> get() =>
      caller.callServerEndpoint<_iayg33a8.CurrentPerson>(
        'me',
        'get',
        {},
      );
}

/// Lets admins manage who can sign in and with which role.
/// {@category Endpoint}
class EndpointPeople extends _isc.EndpointRef {
  EndpointPeople(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'people';

  /// Lets [email] sign in as [role].
  _ida.Future<void> invite(
    String email,
    _i6wpe16v.PersonRole role,
  ) => caller.callServerEndpoint<void>(
    'people',
    'invite',
    {
      'email': email,
      'role': role,
    },
  );

  /// Gives the person with [email] another [role].
  _ida.Future<void> changeRole(
    String email,
    _i6wpe16v.PersonRole role,
  ) => caller.callServerEndpoint<void>(
    'people',
    'changeRole',
    {
      'email': email,
      'role': role,
    },
  );

  /// Ends the access of the person with [email].
  _ida.Future<void> remove(String email) => caller.callServerEndpoint<void>(
    'people',
    'remove',
    {'email': email},
  );
}

/// Read-only simulation of one event for signed-in operators and admins, with
/// an opt-in correlation preview.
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
  /// it the active snapshot's rules run. A stored event that the person may not
  /// read is `event_not_found`, like a missing one. Input and lookup failures are a
  /// [SimulationError] in the result. A caller without access gets an
  /// exception, and an infrastructure failure, such as a database timeout,
  /// reaches the caller as an RPC error.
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

/// Lets admins create and name teams and set who is in them.
///
/// Every call needs an active installation admin. Being an operator of a team
/// is not enough. Anyone else who is signed in gets [PeopleRefusal.notAdmin],
/// whatever values they sent. Serverpod refuses a request without a required
/// parameter before that check.
/// {@category Endpoint}
class EndpointTeams extends _isc.EndpointRef {
  EndpointTeams(_isc.EndpointCaller caller) : super(caller);

  @override
  String get name => 'teams';

  /// Registers a team with the permanent [key] and the display [name].
  ///
  /// Work that already carries the key belongs to the team from the next read.
  _ida.Future<_i0yygsj8.TeamInfo> create(
    String key,
    String name,
  ) => caller.callServerEndpoint<_i0yygsj8.TeamInfo>(
    'teams',
    'create',
    {
      'key': key,
      'name': name,
    },
  );

  /// Gives the team with [key] another display [name].
  _ida.Future<_i0yygsj8.TeamInfo> rename(
    String key,
    String name,
  ) => caller.callServerEndpoint<_i0yygsj8.TeamInfo>(
    'teams',
    'rename',
    {
      'key': key,
      'name': name,
    },
  );

  /// Returns the first 50 teams whose name starts with [prefix].
  _ida.Future<List<_i0yygsj8.TeamInfo>> search(String prefix) =>
      caller.callServerEndpoint<List<_i0yygsj8.TeamInfo>>(
        'teams',
        'search',
        {'prefix': prefix},
      );

  /// Returns up to 50 members of the team with [key], after the ID [after].
  _ida.Future<_i2a601sk.TeamMemberPage> listMembers(
    String key,
    String? after,
  ) => caller.callServerEndpoint<_i2a601sk.TeamMemberPage>(
    'teams',
    'listMembers',
    {
      'key': key,
      'after': after,
    },
  );

  /// Gives the person with [email] the team [role] `viewer` or `operator`, or
  /// takes their role in this team away when it is `remove`.
  _ida.Future<void> setMember(
    String key,
    String email,
    String role,
  ) => caller.callServerEndpoint<void>(
    'teams',
    'setMember',
    {
      'key': key,
      'email': email,
      'role': role,
    },
  );
}

class Modules {
  Modules(Client client) {
    serverpod_auth_idp = _iaic.Caller(client);
    serverpod_auth_core = _iacc.Caller(client);
  }

  late final _iaic.Caller serverpod_auth_idp;

  late final _iacc.Caller serverpod_auth_core;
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
    codeSignIn = EndpointCodeSignIn(this);
    deadLetter = EndpointDeadLetter(this);
    firstAdmin = EndpointFirstAdmin(this);
    icinga2Stream = EndpointIcinga2Stream(this);
    incidentConsole = EndpointIncidentConsole(this);
    incidentOperator = EndpointIncidentOperator(this);
    mappingPreview = EndpointMappingPreview(this);
    me = EndpointMe(this);
    people = EndpointPeople(this);
    ruleSimulator = EndpointRuleSimulator(this);
    teams = EndpointTeams(this);
    modules = Modules(this);
  }

  late final EndpointAlertConsole alertConsole;

  late final EndpointCodeSignIn codeSignIn;

  late final EndpointDeadLetter deadLetter;

  late final EndpointFirstAdmin firstAdmin;

  late final EndpointIcinga2Stream icinga2Stream;

  late final EndpointIncidentConsole incidentConsole;

  late final EndpointIncidentOperator incidentOperator;

  late final EndpointMappingPreview mappingPreview;

  late final EndpointMe me;

  late final EndpointPeople people;

  late final EndpointRuleSimulator ruleSimulator;

  late final EndpointTeams teams;

  late final Modules modules;

  @override
  Map<String, _isc.EndpointRef> get endpointRefLookup => {
    'alertConsole': alertConsole,
    'codeSignIn': codeSignIn,
    'deadLetter': deadLetter,
    'firstAdmin': firstAdmin,
    'icinga2Stream': icinga2Stream,
    'incidentConsole': incidentConsole,
    'incidentOperator': incidentOperator,
    'mappingPreview': mappingPreview,
    'me': me,
    'people': people,
    'ruleSimulator': ruleSimulator,
    'teams': teams,
  };

  @override
  Map<String, _isc.ModuleEndpointCaller> get moduleLookup => {
    'serverpod_auth_idp': modules.serverpod_auth_idp,
    'serverpod_auth_core': modules.serverpod_auth_core,
  };
}
