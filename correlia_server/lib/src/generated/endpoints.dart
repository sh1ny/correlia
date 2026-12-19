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
import 'package:correlia_server/src/generated/queue/queue_failure_filter.dart'
    as _irxla14l;
import 'package:correlia_server/src/generated/queue/queue_failure_kind.dart'
    as _ielmb4fd;
import 'package:serverpod/serverpod.dart' as _is;
import '../endpoints/alert_console_endpoint.dart' as _izj6k6t1;
import '../endpoints/dead_letter_endpoint.dart' as _icxsitlu;
import '../endpoints/first_admin_endpoint.dart' as _i027m7ce;
import '../endpoints/icinga2_stream_endpoint.dart' as _i11286m8;
import '../endpoints/incident_console_endpoint.dart' as _idk0w6dc;
import '../endpoints/incident_operator_endpoint.dart' as _iau5guqt;
import '../endpoints/mapping_preview_endpoint.dart' as _idbsfgu3;
import '../endpoints/me_endpoint.dart' as _io0suj43;
import '../endpoints/people_endpoint.dart' as _iqqt4psm;
import '../endpoints/rule_simulator_endpoint.dart' as _if0vnxqm;
import '../endpoints/sessions_endpoint.dart' as _i83c5ob9;
import '../endpoints/sign_in_endpoint.dart' as _ihicvi3m;

