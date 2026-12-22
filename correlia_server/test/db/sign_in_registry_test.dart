@Tags(['db'])
@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/src/generated/serverpod.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:correlia_server/src/runtime/role_runtime.dart';
import 'package:test/test.dart';

import '../support/pod_fixture.dart';

void main() {
  test('only this-device sign-out survives a start and a rebuild', () async {
    final fixture = await PodFixture.create([]);
    addTearDown(fixture.shutdown);
    restrictSignInModule(fixture.pod);

    List<String> calls() => [
      for (final MapEntry(key: module, value: dispatch)
          in fixture.pod.endpoints.modules.entries)
        for (final connector in dispatch.connectors.values)
          for (final method in [
            ...connector.methodConnectors.keys,
          ])
            '$module.${connector.name}.$method',
    ];

    expect(await fixture.start(), isA<Started>());
    expect(calls(), ['serverpod_auth_core.status.signOutDevice']);
    // What a development reload does to the running server.
    fixture.pod.server.injectIn(RelicApp());
    expect(calls(), ['serverpod_auth_core.status.signOutDevice']);
  });
}
