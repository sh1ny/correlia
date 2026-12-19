/* AUTOMATICALLY GENERATED CODE DO NOT MODIFY */
/*   To generate run: "serverpod generate"    */

// ignore_for_file: implementation_imports
// ignore_for_file: library_private_types_in_public_api
// ignore_for_file: non_constant_identifier_names
// ignore_for_file: public_member_api_docs
// ignore_for_file: type_literal_in_constant_pattern
// ignore_for_file: use_super_parameters
// ignore_for_file: invalid_use_of_internal_member
// ignore_for_file: no_leading_underscores_for_local_identifiers

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'dart:async' as _ida;
import 'dart:io' as _idi;
import 'package:correlia_server/src/generated/alert_snapshot.dart' as _idgsfjfz;
import 'package:correlia_server/src/generated/console_incident_feed.dart'
    as _ifhmnll2;
import 'package:correlia_server/src/generated/console_incident_member_refresh.dart'
    as _igcm0bvk;
import 'package:correlia_server/src/generated/console_incident_members.dart'
    as _io1tw87v;
import 'package:correlia_server/src/generated/console_incident_snapshot.dart'
    as _iaasog7e;
import 'package:correlia_server/src/generated/feed_page.dart' as _iz0uuwqz;
import 'package:correlia_server/src/generated/feed_wake_up.dart' as _iusodja6;
import 'package:correlia_server/src/generated/icinga2_consumer_status.dart'
    as _i12hxr9i;
import 'package:correlia_server/src/generated/incident_action_result.dart'
    as _iz24utl7;
import 'package:correlia_server/src/generated/incident_operator_notes_page.dart'
    as _iic7hlfq;
import 'package:correlia_server/src/generated/mapping_preview_result.dart'
    as _i53f9ie1;
import 'package:correlia_server/src/generated/person_page.dart' as _i7kc42lc;
import 'package:correlia_server/src/generated/person_summary.dart' as _iz1sn0s6;
import 'package:correlia_server/src/generated/queue/queue_failure_filter.dart'
    as _irxla14l;
import 'package:correlia_server/src/generated/queue/queue_failure_kind.dart'
    as _ielmb4fd;
import 'package:correlia_server/src/generated/queue/queue_failure_page.dart'
    as _ilv3nbu0;
import 'package:correlia_server/src/generated/queue/queue_replay_result.dart'
    as _itu880k2;
import 'package:correlia_server/src/generated/queue/queue_status.dart'
    as _i2fnyk4d;
import 'package:correlia_server/src/generated/rule_simulation_result.dart'
    as _ilwqz2br;
import 'package:correlia_server/src/generated/session_ended.dart' as _i0zzua54;
import 'package:correlia_server/src/generated/session_summary.dart'
    as _icf6lhjc;
import 'package:correlia_server/src/generated/sign_out_outcome.dart'
    as _igbrp814;
import 'package:correlia_server/src/generated/signed_in_person.dart'
    as _iqby5lv1;
import 'package:serverpod/serverpod.dart' as _is;
import 'package:serverpod_test/serverpod_test.dart' as _ist;
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/generated/endpoints.dart';
export 'package:serverpod_test/serverpod_test_public_exports.dart';