class Endpoints extends _is.EndpointDispatch {
  @override
  void initializeEndpoints(_is.Server server) {
    var endpoints = <String, _is.Endpoint>{
      'alertConsole': _izj6k6t1.AlertConsoleEndpoint()
        ..initialize(
          server,
          'alertConsole',
          null,
        ),
      'deadLetter': _icxsitlu.DeadLetterEndpoint()
        ..initialize(
          server,
          'deadLetter',
          null,
        ),
      'firstAdmin': _i027m7ce.FirstAdminEndpoint()
        ..initialize(
          server,
          'firstAdmin',
          null,
        ),
      'icinga2Stream': _i11286m8.Icinga2StreamEndpoint()
        ..initialize(
          server,
          'icinga2Stream',
          null,
        ),
      'incidentConsole': _idk0w6dc.IncidentConsoleEndpoint()
        ..initialize(
          server,
          'incidentConsole',
          null,
        ),
      'incidentOperator': _iau5guqt.IncidentOperatorEndpoint()
        ..initialize(
          server,
          'incidentOperator',
          null,
        ),
      'mappingPreview': _idbsfgu3.MappingPreviewEndpoint()
        ..initialize(
          server,
          'mappingPreview',
          null,
        ),
      'me': _io0suj43.MeEndpoint()
        ..initialize(
          server,
          'me',
          null,
        ),
      'people': _iqqt4psm.PeopleEndpoint()
        ..initialize(
          server,
          'people',
          null,
        ),
      'ruleSimulator': _if0vnxqm.RuleSimulatorEndpoint()
        ..initialize(
          server,
          'ruleSimulator',
          null,
        ),
      'sessions': _i83c5ob9.SessionsEndpoint()
        ..initialize(
          server,
          'sessions',
          null,
        ),
      'signIn': _ihicvi3m.SignInEndpoint()
        ..initialize(
          server,
          'signIn',
          null,
        ),
    };
    connectors['alertConsole'] = _is.EndpointConnector(
      name: 'alertConsole',
      endpoint: endpoints['alertConsole']!,
      methodConnectors: {
        'snapshot': _is.MethodConnector(
          name: 'snapshot',
          params: {},
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['alertConsole'] as _izj6k6t1.AlertConsoleEndpoint)
                      .snapshot(session),
        ),
        'feed': _is.MethodConnector(
          name: 'feed',
          params: {
            'cursor': _is.ParameterDescription(
              name: 'cursor',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'limit': _is.ParameterDescription(
              name: 'limit',
              type: _is.getType<int>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['alertConsole'] as _izj6k6t1.AlertConsoleEndpoint)
                      .feed(
                        session,
                        params['cursor'],
                        params['limit'],
                      ),
        ),
        'wakeUps': _is.MethodStreamConnector(
          name: 'wakeUps',
          params: {
            'expectedSession': _is.ParameterDescription(
              name: 'expectedSession',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          streamParams: {},
          returnType: _is.MethodStreamReturnType.streamType,
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
                Map<String, Stream> streamParams,
              ) => (endpoints['alertConsole'] as _izj6k6t1.AlertConsoleEndpoint)
                  .wakeUps(
                    session,
                    params['expectedSession'],
                  ),
        ),
      },
    );
    connectors['deadLetter'] = _is.EndpointConnector(
      name: 'deadLetter',
      endpoint: endpoints['deadLetter']!,
      methodConnectors: {
        'list': _is.MethodConnector(
          name: 'list',
          params: {
            'filter': _is.ParameterDescription(
              name: 'filter',
              type: _is.getType<_irxla14l.QueueFailureFilter>(),
              nullable: false,
            ),
            'limit': _is.ParameterDescription(
              name: 'limit',
              type: _is.getType<int>(),
              nullable: false,
            ),
            'continuation': _is.ParameterDescription(
              name: 'continuation',
              type: _is.getType<String?>(),
              nullable: true,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['deadLetter'] as _icxsitlu.DeadLetterEndpoint)
                      .list(
                        session,
                        params['filter'],
                        limit: params['limit'],
                        continuation: params['continuation'],
                      ),
        ),
        'replay': _is.MethodConnector(
          name: 'replay',
          params: {
            'kind': _is.ParameterDescription(
              name: 'kind',
              type: _is.getType<_ielmb4fd.QueueFailureKind>(),
              nullable: false,
            ),
            'occurrence': _is.ParameterDescription(
              name: 'occurrence',
              type: _is.getType<int>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['deadLetter'] as _icxsitlu.DeadLetterEndpoint)
                      .replay(
                        session,
                        params['kind'],
                        params['occurrence'],
                      ),
        ),
        'replayBatch': _is.MethodConnector(
          name: 'replayBatch',
          params: {
            'filter': _is.ParameterDescription(
              name: 'filter',
              type: _is.getType<_irxla14l.QueueFailureFilter>(),
              nullable: false,
            ),
            'limit': _is.ParameterDescription(
              name: 'limit',
              type: _is.getType<int>(),
              nullable: false,
            ),
            'continuation': _is.ParameterDescription(
              name: 'continuation',
              type: _is.getType<String?>(),
              nullable: true,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['deadLetter'] as _icxsitlu.DeadLetterEndpoint)
                      .replayBatch(
                        session,
                        params['filter'],
                        limit: params['limit'],
                        continuation: params['continuation'],
                      ),
        ),
        'status': _is.MethodConnector(
          name: 'status',
          params: {},
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['deadLetter'] as _icxsitlu.DeadLetterEndpoint)
                      .status(session),
        ),
      },
    );
    connectors['firstAdmin'] = _is.EndpointConnector(
      name: 'firstAdmin',
      endpoint: endpoints['firstAdmin']!,
      methodConnectors: {
        'requestCode': _is.MethodConnector(
          name: 'requestCode',
          params: {
            'token': _is.ParameterDescription(
              name: 'token',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'address': _is.ParameterDescription(
              name: 'address',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['firstAdmin'] as _i027m7ce.FirstAdminEndpoint)
                      .requestCode(
                        session,
                        params['token'],
                        params['address'],
                      ),
        ),
        'enterCode': _is.MethodConnector(
          name: 'enterCode',
          params: {
            'token': _is.ParameterDescription(
              name: 'token',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'address': _is.ParameterDescription(
              name: 'address',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'code': _is.ParameterDescription(
              name: 'code',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['firstAdmin'] as _i027m7ce.FirstAdminEndpoint)
                      .enterCode(
                        session,
                        params['token'],
                        params['address'],
                        params['code'],
                      ),
        ),
      },
    );
    connectors['icinga2Stream'] = _is.EndpointConnector(
      name: 'icinga2Stream',
      endpoint: endpoints['icinga2Stream']!,
      methodConnectors: {
        'status': _is.MethodConnector(
          name: 'status',
          params: {
            'sourceId': _is.ParameterDescription(
              name: 'sourceId',
              type: _is.getType<_is.UuidValue>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['icinga2Stream']
                          as _i11286m8.Icinga2StreamEndpoint)
                      .status(
                        session,
                        params['sourceId'],
                      ),
        ),
      },
    );
    connectors['incidentConsole'] = _is.EndpointConnector(
      name: 'incidentConsole',
      endpoint: endpoints['incidentConsole']!,
      methodConnectors: {
        'snapshot': _is.MethodConnector(
          name: 'snapshot',
          params: {},
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['incidentConsole']
                          as _idk0w6dc.IncidentConsoleEndpoint)
                      .snapshot(session),
        ),
        'feed': _is.MethodConnector(
          name: 'feed',
          params: {
            'cursor': _is.ParameterDescription(
              name: 'cursor',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'limit': _is.ParameterDescription(
              name: 'limit',
              type: _is.getType<int>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['incidentConsole']
                          as _idk0w6dc.IncidentConsoleEndpoint)
                      .feed(
                        session,
                        params['cursor'],
                        params['limit'],
                      ),
        ),
        'members': _is.MethodConnector(
          name: 'members',
          params: {
            'incidentId': _is.ParameterDescription(
              name: 'incidentId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'cursor': _is.ParameterDescription(
              name: 'cursor',
              type: _is.getType<String?>(),
              nullable: true,
            ),
            'afterPlacement': _is.ParameterDescription(
              name: 'afterPlacement',
              type: _is.getType<String?>(),
              nullable: true,
            ),
            'throughPlacement': _is.ParameterDescription(
              name: 'throughPlacement',
              type: _is.getType<String?>(),
              nullable: true,
            ),
            'excludedIds': _is.ParameterDescription(
              name: 'excludedIds',
              type: _is.getType<List<String>?>(),
              nullable: true,
            ),
            'limit': _is.ParameterDescription(
              name: 'limit',
              type: _is.getType<int?>(),
              nullable: true,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['incidentConsole']
                          as _idk0w6dc.IncidentConsoleEndpoint)
                      .members(
                        session,
                        params['incidentId'],
                        cursor: params['cursor'],
                        afterPlacement: params['afterPlacement'],
                        throughPlacement: params['throughPlacement'],
                        excludedIds: params['excludedIds'],
                        limit: params['limit'],
                      ),
        ),
        'refresh': _is.MethodConnector(
          name: 'refresh',
          params: {
            'incidentId': _is.ParameterDescription(
              name: 'incidentId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'alertIds': _is.ParameterDescription(
              name: 'alertIds',
              type: _is.getType<List<String>>(),
              nullable: false,
            ),
            'includeRelated': _is.ParameterDescription(
              name: 'includeRelated',
              type: _is.getType<bool>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['incidentConsole']
                          as _idk0w6dc.IncidentConsoleEndpoint)
                      .refresh(
                        session,
                        params['incidentId'],
                        params['alertIds'],
                        includeRelated: params['includeRelated'],
                      ),
        ),
      },
    );
    connectors['incidentOperator'] = _is.EndpointConnector(
      name: 'incidentOperator',
      endpoint: endpoints['incidentOperator']!,
      methodConnectors: {
        'acknowledge': _is.MethodConnector(
          name: 'acknowledge',
          params: {
            'incidentId': _is.ParameterDescription(
              name: 'incidentId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'expectedVersion': _is.ParameterDescription(
              name: 'expectedVersion',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'requestId': _is.ParameterDescription(
              name: 'requestId',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['incidentOperator']
                          as _iau5guqt.IncidentOperatorEndpoint)
                      .acknowledge(
                        session,
                        incidentId: params['incidentId'],
                        expectedVersion: params['expectedVersion'],
                        requestId: params['requestId'],
                      ),
        ),
        'unacknowledge': _is.MethodConnector(
          name: 'unacknowledge',
          params: {
            'incidentId': _is.ParameterDescription(
              name: 'incidentId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'expectedVersion': _is.ParameterDescription(
              name: 'expectedVersion',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'requestId': _is.ParameterDescription(
              name: 'requestId',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['incidentOperator']
                          as _iau5guqt.IncidentOperatorEndpoint)
                      .unacknowledge(
                        session,
                        incidentId: params['incidentId'],
                        expectedVersion: params['expectedVersion'],
                        requestId: params['requestId'],
                      ),
        ),
        'close': _is.MethodConnector(
          name: 'close',
          params: {
            'incidentId': _is.ParameterDescription(
              name: 'incidentId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'expectedVersion': _is.ParameterDescription(
              name: 'expectedVersion',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'requestId': _is.ParameterDescription(
              name: 'requestId',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['incidentOperator']
                          as _iau5guqt.IncidentOperatorEndpoint)
                      .close(
                        session,
                        incidentId: params['incidentId'],
                        expectedVersion: params['expectedVersion'],
                        requestId: params['requestId'],
                      ),
        ),
        'merge': _is.MethodConnector(
          name: 'merge',
          params: {
            'incidentId': _is.ParameterDescription(
              name: 'incidentId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'expectedVersion': _is.ParameterDescription(
              name: 'expectedVersion',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'targetIncidentId': _is.ParameterDescription(
              name: 'targetIncidentId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'targetExpectedVersion': _is.ParameterDescription(
              name: 'targetExpectedVersion',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'requestId': _is.ParameterDescription(
              name: 'requestId',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['incidentOperator']
                          as _iau5guqt.IncidentOperatorEndpoint)
                      .merge(
                        session,
                        incidentId: params['incidentId'],
                        expectedVersion: params['expectedVersion'],
                        targetIncidentId: params['targetIncidentId'],
                        targetExpectedVersion: params['targetExpectedVersion'],
                        requestId: params['requestId'],
                      ),
        ),
        'split': _is.MethodConnector(
          name: 'split',
          params: {
            'incidentId': _is.ParameterDescription(
              name: 'incidentId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'expectedVersion': _is.ParameterDescription(
              name: 'expectedVersion',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'alertId': _is.ParameterDescription(
              name: 'alertId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'requestId': _is.ParameterDescription(
              name: 'requestId',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['incidentOperator']
                          as _iau5guqt.IncidentOperatorEndpoint)
                      .split(
                        session,
                        incidentId: params['incidentId'],
                        expectedVersion: params['expectedVersion'],
                        alertId: params['alertId'],
                        requestId: params['requestId'],
                      ),
        ),
        'link': _is.MethodConnector(
          name: 'link',
          params: {
            'incidentId': _is.ParameterDescription(
              name: 'incidentId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'expectedVersion': _is.ParameterDescription(
              name: 'expectedVersion',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'relatedIncidentId': _is.ParameterDescription(
              name: 'relatedIncidentId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'relatedExpectedVersion': _is.ParameterDescription(
              name: 'relatedExpectedVersion',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'requestId': _is.ParameterDescription(
              name: 'requestId',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['incidentOperator']
                          as _iau5guqt.IncidentOperatorEndpoint)
                      .link(
                        session,
                        incidentId: params['incidentId'],
                        expectedVersion: params['expectedVersion'],
                        relatedIncidentId: params['relatedIncidentId'],
                        relatedExpectedVersion:
                            params['relatedExpectedVersion'],
                        requestId: params['requestId'],
                      ),
        ),
        'addNote': _is.MethodConnector(
          name: 'addNote',
          params: {
            'incidentId': _is.ParameterDescription(
              name: 'incidentId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'expectedVersion': _is.ParameterDescription(
              name: 'expectedVersion',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'requestId': _is.ParameterDescription(
              name: 'requestId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'body': _is.ParameterDescription(
              name: 'body',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['incidentOperator']
                          as _iau5guqt.IncidentOperatorEndpoint)
                      .addNote(
                        session,
                        incidentId: params['incidentId'],
                        expectedVersion: params['expectedVersion'],
                        requestId: params['requestId'],
                        body: params['body'],
                      ),
        ),
        'listNotes': _is.MethodConnector(
          name: 'listNotes',
          params: {
            'incidentId': _is.ParameterDescription(
              name: 'incidentId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'afterVersion': _is.ParameterDescription(
              name: 'afterVersion',
              type: _is.getType<String?>(),
              nullable: true,
            ),
            'limit': _is.ParameterDescription(
              name: 'limit',
              type: _is.getType<int?>(),
              nullable: true,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['incidentOperator']
                          as _iau5guqt.IncidentOperatorEndpoint)
                      .listNotes(
                        session,
                        incidentId: params['incidentId'],
                        afterVersion: params['afterVersion'],
                        limit: params['limit'],
                      ),
        ),
      },
    );
    connectors['mappingPreview'] = _is.EndpointConnector(
      name: 'mappingPreview',
      endpoint: endpoints['mappingPreview']!,
      methodConnectors: {
        'preview': _is.MethodConnector(
          name: 'preview',
          params: {
            'sourceId': _is.ParameterDescription(
              name: 'sourceId',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'sample': _is.ParameterDescription(
              name: 'sample',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'draftMapping': _is.ParameterDescription(
              name: 'draftMapping',
              type: _is.getType<String?>(),
              nullable: true,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['mappingPreview']
                          as _idbsfgu3.MappingPreviewEndpoint)
                      .preview(
                        session,
                        params['sourceId'],
                        params['sample'],
                        draftMapping: params['draftMapping'],
                      ),
        ),
      },
    );
    connectors['me'] = _is.EndpointConnector(
      name: 'me',
      endpoint: endpoints['me']!,
      methodConnectors: {
        'whoAmI': _is.MethodConnector(
          name: 'whoAmI',
          params: {},
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['me'] as _io0suj43.MeEndpoint).whoAmI(session),
        ),
      },
    );
    connectors['people'] = _is.EndpointConnector(
      name: 'people',
      endpoint: endpoints['people']!,
      methodConnectors: {
        'list': _is.MethodConnector(
          name: 'list',
          params: {
            'limit': _is.ParameterDescription(
              name: 'limit',
              type: _is.getType<int>(),
              nullable: false,
            ),
            'cursor': _is.ParameterDescription(
              name: 'cursor',
              type: _is.getType<String?>(),
              nullable: true,
            ),
            'addressPrefix': _is.ParameterDescription(
              name: 'addressPrefix',
              type: _is.getType<String?>(),
              nullable: true,
            ),
            'namePrefix': _is.ParameterDescription(
              name: 'namePrefix',
              type: _is.getType<String?>(),
              nullable: true,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async => (endpoints['people'] as _iqqt4psm.PeopleEndpoint).list(
                session,
                params['limit'],
                cursor: params['cursor'],
                addressPrefix: params['addressPrefix'],
                namePrefix: params['namePrefix'],
              ),
        ),
        'invite': _is.MethodConnector(
          name: 'invite',
          params: {
            'address': _is.ParameterDescription(
              name: 'address',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'role': _is.ParameterDescription(
              name: 'role',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'displayName': _is.ParameterDescription(
              name: 'displayName',
              type: _is.getType<String?>(),
              nullable: true,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['people'] as _iqqt4psm.PeopleEndpoint).invite(
                    session,
                    params['address'],
                    params['role'],
                    displayName: params['displayName'],
                  ),
        ),
        'changeRole': _is.MethodConnector(
          name: 'changeRole',
          params: {
            'personId': _is.ParameterDescription(
              name: 'personId',
              type: _is.getType<int>(),
              nullable: false,
            ),
            'role': _is.ParameterDescription(
              name: 'role',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['people'] as _iqqt4psm.PeopleEndpoint).changeRole(
                    session,
                    params['personId'],
                    params['role'],
                  ),
        ),
        'remove': _is.MethodConnector(
          name: 'remove',
          params: {
            'personId': _is.ParameterDescription(
              name: 'personId',
              type: _is.getType<int>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['people'] as _iqqt4psm.PeopleEndpoint).remove(
                    session,
                    params['personId'],
                  ),
        ),
        'endSessions': _is.MethodConnector(
          name: 'endSessions',
          params: {
            'personId': _is.ParameterDescription(
              name: 'personId',
              type: _is.getType<int>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['people'] as _iqqt4psm.PeopleEndpoint).endSessions(
                    session,
                    params['personId'],
                  ),
        ),
      },
    );
    connectors['ruleSimulator'] = _is.EndpointConnector(
      name: 'ruleSimulator',
      endpoint: endpoints['ruleSimulator']!,
      methodConnectors: {
        'simulate': _is.MethodConnector(
          name: 'simulate',
          params: {
            'eventJson': _is.ParameterDescription(
              name: 'eventJson',
              type: _is.getType<String?>(),
              nullable: true,
            ),
            'eventId': _is.ParameterDescription(
              name: 'eventId',
              type: _is.getType<String?>(),
              nullable: true,
            ),
            'observedAt': _is.ParameterDescription(
              name: 'observedAt',
              type: _is.getType<String?>(),
              nullable: true,
            ),
            'disposition': _is.ParameterDescription(
              name: 'disposition',
              type: _is.getType<String?>(),
              nullable: true,
            ),
            'draftMatcher': _is.ParameterDescription(
              name: 'draftMatcher',
              type: _is.getType<String?>(),
              nullable: true,
            ),
            'includeCorrelation': _is.ParameterDescription(
              name: 'includeCorrelation',
              type: _is.getType<bool?>(),
              nullable: true,
            ),
            'draftCorrelation': _is.ParameterDescription(
              name: 'draftCorrelation',
              type: _is.getType<String?>(),
              nullable: true,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['ruleSimulator']
                          as _if0vnxqm.RuleSimulatorEndpoint)
                      .simulate(
                        session,
                        eventJson: params['eventJson'],
                        eventId: params['eventId'],
                        observedAt: params['observedAt'],
                        disposition: params['disposition'],
                        draftMatcher: params['draftMatcher'],
                        includeCorrelation: params['includeCorrelation'],
                        draftCorrelation: params['draftCorrelation'],
                      ),
        ),
      },
    );
    connectors['sessions'] = _is.EndpointConnector(
      name: 'sessions',
      endpoint: endpoints['sessions']!,
      methodConnectors: {
        'listMine': _is.MethodConnector(
          name: 'listMine',
          params: {},
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async => (endpoints['sessions'] as _i83c5ob9.SessionsEndpoint)
                  .listMine(session),
        ),
        'end': _is.MethodConnector(
          name: 'end',
          params: {
            'handle': _is.ParameterDescription(
              name: 'handle',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['sessions'] as _i83c5ob9.SessionsEndpoint).end(
                    session,
                    params['handle'],
                  ),
        ),
        'endAllOthers': _is.MethodConnector(
          name: 'endAllOthers',
          params: {},
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async => (endpoints['sessions'] as _i83c5ob9.SessionsEndpoint)
                  .endAllOthers(session),
        ),
      },
    );
    connectors['signIn'] = _is.EndpointConnector(
      name: 'signIn',
      endpoint: endpoints['signIn']!,
      methodConnectors: {
        'requestCode': _is.MethodConnector(
          name: 'requestCode',
          params: {
            'address': _is.ParameterDescription(
              name: 'address',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['signIn'] as _ihicvi3m.SignInEndpoint).requestCode(
                    session,
                    params['address'],
                  ),
        ),
        'enterCode': _is.MethodConnector(
          name: 'enterCode',
          params: {
            'address': _is.ParameterDescription(
              name: 'address',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'code': _is.ParameterDescription(
              name: 'code',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['signIn'] as _ihicvi3m.SignInEndpoint).enterCode(
                    session,
                    params['address'],
                    params['code'],
                  ),
        ),
        'signOut': _is.MethodConnector(
          name: 'signOut',
          params: {
            'expectedSession': _is.ParameterDescription(
              name: 'expectedSession',
              type: _is.getType<String>(),
              nullable: false,
            ),
            'expectedInstallation': _is.ParameterDescription(
              name: 'expectedInstallation',
              type: _is.getType<String>(),
              nullable: false,
            ),
          },
          call:
              (
                _is.Session session,
                Map<String, dynamic> params,
              ) async =>
                  (endpoints['signIn'] as _ihicvi3m.SignInEndpoint).signOut(
                    session,
                    params['expectedSession'],
                    params['expectedInstallation'],
                  ),
        ),
      },
    );
  }
}
