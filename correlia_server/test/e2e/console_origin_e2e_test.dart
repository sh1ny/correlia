@Tags(['e2e'])
@Timeout(Duration(minutes: 8))
library;

import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';

/// A loopback port nothing listens on once this returns.
Future<int> _unusedPort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

/// Starts [role] with [overrides] without waiting for ready, and returns its
/// exit status and output.
Future<(int, String)> _refusedStart(
  OperatorProcess p,
  Map<String, String> overrides, {
  String role = 'api',
}) async {
  final child = await p.startAccess(
    role: role,
    wait: false,
    overrides: overrides,
  );
  final code = await child.exitCode.timeout(const Duration(minutes: 2));
  return (code, child.output);
}

int _occurrences(String text, String pattern) =>
    pattern.allMatches(text).length;

void main() {
  test(
    'MA10f a bad origin list refuses the start',
    () => withOperatorProcess((p) async {
      // A blank value counts as unset, and the test config lists none.
      const notCanonical = {
        'http://LOCALHOST:{webPort}': 'write it as http://localhost:',
        'HTTP://localhost:{webPort}': 'write it as http://localhost:',
        'http://localhost:{webPort}/': 'write it as http://localhost:',
        'http://localhost:0{webPort}': 'write it as http://localhost:',
        'http://localhost': 'a port-80 origin cannot be configured',
        'http://localhost:80': 'a port-80 origin cannot be configured',
      };
      const general = [
        ' ',
        ',',
        'http://localhost:{webPort},http://localhost:9082',
        '*',
        'https://localhost:{webPort}',
        'http://example.com:{webPort}',
        'http://localhost:{webPort}/console',
      ];
      final starts = [
        for (final MapEntry(key: origins, value: text) in notCanonical.entries)
          (origins, 'api', text),
        for (final origins in general) (origins, 'api', null),
        ('http://localhost:{webPort},http://localhost:9082', 'all', null),
      ];
      final results = await Future.wait([
        for (final (origins, role, _) in starts)
          _refusedStart(p, {
            'SERVERPOD_ALLOWED_ORIGINS': origins,
          }, role: role),
      ]);
      for (final (index, (origins, role, text)) in starts.indexed) {
        final (code, output) = results[index];
        final reason = '$role "$origins"';
        expect(code, 1, reason: reason);
        expect(
          output,
          contains('Start refused: allowedOrigins'),
          reason: reason,
        );
        expect(output, isNot(contains('Ready to serve')), reason: reason);
        if (text == null) {
          expect(
            output,
            isNot(contains('allowed_origin_not_canonical')),
            reason: reason,
          );
        } else {
          expect(
            output,
            contains('allowedOrigins: allowed_origin_not_canonical: $text'),
            reason: reason,
          );
        }
      }
    }),
  );

  test(
    'MA10i a web port that is not the origin port blocks readiness',
    () => withOperatorProcess((p) async {
      final pg = await p.connect();
      final origin = 'http://localhost:${await _unusedPort()}';

      final moved = await p.startAccess(
        wait: false,
        overrides: {'SERVERPOD_ALLOWED_ORIGINS': origin},
      );
      await moved.waitForOutput(
        RegExp('Not ready: console_origin_port'),
        timeout: const Duration(minutes: 2),
      );
      final viewer = await seedPerson(pg, 'viewer');
      for (final probe in ['/startupz', '/readyz']) {
        final answer = await moved.fetch(probe);
        expect(answer?.status, 503, reason: probe);
        expect(answer?.body, 'not ready: console_origin_port', reason: probe);
      }
      expect(_occurrences(moved.output, 'console_origin_port: '), 1);
      expect(
        moved.output,
        contains(
          'console_origin_port: the web listener is bound on port '
          '${moved.webPort}, the configured console origin is $origin',
        ),
      );
      final read = await accessRpc(
        moved,
        'alertConsole',
        'snapshot',
        const {},
        origin: origin,
        cookie: sessionCookie(viewer),
        handle: viewer.handle,
      );
      expect(read.status, 503);
      expect(read.body, isEmpty);
      final open = await openAccessStream(
        moved,
        'alertConsole',
        'wakeUps',
        {'expectedSession': viewer.handle},
        origin: origin,
        cookie: sessionCookie(viewer),
      );
      try {
        expect(open.response, OpenMethodStreamResponseType.success);
        expect(
          await streamEnd(open),
          isA<AccessUnavailable>().having(
            (e) => e.reason,
            'reason',
            AccessUnavailableReason.starting,
          ),
        );
      } finally {
        await open.close();
      }
      expect(await countRows(pg, 'access_key_check'), 0);

      // Only the API port moved: the web port is the origin's.
      final ready = await p.startAccess();
      final config = await ready.fetch(
        '/assets/assets/config.json',
        web: true,
      );
      expect(config?.status, 200);
      expect(jsonDecode(config!.body), {
        'apiUrl': 'http://localhost:${ready.apiPort}/',
      });
      expect(ready.output, isNot(contains('console_origin_port')));
    }),
  );

  test(
    'MA10g a loopback origin that is not listed gets an empty 403',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final reply = await accessRpc(
        api,
        'ruleSimulator',
        'simulate',
        const {},
        origin: 'http://127.0.0.1:${api.webPort}',
      );
      expect(reply.status, 403);
      expect(reply.body, isEmpty);
      expect(reply.stage, 'filter');
    }),
  );

  test(
    'an API public host or listener that does not fit the origin refuses '
    'the start',
    () => withOperatorProcess((p) async {
      final results = await Future.wait([
        _refusedStart(p, {'SERVERPOD_API_SERVER_PUBLIC_HOST': '127.0.0.1'}),
        _refusedStart(p, {
          'SERVERPOD_ALLOWED_ORIGINS': 'http://[::1]:{webPort}',
          'SERVERPOD_API_SERVER_PUBLIC_HOST': '[::1]',
        }),
      ]);
      final [(hostCode, hostOutput), (bindCode, bindOutput)] = results;
      expect(hostCode, 1, reason: hostOutput);
      expect(hostOutput, contains('Start refused: console_api_host'));
      expect(hostOutput, isNot(contains('Ready to serve')));
      expect(bindCode, 1, reason: bindOutput);
      expect(bindOutput, contains('console_origin_bind'));
      expect(bindOutput, isNot(contains('Ready to serve')));
      final pg = await p.connect();
      expect(await countRows(pg, 'access_key_check'), 0);
    }),
  );
}
