import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

String _token(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

final _queueBytes = List<int>.filled(32, 203);
final _incidentBytes = List<int>.filled(32, 71);

/// A queue credential that worked until people signed in.
final retiredQueueToken = _token(_queueBytes);

/// An incident credential that worked until people signed in.
final retiredIncidentToken = _token(_incidentBytes);

/// Writes both credential files an old installation has, starting with [path],
/// and returns the settings that name them.
Future<Map<String, String>> retiredOperatorFiles(String path) async {
  final settings = <String, String>{};
  for (final (scope, setting, bytes) in [
    ('queue', 'CORRELIA_DEAD_LETTER_CREDENTIALS_FILE', _queueBytes),
    (
      'incident',
      'CORRELIA_INCIDENT_OPERATOR_CREDENTIALS_FILE',
      _incidentBytes,
    ),
  ]) {
    final file = await File('$path-$scope.json').writeAsString(
      jsonEncode({'$scope-tool': sha256.convert(bytes).toString()}),
    );
    expect((await Process.run('chmod', ['600', file.path])).exitCode, 0);
    settings[setting] = file.path;
  }
  return settings;
}