/// Creates a new test group that takes a callback that can be used to write tests.
/// The callback has two parameters: `sessionBuilder` and `endpoints`.
/// `sessionBuilder` is used to build a `Session` object that represents the server state during an endpoint call and is used to set up scenarios.
/// `endpoints` contains all your Serverpod endpoints and lets you call them:
/// ```dart
/// withServerpod('Given Example endpoint', (sessionBuilder, endpoints) {
///   test('when calling `hello` then should return greeting', () async {
///     final greeting = await endpoints.example.hello(sessionBuilder, 'Michael');
///     expect(greeting, 'Hello Michael');
///   });
/// });
/// ```
///
/// **Configuration options**
///
/// [applyMigrations] Whether pending migrations should be applied when starting Serverpod. Defaults to `true`
///
/// [enableSessionLogging] Whether session logging should be enabled. Defaults to `false`
///
/// [ephemeralDatabase] Whether this group gets its own empty database, created when the group starts and dropped when it finishes. Defaults to `true`.
/// Set this to `false` to use the database configured for [runMode], including a previously seeded database. [configOverride] can still replace that database. The configured database is not created or dropped, so groups that share it cannot run in parallel. [rollbackDatabase] still controls whether writes inside the group are rolled back.
///
/// [rollbackDatabase] Options for when to rollback the database during the test lifecycle.
/// By default `withServerpod` does all database operations inside a transaction that is rolled back after each `test` case.
/// Just like the following enum describes, the behavior of the automatic rollbacks can be configured:
/// ```dart
/// /// Options for when to rollback the database during the test lifecycle.
/// enum RollbackDatabase {
///   /// After each test. This is the default.
///   afterEach,
///
///   /// After all tests.
///   afterAll,
///
///   /// Disable rolling back the database.
///   disabled,
/// }
/// ```
///
/// [runMode] The run mode that Serverpod should be running in. Defaults to `test`.
///
/// [serverpodLoggingMode] The logging mode used when creating Serverpod. Defaults to `ServerpodLoggingMode.normal`
///
/// [serverpodStartTimeout] The timeout to use when starting Serverpod, which connects to the database among other things. Defaults to `Duration(seconds: 120)`.
///
/// [testServerOutputMode] Options for controlling test server output during test execution. Defaults to `TestServerOutputMode.normal`.
/// ```dart
/// /// Options for controlling test server output during test execution.
/// enum TestServerOutputMode {
///   /// Default mode - only stderr is printed (stdout suppressed).
///   /// This hides normal startup/shutdown logs while preserving error messages.
///   normal,
///
///   /// All logging - both stdout and stderr are printed.
///   /// Useful for debugging when you need to see all server output.
///   verbose,
///
///   /// No logging - both stdout and stderr are suppressed.
///   /// Completely silent mode, useful when you don't want any server output.
///   silent,
/// }
/// ```
///
/// [configOverride] A function to override the server configuration. This function is called with
/// the default server configuration after it is loaded from the config/ directory
/// and before it is used to start the server. Use this to override particular
/// settings in the server configuration.
///
/// [databaseInterceptor] Optional interceptor that replaces the default database for each session.
/// See [Serverpod.databaseInterceptor] for more information.
///
/// [testGroupTagsOverride] By default Serverpod test tools tags the `withServerpod` test group with `"integration"`.
/// This is to provide a simple way to only run unit or integration tests.
/// This property allows this tag to be overridden to something else. Defaults to `['integration']`.
///
/// [experimentalFeatures] Optionally specify experimental features. See [Serverpod] for more information.
///
/// [serverDirectory] The server package directory `config/<runMode>.yaml`, `config/passwords.yaml`,
/// and `migrations/<module>/...` are resolved against. Defaults to
/// [Directory.current] at the time the test boots. Pass this when the test
/// isolate's cwd is not the server package root (e.g. running tests from a
/// workspace parent directory) so config and migrations are still loaded
/// from the right place.
@_ist.isTestGroup
void withServerpod(
  String testGroupName,
  _ist.TestClosure<TestEndpoints> testClosure, {
  bool? applyMigrations,
  _is.ServerpodConfig Function(_is.ServerpodConfig)? configOverride,
  _is.DatabaseInterceptor? databaseInterceptor,
  bool? enableSessionLogging,
  bool? ephemeralDatabase,
  _is.ExperimentalFeatures? experimentalFeatures,
  _ist.RollbackDatabase? rollbackDatabase,
  String? runMode,
  _is.RuntimeParametersListBuilder? runtimeParametersBuilder,
  _idi.Directory? serverDirectory,
  _is.ServerpodLoggingMode? serverpodLoggingMode,
  Duration? serverpodStartTimeout,
  List<String>? testGroupTagsOverride,
  _ist.TestServerOutputMode? testServerOutputMode,
}) {
  _ist.buildWithServerpod<_InternalTestEndpoints>(
    testGroupName,
    _ist.TestServerpod(
      testEndpoints: _InternalTestEndpoints(),
      endpoints: Endpoints(),
      serializationManager: Protocol(),
      runMode: runMode,
      applyMigrations: applyMigrations,
      ephemeralDatabase: ephemeralDatabase,
      isDatabaseEnabled: true,
      serverpodLoggingMode: serverpodLoggingMode,
      testServerOutputMode: testServerOutputMode,
      serverDirectory: serverDirectory,
      experimentalFeatures: experimentalFeatures,
      configOverride: configOverride,
      runtimeParametersBuilder: runtimeParametersBuilder,
      databaseInterceptor: databaseInterceptor,
    ),
    maybeRollbackDatabase: rollbackDatabase,
    maybeEnableSessionLogging: enableSessionLogging,
    maybeTestGroupTagsOverride: testGroupTagsOverride,
    maybeServerpodStartTimeout: serverpodStartTimeout,
    maybeTestServerOutputMode: testServerOutputMode,
  )(testClosure);
}

