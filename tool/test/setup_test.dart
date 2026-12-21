import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late File passwords;
  late StringBuffer out;
  late StringBuffer err;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('setup-test');
    passwords = File('${dir.path}/config/passwords.yaml');
    out = StringBuffer();
    err = StringBuffer();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<int?> runSetup() {
    var counter = 0;
    final runner = CommandRunner<int>('tool', 'test')
      ..addCommand(
        SetupCommand(
          passwordsFile: passwords,
          generatePassword: () => 'generated-secret-${counter++}',
          out: out,
          err: err,
        ),
      );
    return runner.run(['setup']);
  }

  test(
    'creates development and test sections when the file is missing',
    () async {
      final code = await runSetup();

      expect(code, 0, reason: err.toString());
      final text = passwords.readAsStringSync();
      expect(text, matches(RegExp(r'^development:\s*$', multiLine: true)));
      expect(text, matches(RegExp(r'^test:\s*$', multiLine: true)));
      for (final key in ['database', 'serviceSecret']) {
        expect(
          RegExp('$key: "generated-secret-\\d"').allMatches(text),
          hasLength(2),
          reason: 'development and test each get a $key',
        );
      }
      for (var i = 0; i < 4; i++) {
        expect(text, contains('generated-secret-$i'));
      }
      expect(out.toString(), isNot(contains('generated-secret')));
    },
  );

  test('never overwrites an existing complete file', () async {
    passwords.parent.createSync(recursive: true);
    const original =
        'development:\n  database: "mine"\n  serviceSecret: "development-secret-0123456789abcdef"\n'
        'test:\n  database: "x"\n  serviceSecret: "test-secret-0123456789abcdef-012345"\n';
    passwords.writeAsStringSync(original);

    final code = await runSetup();

    expect(code, 0, reason: err.toString());
    expect(passwords.readAsStringSync(), original);
  });

  test(
    'a file without a test section fails naming file and section, unchanged',
    () async {
      passwords.parent.createSync(recursive: true);
      const original =
          'development:\n  database: "mine"\n  serviceSecret: "development-secret-0123456789abcdef"\n';
      passwords.writeAsStringSync(original);

      final code = await runSetup();

      expect(code, isNot(0));
      expect(err.toString(), contains(passwords.path));
      expect(err.toString(), contains('test'));
      expect(passwords.readAsStringSync(), original);
    },
  );

  test(
    'a service secret shorter than 32 characters fails naming file, '
    'section and key, unchanged',
    () async {
      passwords.parent.createSync(recursive: true);
      const original =
          'development:\n  database: "mine"\n'
          '  serviceSecret: "development-secret-0123456789abcdef"\n'
          'test:\n  database: "x"\n  serviceSecret: "short-secret-value"\n';
      passwords.writeAsStringSync(original);

      final code = await runSetup();

      expect(code, isNot(0));
      expect(err.toString(), contains(passwords.path));
      expect(
        err.toString(),
        contains(
          'the `serviceSecret` key in the `test` section is shorter than '
          '32 characters',
        ),
      );
      expect(err.toString(), isNot(contains('short-secret-value')));
      expect(passwords.readAsStringSync(), original);
    },
  );

  group('an existing file is read as YAML', () {
    Future<int?> check(String text) {
      passwords.parent.createSync(recursive: true);
      passwords.writeAsStringSync(text);
      return runSetup();
    }

    test('a section heading with a comment is a section', () async {
      const original =
          'development: # local\n  database: "mine"\n  serviceSecret: "development-secret-0123456789abcdef"\n'
          'test:   # tests\n  database: "x"\n  serviceSecret: "test-secret-0123456789abcdef-012345"\n';
      expect(await check(original), 0, reason: err.toString());
      expect(passwords.readAsStringSync(), original);
    });

    test('a nested serviceSecret is not the section\'s own', () async {
      const original =
          'development:\n  database: "mine"\n  other:\n'
          '    serviceSecret: "nested-value"\n'
          'test:\n  database: "x"\n  serviceSecret: "test-secret-0123456789abcdef-012345"\n';
      expect(await check(original), isNot(0));
      expect(
        err.toString(),
        contains(
          'missing the `serviceSecret` key in the `development` '
          'section',
        ),
      );
      expect(err.toString(), isNot(contains('nested-value')));
      expect(passwords.readAsStringSync(), original);
    });

    test('a file that is not YAML fails without quoting it', () async {
      const original =
          'development:\n  database: "unclosed-value\n'
          '  serviceSecret: [still-open\n';
      expect(await check(original), isNot(0));
      expect(err.toString(), contains(passwords.path));
      expect(err.toString(), contains('not valid YAML'));
      expect(err.toString(), isNot(contains('unclosed-value')));
      expect(err.toString(), isNot(contains('still-open')));
      expect(passwords.readAsStringSync(), original);
    });

    test('a section that is not a mapping is named', () async {
      const original =
          'development: "flat-value"\n'
          'test:\n  database: "x"\n  serviceSecret: "test-secret-0123456789abcdef-012345"\n';
      expect(await check(original), isNot(0));
      expect(err.toString(), contains('`development`'));
      expect(err.toString(), isNot(contains('flat-value')));
    });
  });
}
