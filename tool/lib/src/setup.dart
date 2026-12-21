import 'dart:io';
import 'dart:math';

import 'package:args/command_runner.dart';
import 'package:yaml/yaml.dart';

/// A fresh cryptographically secure password (32 URL-safe characters).
String generateSecurePassword([Random? random]) {
  const alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  final source = random ?? Random.secure();
  return String.fromCharCodes([
    for (var i = 0; i < 32; i++)
      alphabet.codeUnitAt(source.nextInt(alphabet.length)),
  ]);
}

/// `tool setup`: makes sure the local, gitignored passwords file exists.
///
/// Creates [passwordsFile] with random `development` and `test` sections, each
/// with `database` and `serviceSecret`, when it is missing. The new file is
/// written in full to a private temporary file in the same directory, readable
/// and writable by its owner only from the moment it exists, and published
/// only if no passwords file exists: an interrupted setup leaves no file or a
/// whole one, and of two setups at once exactly one file is published.
///
/// An existing file is never rewritten: when it lacks a needed section or key
/// the command fails, naming the file, the section and the key, never a value.
class SetupCommand extends Command<int> {
  /// Creates the command.
  SetupCommand({
    required this.passwordsFile,
    required this.generatePassword,
    required this.out,
    required this.err,
    this.pause,
  });

  /// Sections every local run needs.
  static const requiredSections = ['development', 'test'];

  /// Keys every section needs.
  static const requiredKeys = ['database', 'serviceSecret'];

  /// The fewest characters a service secret may have; the server refuses
  /// to start with a shorter one.
  static const serviceSecretMinLength = 32;

  /// The passwords file (`correlia_server/config/passwords.yaml`).
  final File passwordsFile;

  /// Produces one password; injected so tests are deterministic.
  final String Function() generatePassword;

  /// Receives progress messages (never password values).
  final StringSink out;

  /// Receives failures.
  final StringSink err;

  /// Runs at the named points of a new file's creation, `partial` (half the
  /// file written) and `publish` (written, not yet published); a test stops
  /// or holds setup there.
  final Future<void> Function(String point)? pause;

  @override
  String get name => 'setup';

  @override
  String get description =>
      'Create the local passwords file when missing; never overwrite it.';

  @override
  Future<int> run() async {
    if (passwordsFile.existsSync()) return _check();
    final directory = passwordsFile.parent..createSync(recursive: true);
    _removeAbandoned(directory);
    final temp = File(
      '${directory.path}/$_tempPrefix$pid.'
      '${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    // The shell creates the file under umask 077, so it is never readable
    // by group or others, even while it is being written.
    final created = await Process.run('sh', [
      '-c',
      'umask 077 && set -C && : > "\$1"',
      'sh',
      temp.path,
    ]);
    if (created.exitCode != 0) {
      err.writeln(
        'FAIL could not create a temporary file in ${directory.path}',
      );
      return 1;
    }
    try {
      final content = _render();
      final half = content.length ~/ 2;
      temp.writeAsStringSync(content.substring(0, half), mode: FileMode.append);
      await pause?.call('partial');
      temp.writeAsStringSync(content.substring(half), mode: FileMode.append);
      await pause?.call('publish');
      // A hard link publishes the whole file and fails when one exists.
      final link = await Process.run('ln', [temp.path, passwordsFile.path]);
      if (link.exitCode == 0) {
        out.writeln('created ${passwordsFile.path}');
        return 0;
      }
    } finally {
      if (temp.existsSync()) temp.deleteSync();
    }
    if (passwordsFile.existsSync()) return _check();
    err.writeln('FAIL could not publish ${passwordsFile.path}');
    return 1;
  }

  /// Checks an existing file for every section and key.
  int _check() {
    final Object? document;
    try {
      document = loadYaml(passwordsFile.readAsStringSync());
    } on YamlException catch (error) {
      // The exception's message quotes the source, so only its line is named.
      final line = error.span == null
          ? ''
          : ' at line ${error.span!.start.line + 1}';
      err.writeln(
        'FAIL ${passwordsFile.path}: not valid YAML$line '
        '(the file is left unchanged; fix it by hand)',
      );
      return 1;
    }
    final failures = [
      for (final section in requiredSections)
        ...switch (document) {
          YamlMap() when !document.containsKey(section) => [
            'missing the `$section` section',
          ],
          YamlMap(:final nodes) => switch (nodes[section]) {
            YamlMap(:final keys) && final values => [
              for (final key in requiredKeys)
                if (!keys.contains(key))
                  'missing the `$key` key in the `$section` section',
              if (values['serviceSecret'] case final Object secret
                  when '$secret'.length < serviceSecretMinLength)
                'the `serviceSecret` key in the `$section` section is '
                    'shorter than $serviceSecretMinLength characters',
            ],
            _ => ['the `$section` section is not a mapping of keys'],
          },
          _ => ['missing the `$section` section'],
        },
    ];
    if (failures.isNotEmpty) {
      for (final failure in failures) {
        err.writeln(
          'FAIL ${passwordsFile.path}: $failure '
          '(the file is left unchanged; add or fix it by hand)',
        );
      }
      return 1;
    }
    out.writeln('kept ${passwordsFile.path}');
    return 0;
  }

  /// Deletes temporary files of setups whose process no longer runs.
  void _removeAbandoned(Directory directory) {
    for (final entry in directory.listSync()) {
      final name = entry.uri.pathSegments.last;
      if (!name.startsWith(_tempPrefix) || !name.endsWith('.tmp')) continue;
      final owner = int.tryParse(
        name.substring(_tempPrefix.length).split('.').first,
      );
      if (owner == null || owner == pid) continue;
      if (Directory('/proc/$owner').existsSync()) continue;
      try {
        entry.deleteSync();
      } on FileSystemException {
        // Another setup removed it first.
      }
    }
  }

  String _render() =>
      '''
# Local passwords for Correlia. Generated by `mise run setup`; not under version
# control. Production secrets come from SERVERPOD_PASSWORD_* environment variables.

development:
  database: "${generatePassword()}"
  serviceSecret: "${generatePassword()}"

test:
  database: "${generatePassword()}"
  serviceSecret: "${generatePassword()}"
''';
}

/// The name prefix of setup's temporary files, next to the passwords file.
const _tempPrefix = '.passwords.yaml.';
