@Tags(['db'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_client/correlia_client.dart' as rpc;
import 'package:correlia_server/src/feed/feed_runtime.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/generated/serverpod.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:correlia_server/src/people/sign_in_runtime.dart';
import 'package:correlia_server/src/runtime/role_runtime.dart';
import 'package:test/test.dart';

import '../support/pod_fixture.dart';
import '../support/sign_in_fixture.dart';
import '../support/test_people.dart';

/// Every call the owner approved, written out here so the server's own list
/// cannot vouch for itself.
const _listed = {
  'alertConsole.feed',
  'alertConsole.snapshot',
  'alertConsole.wakeUps (stream)',
  'codeSignIn.requestCode',
  'codeSignIn.signIn',
  'deadLetter.list',
  'deadLetter.replay',
  'deadLetter.replayBatch',
  'deadLetter.status',
  'firstAdmin.claim',
  'firstAdmin.requestCode',
  'icinga2Stream.status',
  'incidentConsole.feed',
  'incidentConsole.members',
  'incidentConsole.refresh',
  'incidentConsole.snapshot',
  'incidentOperator.acknowledge',
  'incidentOperator.addNote',
  'incidentOperator.close',
  'incidentOperator.link',
  'incidentOperator.listNotes',
  'incidentOperator.merge',
  'incidentOperator.split',
  'incidentOperator.unacknowledge',
  'mappingPreview.preview',
  'me.get',
  'people.changeRole',
  'people.invite',
  'people.remove',
  'ruleSimulator.simulate',
  'serverpod_auth_core.status.signOutDevice',
};

/// What Serverpod and its sign-in module register besides [_listed].
const _dropped = {
  'serverpod_auth_core.status.isSignedIn',
  'serverpod_auth_core.status.signOutAllDevices',
  'serverpod_auth_core.userProfileInfo.get',
  'serverpod_cloud_storage.file',
  'serverpod_cloud_storage.temporaryFile',
  'serverpod_cloud_storage.upload',
};

Set<String> _calls(EndpointDispatch dispatch) => {
  for (final (prefix, connectors) in [
    ('', dispatch.connectors),
    for (final MapEntry(:key, :value) in dispatch.modules.entries)
      ('$key.', value.connectors),
  ])
    for (final MapEntry(key: endpoint, value: connector) in connectors.entries)
      for (final MapEntry(key: method, value: call)
          in connector.methodConnectors.entries)
        '$prefix$endpoint.$method'
            '${call is MethodStreamConnector ? ' (stream)' : ''}',
};

const _storage = 'serverpod_cloud_storage';

class _Endpoint extends Endpoint {
  _Endpoint({this.requireLogin = false});

  @override
  final bool requireLogin;
}

/// Methods somebody might add later. Each one works and counts its calls.
final class _Later {
  int ran = 0;

  MethodConnector _call(String name) => MethodConnector(
    name: name,
    params: {},
    call: (_, _) async => ++ran,
  );

  MethodStreamConnector _stream(String name) => MethodStreamConnector(
    name: name,
    params: {},
    streamParams: {},
    returnType: MethodStreamReturnType.streamType,
    call: (_, _, _) => Stream<int>.fromFuture(Future.sync(() => ++ran)),
  );

  void _extend(EndpointDispatch dispatch, String name, {bool login = false}) {
    final existing = dispatch.connectors[name];
    dispatch.connectors[name] = EndpointConnector(
      name: name,
      endpoint: existing?.endpoint ?? _Endpoint(requireLogin: login)
        ..initialize(server, name, null),
      methodConnectors: {
        ...?existing?.methodConnectors,
        'peek': _call('peek'),
        'watch': _stream('watch'),
      },
    );
  }

  late Server server;

  /// The places a new call could appear, as a client names them.
  static const endpoints = [
    'codeSignIn',
    'alertConsole',
    'later',
    'laterSignedIn',
    'serverpod_auth_core.status',
    'serverpod_auth_idp.emailIdp',
    'laterModule.later',
  ];

  void register(Server into, EndpointDispatch root) {
    server = into;
    root.modules['laterModule'] = _Module();
    for (final path in endpoints) {
      final [...module, name] = path.split('.');
      _extend(
        module.isEmpty ? root : root.modules[module.single]!,
        name,
        login: name == 'laterSignedIn',
      );
    }
    // A listed name in the wrong module or of the wrong kind is a new call.
    final wrong = root.modules['serverpod_auth_idp']!.connectors;
    wrong['me'] = EndpointConnector(
      name: 'me',
      endpoint: root.connectors['me']!.endpoint,
      methodConnectors: {'get': _call('get')},
    );
    root.connectors['alertConsole']!.methodConnectors
      ..['snapshot'] = _stream('snapshot')
      ..['wakeUps'] = _call('wakeUps');
  }
}

class _Module extends EndpointDispatch {
  @override
  void initializeEndpoints(Server server) {}
}

void main() {
  test('only the listed calls survive a start and a rebuild', () async {
    final fixture = await PodFixture.create([]);
    addTearDown(fixture.shutdown);
    final before = <Set<String>>[];
    fixture.pod.experimental.registerStartHook(
      (pod) => before.add(_calls(pod.endpoints)),
    );
    restrictCalls(fixture.pod);

    expect(await fixture.start(), isA<Started>());
    expect(before.single, {..._listed, ..._dropped});
    expect(_calls(fixture.pod.endpoints), _listed);
    // What a development reload does to the running server.
    fixture.pod.server.injectIn(RelicApp());
    expect(before.last, {..._listed, ..._dropped});
    expect(before, hasLength(2));
    expect(_calls(fixture.pod.endpoints), _listed);
  });

  test('a call nobody listed does not run, even for an admin', () async {
    final fixture = await PodFixture.create([]);
    addTearDown(fixture.shutdown);
    final pod = fixture.pod;
    initializeSignIn(pod, RecordingMail());
    final (role, ready) = (FeedRuntime.role, SignInRuntime.ready);
    addTearDown(() {
      FeedRuntime.role = role;
      SignInRuntime.ready = ready;
    });
    FeedRuntime.role = PodFixture.role;
    SignInRuntime.ready = () => fixture.startup.isReady;
    final later = _Later();
    late EndpointConnector storage;
    pod.experimental.registerStartHook((pod) {
      later.register(pod.server, pod.endpoints);
      storage = pod.endpoints.connectors[_storage]!;
    });
    restrictCalls(pod);
    expect(await fixture.start(), isA<Started>());
    expect(
      _calls(pod.endpoints),
      _listed.difference({
        'alertConsole.snapshot',
        'alertConsole.wakeUps (stream)',
      }),
    );

    final session = await pod.createSession(enableLogging: false);
    addTearDown(session.close);
    final token = await signedInPerson(session, PersonRole.admin);
    final client = rpc.Client('http://127.0.0.1:${fixture.apiPort}/')
      ..authKeyProvider = SessionBearer(token);
    addTearDown(client.close);
    expect((await client.me.get()).role, rpc.PersonRole.admin);

    final http = HttpClient();
    addTearDown(() => http.close(force: true));
    Future<int> send(
      String verb,
      String path, [
      Map<String, Object?>? body,
    ]) async {
      final request = await http.openUrl(
        verb,
        Uri.parse('http://127.0.0.1:${fixture.apiPort}/$path'),
      );
      request.headers.set('Authorization', 'Bearer $token');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    }

    Future<Object?> open(String endpoint, String method) async {
      try {
        return await (client.callStreamingServerEndpoint<Stream<int>, int>(
                  endpoint,
                  method,
                  {},
                  {},
                )
                as Stream<int>)
            .first;
      } on Object catch (error) {
        return error;
      }
    }

    final refused = anyOf(HttpStatus.notFound, HttpStatus.badRequest);
    for (final endpoint in _Later.endpoints) {
      expect(await send('POST', '$endpoint/peek', {}), refused);
      expect(await send('POST', endpoint, {'method': 'peek'}), refused);
      expect(await send('GET', '$endpoint?method=peek'), refused);
      for (final method in ['watch', 'peek']) {
        expect(await open(endpoint, method), isA<Exception>());
      }
    }
    expect(await send('POST', 'serverpod_auth_idp.me/get', {}), refused);
    expect(await open('alertConsole', 'snapshot'), isA<Exception>());
    expect(await send('POST', 'alertConsole/wakeUps', {}), refused);
    await session.storage.storeFile(
      storageId: 'public',
      path: 'a',
      byteData: ByteData(1),
    );
    String stored(String method) =>
        '$_storage?method=$method&path=a&storage=public&key=k';
    for (final verb in ['GET', 'POST']) {
      for (final method in ['file', 'temporaryFile', 'upload']) {
        expect(
          await send(verb, stored(method), verb == 'POST' ? {} : null),
          HttpStatus.notFound,
          reason: '$verb $method',
        );
      }
    }
    // Serverpod answers this verb itself, with no body and without a call.
    expect(await send('OPTIONS', '${_Later.endpoints.first}/peek'), 200);
    expect(later.ran, 0);

    // Control: without the list, the same calls would have worked.
    later.register(pod.server, pod.endpoints);
    expect(await send('POST', 'later/peek', {}), 200);
    expect(await send('POST', 'laterModule.later/peek', {}), 200);
    expect(await send('POST', 'alertConsole/wakeUps', {}), 200);
    expect(await open('codeSignIn', 'watch'), 4);
    expect(later.ran, 4);
    pod.endpoints.connectors[_storage] = storage;
    expect(await send('GET', stored('file')), 200);
    expect(await send('POST', stored('upload')), HttpStatus.forbidden);
  });
}