class TestEndpoints {
  late final _AlertConsoleEndpoint alertConsole;

  late final _DeadLetterEndpoint deadLetter;

  late final _FirstAdminEndpoint firstAdmin;

  late final _Icinga2StreamEndpoint icinga2Stream;

  late final _IncidentConsoleEndpoint incidentConsole;

  late final _IncidentOperatorEndpoint incidentOperator;

  late final _MappingPreviewEndpoint mappingPreview;

  late final _MeEndpoint me;

  late final _PeopleEndpoint people;

  late final _RuleSimulatorEndpoint ruleSimulator;

  late final _SessionsEndpoint sessions;

  late final _SignInEndpoint signIn;
}

class _InternalTestEndpoints extends TestEndpoints
    implements _ist.InternalTestEndpoints {
  @override
  void initialize(
    _is.SerializationManager serializationManager,
    _is.EndpointDispatch endpoints,
  ) {
    alertConsole = _AlertConsoleEndpoint(
      endpoints,
      serializationManager,
    );
    deadLetter = _DeadLetterEndpoint(
      endpoints,
      serializationManager,
    );
    firstAdmin = _FirstAdminEndpoint(
      endpoints,
      serializationManager,
    );
    icinga2Stream = _Icinga2StreamEndpoint(
      endpoints,
      serializationManager,
    );
    incidentConsole = _IncidentConsoleEndpoint(
      endpoints,
      serializationManager,
    );
    incidentOperator = _IncidentOperatorEndpoint(
      endpoints,
      serializationManager,
    );
    mappingPreview = _MappingPreviewEndpoint(
      endpoints,
      serializationManager,
    );
    me = _MeEndpoint(
      endpoints,
      serializationManager,
    );
    people = _PeopleEndpoint(
      endpoints,
      serializationManager,
    );
    ruleSimulator = _RuleSimulatorEndpoint(
      endpoints,
      serializationManager,
    );
    sessions = _SessionsEndpoint(
      endpoints,
      serializationManager,
    );
    signIn = _SignInEndpoint(
      endpoints,
      serializationManager,
    );
  }
}

class _AlertConsoleEndpoint {
  _AlertConsoleEndpoint(
    this._endpointDispatch,
    this._serializationManager,
  );

  final _is.EndpointDispatch _endpointDispatch;

  final _is.SerializationManager _serializationManager;

