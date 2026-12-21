import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// The repository root; tests run from `correlia_server`.
final _repoRoot = Directory.current.parent;

/// `tool setup` as its own process with [root] as the repository root.
Future<Process> _startSetup(Directory root, {String? pause}) => Process.start(
  Platform.resolvedExecutable,
  ['${_repoRoot.path}/tool/bin/tool.dart', 'setup'],
  workingDirectory: root.path,
  environment: {'CORRELIA_TOOL_SETUP_PAUSE': ?pause},
);

/// A started setup with its collected output.
final class _Setup {
  _Setup(this.process) {
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          _out.writeln(line);
          if (line.startsWith('setup paused: ')) _paused.complete();
        });
    process.stderr.transform(utf8.decoder).listen(_err.write);
  }

  final Process process;
  final _out = StringBuffer();
  final _err = StringBuffer();
  final _paused = Completer<void>();

  String get out => '$_out';
  String get err => '$_err';

  /// Completes once setup printed that it paused.
  Future<void> paused() => Future.any([
    _paused.future,
    process.exitCode.then(
      (code) => throw StateError('setup exited $code before pausing: $err'),
    ),
  ]);
}

/// The keys under each top-level section of a passwords file.
Map<String, Set<String>> _sections(String text) {
  final sections = <String, Set<String>>{};
  Set<String>? current;
  for (final line in const LineSplitter().convert(text)) {
    if (RegExp(r'^(\w+):\s*$').firstMatch(line) case final m?) {
      current = sections.putIfAbsent(m[1]!, () => {});
    } else if (RegExp(r'^\s+(\w+): "\S+"$').firstMatch(line) case final m?) {
      current?.add(m[1]!);
    }
  }
  return sections;
}

const _whole = {
  'development': {'database', 'serviceSecret'},
  'test': {'database', 'serviceSecret'},
};

/// Every file in [dir] and its permission bits for group and others.
Map<String, int> _groupAndOther(Directory dir) => {
  for (final entry in dir.listSync())
    entry.uri.pathSegments.last: entry.statSync().mode & 0x3f,
};

void main() {
  late Directory root;
  late Directory config;
  late File passwords;

  setUp(() {
    root = Directory.systemTemp.createTempSync('setup-passwords-');
    config = Directory('${root.path}/correlia_server/config');
    passwords = File('${config.path}/passwords.yaml');
    // The tool reads its pins from these two files at start.
    for (final pinned in ['mise.toml', 'correlia_server/pubspec.yaml']) {
      File('${root.path}/$pinned')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          File('${_repoRoot.path}/$pinned').readAsStringSync(),
        );
    }
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('Fresh clone', () async {
    final setup = _Setup(await _startSetup(root));
    expect(await setup.process.exitCode, 0, reason: setup.err);

    expect(_sections(passwords.readAsStringSync()), _whole);
    expect(_groupAndOther(config), {'passwords.yaml': 0});
    expect(setup.out, contains('created ${passwords.path}'));
    // The passwords file and setup's temporary files stay out of git.
    for (final path in [
      'correlia_server/config/passwords.yaml',
      'correlia_server/config/.passwords.yaml.1234.5678.tmp',
    ]) {
      final ignored = await Process.run('git', [
        'check-ignore',
        '-q',
        path,
      ], workingDirectory: _repoRoot.path);
      expect(ignored.exitCode, 0, reason: '$path is not ignored');
    }
  });

  test('WT4 an interrupted or competing setup', () async {
    // First run: stopped after half the file is written.
    final stopped = _Setup(await _startSetup(root, pause: 'partial'));
    await stopped.paused();
    expect(passwords.existsSync(), isFalse);
    final partial = _groupAndOther(config);
    expect(partial, hasLength(1), reason: 'one temporary file');
    expect(partial.values, everyElement(0));
    stopped.process.kill(ProcessSignal.sigkill);
    await stopped.process.exitCode;
    expect(passwords.existsSync(), isFalse);
    expect(_groupAndOther(config).values, everyElement(0));

    final next = _Setup(await _startSetup(root));
    expect(await next.process.exitCode, 0, reason: next.err);
    expect(_sections(passwords.readAsStringSync()), _whole);
    expect(_groupAndOther(config), {'passwords.yaml': 0});

    // Second run: two setups at once on a clone with no passwords file.
    passwords.deleteSync();
    final both = [
      for (var i = 0; i < 2; i++)
        _Setup(await _startSetup(root, pause: 'publish')),
    ];
    await Future.wait([for (final s in both) s.paused()]);
    expect(passwords.existsSync(), isFalse);
    final written = _groupAndOther(config);
    expect(written, hasLength(2), reason: 'two temporary files');
    expect(written.values, everyElement(0));
    await Future.wait([for (final s in both) s.process.stdin.close()]);
    final codes = await Future.wait([
      for (final s in both) s.process.exitCode,
    ]);
    expect(codes, [0, 0], reason: both.map((s) => s.err).join());
    expect(
      [for (final s in both) s.out.contains('created ')],
      unorderedEquals([true, false]),
    );
    expect(
      [for (final s in both) s.out.contains('kept ')],
      unorderedEquals([true, false]),
    );
    expect(_sections(passwords.readAsStringSync()), _whole);
    expect(_groupAndOther(config), {'passwords.yaml': 0});
  });

  test('Existing file without a test service secret', () async {
    config.createSync(recursive: true);
    const original =
        'development:\n'
        '  database: "dev-database-value"\n'
        '  serviceSecret: "dev-secret-value-0123456789abcdef"\n'
        '\n'
        'test:\n'
        '  database: "test-database-value"\n';
    passwords.writeAsStringSync(original);

    final setup = _Setup(await _startSetup(root));
    expect(await setup.process.exitCode, isNot(0));
    expect(setup.err, contains(passwords.path));
    expect(setup.err, contains('`test`'));
    expect(setup.err, contains('`serviceSecret`'));
    expect(setup.err, isNot(contains('`development`')));
    for (final value in ['dev-database', 'dev-secret', 'test-database']) {
      expect('${setup.out}${setup.err}', isNot(contains(value)));
    }
    expect(passwords.readAsStringSync(), original);
  });
}
