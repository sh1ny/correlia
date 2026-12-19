/// Reads the run-mode config as written, before Serverpod's loader.
library;

import 'dart:io';

import 'package:yaml/yaml.dart';

/// The run-mode config at [path], or null when it is missing or broken;
/// Serverpod's own loader reports a broken file.
Map<Object?, Object?>? readConfigFile(String path) {
  final file = File(path);
  if (!file.existsSync()) return null;
  try {
    return switch (loadYaml(file.readAsStringSync())) {
      final Map<Object?, Object?> map => map,
      _ => null,
    };
  } on Object {
    return null;
  }
}

/// The `allowedOrigins` entries as written: the non-blank
/// `SERVERPOD_ALLOWED_ORIGINS`, else the run-mode config's key; blank
/// entries dropped, and an empty list read as none, as Serverpod reads it.
List<String>? allowedOriginsAsWritten(
  Map<String, String> environment,
  String configPath,
) {
  final Object? value;
  final fromEnvironment = environment['SERVERPOD_ALLOWED_ORIGINS'];
  if (fromEnvironment != null && fromEnvironment.trim().isNotEmpty) {
    value = fromEnvironment;
  } else {
    value = switch (readConfigFile(configPath)) {
      {'allowedOrigins': final Object? configured} => configured,
      _ => null,
    };
  }
  final origins = switch (value) {
    final String text => text.split(','),
    final List<Object?> list => [for (final entry in list) '$entry'],
    _ => null,
  };
  final entries = [
    for (final origin in origins ?? const <String>[])
      if (origin.trim().isNotEmpty) origin.trim(),
  ];
  return entries.isEmpty ? null : entries;
}
