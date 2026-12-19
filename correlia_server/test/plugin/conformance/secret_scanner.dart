import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:correlia_server/src/plugin_generated/correlia/plugin/v1/plugin.pb.dart'
    as v1;

/// Scans raw answers before sanitising and every chunk before the capture
/// bound discards it. Keep a suffix per stream: a write or the capture bound
/// can split a secret, and a decoded answer can overwrite an earlier field.
final class SecretScanner {
  SecretScanner(Iterable<List<int>> values)
    : _secrets = values.where((v) => v.isNotEmpty).toList(growable: false);
  final List<List<int>> _secrets;
  final findings = <String>{};
  final _tails = <String, List<int>>{};
  final _lines = <String, int>{};
  late final _keep = _secrets.fold(0, (n, s) => max(n, s.length - 1));
  static final _key = RegExp(r'^[a-z][a-z0-9_]{0,63}$');

  int _index(List<int> data) {
    var first = -1;
    for (final secret in _secrets) {
      for (
        var i = 0;
        i <= data.length - secret.length && (first < 0 || i < first);
        i++
      ) {
        if (data[i] != secret.first) continue;
        var j = 1;
        while (j < secret.length && data[i + j] == secret[j]) {
          j++;
        }
        if (j == secret.length) {
          first = i;
          break;
        }
      }
    }
    return first;
  }

  bool contains(String value) => _index(utf8.encode(value)) >= 0;
  void encoded(String path, List<int> bytes) {
    if (_index(bytes) >= 0) {
      findings.add('secret in ${path.split('/').last} encoded answer');
    }
  }

  void output(String stream, List<int> bytes) {
    if (_secrets.isEmpty) return;
    final previous = _tails[stream] ?? const <int>[];
    final data = previous.isEmpty
        ? bytes
        : (Uint8List(previous.length + bytes.length)
            ..setAll(0, previous)
            ..setAll(previous.length, bytes));
    final hit = _index(data);
    var line = _lines[stream] ?? 1;
    for (var i = 0; i < data.length; i++) {
      if (i == hit) findings.add('secret in $stream line $line');
      if (data[i] == 10 && i < data.length - _keep) line++;
    }
    _lines[stream] = line;
    _tails[stream] = data.sublist(max(0, data.length - _keep));
  }

  void answer(Object answer) {
    void field(String where, String value) {
      if (contains(value)) findings.add('secret in $where');
    }

    switch (answer) {
      case v1.GetMetadataResponse():
        field('metadata name', answer.name);
        field('metadata version', answer.version);
        for (final kind in answer.kinds) {
          field('metadata kind', kind);
        }
        if (_index(answer.configSchemaJson) >= 0) {
          findings.add('secret in metadata schema');
        }
      case v1.ConfigureResponse():
        field('Configure error class', answer.errorClass);
        for (final (i, error) in answer.fieldErrors.indexed) {
          field('field error ${i + 1}', error.field_1);
          field('field error ${i + 1}', error.message);
        }
        for (final (i, entry) in answer.configurationInfo.entries.indexed) {
          final key = entry.key;
          final place =
              'configuration information key ${_key.hasMatch(key) && !contains(key) ? key : i + 1}';
          field(place, key);
          field(place, entry.value);
        }
      case v1.CheckHealthResponse():
        field('health reason', answer.reason);
      case v1.DeliverResponse():
        for (final (i, result) in answer.results.indexed) {
          field('result ${i + 1}', result.eventId);
          field('result ${i + 1}', result.errorClass);
        }
    }
  }
}