  _ida.Future<_idgsfjfz.AlertSnapshot> snapshot(
    _ist.TestSessionBuilder sessionBuilder,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'alertConsole',
            method: 'snapshot',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'alertConsole',
          methodName: 'snapshot',
          parameters: _ist.testObjectToJson({}),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_idgsfjfz.AlertSnapshot>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_iz0uuwqz.FeedPage> feed(
    _ist.TestSessionBuilder sessionBuilder,
    String cursor,
    int limit,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'alertConsole',
            method: 'feed',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'alertConsole',
          methodName: 'feed',
          parameters: _ist.testObjectToJson({
            'cursor': cursor,
            'limit': limit,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iz0uuwqz.FeedPage>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Stream<_iusodja6.FeedWakeUp> wakeUps(
    _ist.TestSessionBuilder sessionBuilder,
    String expectedSession,
  ) {
    var _localTestStreamManager =
        _ist.TestStreamManager<_iusodja6.FeedWakeUp>();
    _ist.callStreamFunctionAndHandleExceptions(
      () async {
        var _localUniqueSession =
            (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
              endpoint: 'alertConsole',
              method: 'wakeUps',
            );
        var _localCallContext = await _endpointDispatch
            .getMethodStreamCallContext(
              createSessionCallback: (_) => _localUniqueSession,
              endpointPath: 'alertConsole',
              methodName: 'wakeUps',
              arguments: {'expectedSession': expectedSession},
              requestedInputStreams: [],
              serializationManager: _serializationManager,
            );
        await _localTestStreamManager.callStreamMethod(
          _localCallContext,
          _localUniqueSession,
          {},
        );
      },
      _localTestStreamManager.outputStreamController,
    );
    return _localTestStreamManager.outputStreamController.stream;
  }
}

class _DeadLetterEndpoint {
  _DeadLetterEndpoint(
    this._endpointDispatch,
    this._serializationManager,
  );

  final _is.EndpointDispatch _endpointDispatch;

  final _is.SerializationManager _serializationManager;

  _ida.Future<_ilv3nbu0.QueueFailurePage> list(
    _ist.TestSessionBuilder sessionBuilder,
    _irxla14l.QueueFailureFilter filter, {
    required int limit,
    String? continuation,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'deadLetter',
            method: 'list',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'deadLetter',
          methodName: 'list',
          parameters: _ist.testObjectToJson({
            'filter': filter,
            'limit': limit,
            'continuation': continuation,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_ilv3nbu0.QueueFailurePage>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_itu880k2.QueueReplayResult> replay(
    _ist.TestSessionBuilder sessionBuilder,
    _ielmb4fd.QueueFailureKind kind,
    int occurrence,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'deadLetter',
            method: 'replay',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'deadLetter',
          methodName: 'replay',
          parameters: _ist.testObjectToJson({
            'kind': kind,
            'occurrence': occurrence,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_itu880k2.QueueReplayResult>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_itu880k2.QueueReplayResult> replayBatch(
    _ist.TestSessionBuilder sessionBuilder,
    _irxla14l.QueueFailureFilter filter, {
    required int limit,
    String? continuation,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'deadLetter',
            method: 'replayBatch',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'deadLetter',
          methodName: 'replayBatch',
          parameters: _ist.testObjectToJson({
            'filter': filter,
            'limit': limit,
            'continuation': continuation,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_itu880k2.QueueReplayResult>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_i2fnyk4d.QueueStatus> status(
    _ist.TestSessionBuilder sessionBuilder,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'deadLetter',
            method: 'status',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'deadLetter',
          methodName: 'status',
          parameters: _ist.testObjectToJson({}),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_i2fnyk4d.QueueStatus>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }
}

class _FirstAdminEndpoint {
  _FirstAdminEndpoint(
    this._endpointDispatch,
    this._serializationManager,
  );

  final _is.EndpointDispatch _endpointDispatch;

  final _is.SerializationManager _serializationManager;

  _ida.Future<void> requestCode(
    _ist.TestSessionBuilder sessionBuilder,
    String token,
    String address,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'firstAdmin',
            method: 'requestCode',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'firstAdmin',
          methodName: 'requestCode',
          parameters: _ist.testObjectToJson({
            'token': token,
            'address': address,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<void>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_iqby5lv1.SignedInPerson> enterCode(
    _ist.TestSessionBuilder sessionBuilder,
    String token,
    String address,
    String code,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'firstAdmin',
            method: 'enterCode',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'firstAdmin',
          methodName: 'enterCode',
          parameters: _ist.testObjectToJson({
            'token': token,
            'address': address,
            'code': code,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iqby5lv1.SignedInPerson>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }
}

class _Icinga2StreamEndpoint {
  _Icinga2StreamEndpoint(
    this._endpointDispatch,
    this._serializationManager,
  );

  final _is.EndpointDispatch _endpointDispatch;

  final _is.SerializationManager _serializationManager;

  _ida.Future<_i12hxr9i.Icinga2ConsumerStatus?> status(
    _ist.TestSessionBuilder sessionBuilder,
    _is.UuidValue sourceId,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'icinga2Stream',
            method: 'status',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'icinga2Stream',
          methodName: 'status',
          parameters: _ist.testObjectToJson({'sourceId': sourceId}),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_i12hxr9i.Icinga2ConsumerStatus?>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }
}

class _IncidentConsoleEndpoint {
  _IncidentConsoleEndpoint(
    this._endpointDispatch,
    this._serializationManager,
  );

  final _is.EndpointDispatch _endpointDispatch;

  final _is.SerializationManager _serializationManager;

  _ida.Future<_iaasog7e.ConsoleIncidentSnapshot> snapshot(
    _ist.TestSessionBuilder sessionBuilder,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'incidentConsole',
            method: 'snapshot',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'incidentConsole',
          methodName: 'snapshot',
          parameters: _ist.testObjectToJson({}),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iaasog7e.ConsoleIncidentSnapshot>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_ifhmnll2.ConsoleIncidentFeed> feed(
    _ist.TestSessionBuilder sessionBuilder,
    String cursor,
    int limit,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'incidentConsole',
            method: 'feed',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'incidentConsole',
          methodName: 'feed',
          parameters: _ist.testObjectToJson({
            'cursor': cursor,
            'limit': limit,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_ifhmnll2.ConsoleIncidentFeed>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_io1tw87v.ConsoleIncidentMembers> members(
    _ist.TestSessionBuilder sessionBuilder,
    String incidentId, {
    String? cursor,
    String? afterPlacement,
    String? throughPlacement,
    List<String>? excludedIds,
    int? limit,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'incidentConsole',
            method: 'members',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'incidentConsole',
          methodName: 'members',
          parameters: _ist.testObjectToJson({
            'incidentId': incidentId,
            'cursor': cursor,
            'afterPlacement': afterPlacement,
            'throughPlacement': throughPlacement,
            'excludedIds': excludedIds,
            'limit': limit,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_io1tw87v.ConsoleIncidentMembers>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_igcm0bvk.ConsoleIncidentMemberRefresh> refresh(
    _ist.TestSessionBuilder sessionBuilder,
    String incidentId,
    List<String> alertIds, {
    required bool includeRelated,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'incidentConsole',
            method: 'refresh',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'incidentConsole',
          methodName: 'refresh',
          parameters: _ist.testObjectToJson({
            'incidentId': incidentId,
            'alertIds': alertIds,
            'includeRelated': includeRelated,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_igcm0bvk.ConsoleIncidentMemberRefresh>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }
}

class _IncidentOperatorEndpoint {
  _IncidentOperatorEndpoint(
    this._endpointDispatch,
    this._serializationManager,
  );

  final _is.EndpointDispatch _endpointDispatch;

  final _is.SerializationManager _serializationManager;

  _ida.Future<_iz24utl7.IncidentActionResult> acknowledge(
    _ist.TestSessionBuilder sessionBuilder, {
    required String incidentId,
    required String expectedVersion,
    required String requestId,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'incidentOperator',
            method: 'acknowledge',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'incidentOperator',
          methodName: 'acknowledge',
          parameters: _ist.testObjectToJson({
            'incidentId': incidentId,
            'expectedVersion': expectedVersion,
            'requestId': requestId,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iz24utl7.IncidentActionResult>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_iz24utl7.IncidentActionResult> unacknowledge(
    _ist.TestSessionBuilder sessionBuilder, {
    required String incidentId,
    required String expectedVersion,
    required String requestId,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'incidentOperator',
            method: 'unacknowledge',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'incidentOperator',
          methodName: 'unacknowledge',
          parameters: _ist.testObjectToJson({
            'incidentId': incidentId,
            'expectedVersion': expectedVersion,
            'requestId': requestId,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iz24utl7.IncidentActionResult>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_iz24utl7.IncidentActionResult> close(
    _ist.TestSessionBuilder sessionBuilder, {
    required String incidentId,
    required String expectedVersion,
    required String requestId,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'incidentOperator',
            method: 'close',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'incidentOperator',
          methodName: 'close',
          parameters: _ist.testObjectToJson({
            'incidentId': incidentId,
            'expectedVersion': expectedVersion,
            'requestId': requestId,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iz24utl7.IncidentActionResult>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_iz24utl7.IncidentActionResult> merge(
    _ist.TestSessionBuilder sessionBuilder, {
    required String incidentId,
    required String expectedVersion,
    required String targetIncidentId,
    required String targetExpectedVersion,
    required String requestId,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'incidentOperator',
            method: 'merge',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'incidentOperator',
          methodName: 'merge',
          parameters: _ist.testObjectToJson({
            'incidentId': incidentId,
            'expectedVersion': expectedVersion,
            'targetIncidentId': targetIncidentId,
            'targetExpectedVersion': targetExpectedVersion,
            'requestId': requestId,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iz24utl7.IncidentActionResult>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_iz24utl7.IncidentActionResult> split(
    _ist.TestSessionBuilder sessionBuilder, {
    required String incidentId,
    required String expectedVersion,
    required String alertId,
    required String requestId,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'incidentOperator',
            method: 'split',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'incidentOperator',
          methodName: 'split',
          parameters: _ist.testObjectToJson({
            'incidentId': incidentId,
            'expectedVersion': expectedVersion,
            'alertId': alertId,
            'requestId': requestId,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iz24utl7.IncidentActionResult>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_iz24utl7.IncidentActionResult> link(
    _ist.TestSessionBuilder sessionBuilder, {
    required String incidentId,
    required String expectedVersion,
    required String relatedIncidentId,
    required String relatedExpectedVersion,
    required String requestId,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'incidentOperator',
            method: 'link',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'incidentOperator',
          methodName: 'link',
          parameters: _ist.testObjectToJson({
            'incidentId': incidentId,
            'expectedVersion': expectedVersion,
            'relatedIncidentId': relatedIncidentId,
            'relatedExpectedVersion': relatedExpectedVersion,
            'requestId': requestId,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iz24utl7.IncidentActionResult>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_iz24utl7.IncidentActionResult> addNote(
    _ist.TestSessionBuilder sessionBuilder, {
    required String incidentId,
    required String expectedVersion,
    required String requestId,
    required String body,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'incidentOperator',
            method: 'addNote',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'incidentOperator',
          methodName: 'addNote',
          parameters: _ist.testObjectToJson({
            'incidentId': incidentId,
            'expectedVersion': expectedVersion,
            'requestId': requestId,
            'body': body,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iz24utl7.IncidentActionResult>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_iic7hlfq.IncidentOperatorNotesPage> listNotes(
    _ist.TestSessionBuilder sessionBuilder, {
    required String incidentId,
    String? afterVersion,
    int? limit,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'incidentOperator',
            method: 'listNotes',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'incidentOperator',
          methodName: 'listNotes',
          parameters: _ist.testObjectToJson({
            'incidentId': incidentId,
            'afterVersion': afterVersion,
            'limit': limit,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iic7hlfq.IncidentOperatorNotesPage>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }
}

class _MappingPreviewEndpoint {
  _MappingPreviewEndpoint(
    this._endpointDispatch,
    this._serializationManager,
  );

  final _is.EndpointDispatch _endpointDispatch;

  final _is.SerializationManager _serializationManager;

  _ida.Future<_i53f9ie1.MappingPreviewResult> preview(
    _ist.TestSessionBuilder sessionBuilder,
    String sourceId,
    String sample, {
    String? draftMapping,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'mappingPreview',
            method: 'preview',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'mappingPreview',
          methodName: 'preview',
          parameters: _ist.testObjectToJson({
            'sourceId': sourceId,
            'sample': sample,
            'draftMapping': draftMapping,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_i53f9ie1.MappingPreviewResult>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }
}

class _MeEndpoint {
  _MeEndpoint(
    this._endpointDispatch,
    this._serializationManager,
  );

  final _is.EndpointDispatch _endpointDispatch;

  final _is.SerializationManager _serializationManager;

  _ida.Future<_iqby5lv1.SignedInPerson> whoAmI(
    _ist.TestSessionBuilder sessionBuilder,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'me',
            method: 'whoAmI',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'me',
          methodName: 'whoAmI',
          parameters: _ist.testObjectToJson({}),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iqby5lv1.SignedInPerson>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }
}

class _PeopleEndpoint {
  _PeopleEndpoint(
    this._endpointDispatch,
    this._serializationManager,
  );

  final _is.EndpointDispatch _endpointDispatch;

  final _is.SerializationManager _serializationManager;

  _ida.Future<_i7kc42lc.PersonPage> list(
    _ist.TestSessionBuilder sessionBuilder,
    int limit, {
    String? cursor,
    String? addressPrefix,
    String? namePrefix,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'people',
            method: 'list',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'people',
          methodName: 'list',
          parameters: _ist.testObjectToJson({
            'limit': limit,
            'cursor': cursor,
            'addressPrefix': addressPrefix,
            'namePrefix': namePrefix,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_i7kc42lc.PersonPage>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_iz1sn0s6.PersonSummary> invite(
    _ist.TestSessionBuilder sessionBuilder,
    String address,
    String role, {
    String? displayName,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'people',
            method: 'invite',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'people',
          methodName: 'invite',
          parameters: _ist.testObjectToJson({
            'address': address,
            'role': role,
            'displayName': displayName,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iz1sn0s6.PersonSummary>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<void> changeRole(
    _ist.TestSessionBuilder sessionBuilder,
    int personId,
    String role,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'people',
            method: 'changeRole',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'people',
          methodName: 'changeRole',
          parameters: _ist.testObjectToJson({
            'personId': personId,
            'role': role,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<void>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<void> remove(
    _ist.TestSessionBuilder sessionBuilder,
    int personId,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'people',
            method: 'remove',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'people',
          methodName: 'remove',
          parameters: _ist.testObjectToJson({'personId': personId}),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<void>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<void> endSessions(
    _ist.TestSessionBuilder sessionBuilder,
    int personId,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'people',
            method: 'endSessions',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'people',
          methodName: 'endSessions',
          parameters: _ist.testObjectToJson({'personId': personId}),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<void>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }
}

class _RuleSimulatorEndpoint {
  _RuleSimulatorEndpoint(
    this._endpointDispatch,
    this._serializationManager,
  );

  final _is.EndpointDispatch _endpointDispatch;

  final _is.SerializationManager _serializationManager;

  _ida.Future<_ilwqz2br.RuleSimulationResult> simulate(
    _ist.TestSessionBuilder sessionBuilder, {
    String? eventJson,
    String? eventId,
    String? observedAt,
    String? disposition,
    String? draftMatcher,
    bool? includeCorrelation,
    String? draftCorrelation,
  }) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'ruleSimulator',
            method: 'simulate',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'ruleSimulator',
          methodName: 'simulate',
          parameters: _ist.testObjectToJson({
            'eventJson': eventJson,
            'eventId': eventId,
            'observedAt': observedAt,
            'disposition': disposition,
            'draftMatcher': draftMatcher,
            'includeCorrelation': includeCorrelation,
            'draftCorrelation': draftCorrelation,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_ilwqz2br.RuleSimulationResult>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }
}

class _SessionsEndpoint {
  _SessionsEndpoint(
    this._endpointDispatch,
    this._serializationManager,
  );

  final _is.EndpointDispatch _endpointDispatch;

  final _is.SerializationManager _serializationManager;

  _ida.Future<List<_icf6lhjc.SessionSummary>> listMine(
    _ist.TestSessionBuilder sessionBuilder,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'sessions',
            method: 'listMine',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'sessions',
          methodName: 'listMine',
          parameters: _ist.testObjectToJson({}),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<List<_icf6lhjc.SessionSummary>>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_i0zzua54.SessionEnded> end(
    _ist.TestSessionBuilder sessionBuilder,
    String handle,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'sessions',
            method: 'end',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'sessions',
          methodName: 'end',
          parameters: _ist.testObjectToJson({'handle': handle}),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_i0zzua54.SessionEnded>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<void> endAllOthers(_ist.TestSessionBuilder sessionBuilder) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'sessions',
            method: 'endAllOthers',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'sessions',
          methodName: 'endAllOthers',
          parameters: _ist.testObjectToJson({}),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<void>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }
}

class _SignInEndpoint {
  _SignInEndpoint(
    this._endpointDispatch,
    this._serializationManager,
  );

  final _is.EndpointDispatch _endpointDispatch;

  final _is.SerializationManager _serializationManager;

  _ida.Future<void> requestCode(
    _ist.TestSessionBuilder sessionBuilder,
    String address,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'signIn',
            method: 'requestCode',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'signIn',
          methodName: 'requestCode',
          parameters: _ist.testObjectToJson({'address': address}),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<void>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_iqby5lv1.SignedInPerson> enterCode(
    _ist.TestSessionBuilder sessionBuilder,
    String address,
    String code,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'signIn',
            method: 'enterCode',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'signIn',
          methodName: 'enterCode',
          parameters: _ist.testObjectToJson({
            'address': address,
            'code': code,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_iqby5lv1.SignedInPerson>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }

  _ida.Future<_igbrp814.SignOutOutcome> signOut(
    _ist.TestSessionBuilder sessionBuilder,
    String expectedSession,
    String expectedInstallation,
  ) async {
    return _ist.callAwaitableFunctionAndHandleExceptions(() async {
      var _localUniqueSession =
          (sessionBuilder as _ist.InternalTestSessionBuilder).internalBuild(
            endpoint: 'signIn',
            method: 'signOut',
          );
      try {
        var _localCallContext = await _endpointDispatch.getMethodCallContext(
          createSessionCallback: (_) => _localUniqueSession,
          endpointPath: 'signIn',
          methodName: 'signOut',
          parameters: _ist.testObjectToJson({
            'expectedSession': expectedSession,
            'expectedInstallation': expectedInstallation,
          }),
          serializationManager: _serializationManager,
        );
        var _localReturnValue =
            await (_localCallContext.method.call(
                  _localUniqueSession,
                  _localCallContext.arguments,
                )
                as _ida.Future<_igbrp814.SignOutOutcome>);
        return _localReturnValue;
      } finally {
        await _localUniqueSession.close();
      }
    });
  }
}
