import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/plugin_generated/correlia/plugin/v1/plugin.pb.dart'
    as v1;
import '../support/launch_gate.dart';
import 'conformance_suite.dart';
import 'installed_entry.dart';
import 'private_layout.dart';

const brokerToken = 'correlia-conformance-private-broker-token-2798d2449b28';
const _limit = Duration(minutes: 2);

Future<List<CheckReport>> runInstalled(
  String directory,
  String name,
  String version, {
  bool firstParty = false,
  void Function(Check)? onCheck,
  String? setupToken,
  LaunchGate? setupGate,
}) async {
  final entry = await selectEntry(directory, name, version);
  if (firstParty && entry.version != outputNatsVersion()) {
    throw FileSystemException(
      'stale $name $version: expected plugins/output-nats/VERSION',
      directory,
    );
  }
  return withConformanceBroker(
    limit: _limit,
    token: brokerToken,
    setupToken: setupToken,
    setupGate: setupGate,
    (server) async {
      final config = {
        'server': server.url.toString(),
        'stream': 'CORRELIA_EVENTS',
      };
      final suite = ConformanceSuite(
        ConformanceProfile(
          executable: entry.executable,
          name: entry.name,
          version: entry.version,
          valid: utf8.encode(jsonEncode(config)),
          invalid: utf8.encode(jsonEncode({...config, 'unknown': true})),
          secrets: {'token': utf8.encode(brokerToken)},
          events: [
            for (final id in ['first', 'reject', 'last'])
              v1.Event(
                eventId: id,
                payload: utf8.encode(
                  jsonEncode({
                    'id': id,
                    'specversion': '1.0',
                    'type': 'io.correlia.event.v1',
                    'source': 'conformance',
                    'data': {
                      'tenant': id == 'reject' ? 'bad.tenant' : 'default',
                      'kind': 'alert',
                      'severity': 'critical',
                      'observer': {'source_kind': 'alertmanager'},
                    },
                  }),
                ),
              ),
          ],
          mustReject: 'reject',
          limit: _limit,
        ),
      );
      return [
        for (final check in Check.values)
          await _runCheck(suite, check, onCheck),
      ];
    },
  );
}

Future<CheckReport> _runCheck(
  ConformanceSuite suite,
  Check check,
  void Function(Check)? onCheck,
) {
  onCheck?.call(check);
  return suite.run(check);
}
