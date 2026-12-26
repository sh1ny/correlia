import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

const _checkoutSha = '3d3c42e5aac5ba805825da76410c181273ba90b1';
const _miseSha = 'd5574b52816a478f9d4e6529a3f6ff17a8a36785';

File get _workflowFile =>
    File('${Directory.current.parent.path}/.github/workflows/ci.yml');

final _ci = _workflow(_workflowFile);

/// Reads a workflow as plain Dart maps and lists.
Map<String, Object?> _workflow(File file) {
  final parsed = _plain(loadYaml(file.readAsStringSync()));
  if (parsed is! Map<String, Object?>) {
    fail('${file.path} is not a mapping');
  }
  return parsed;
}

Object? _plain(Object? node) => switch (node) {
  YamlMap() => {
    for (final MapEntry(:key, :value) in node.entries)
      // YAML 1.1 parsers may read the key `on` as `true`.
      (key == true ? 'on' : '$key'): _plain(value),
  },
  YamlList() => [for (final item in node) _plain(item)],
  _ => node,
};

Map<String, Object?> _map(Object? value) {
  if (value is! Map<String, Object?>) fail('expected a mapping, got $value');
  return value;
}

const _gateId = 'linux-verification';
const _receiptArg = r' --file-reporter "json:$RUNNER_TEMP/ci-tests.json"';
const _commands = {
  'check': 'mise run check',
  'fast': 'mise exec -- dart test -x "db || e2e || plugin || load"$_receiptArg',
  'db': 'mise run test -- --tags db$_receiptArg',
  'e2e':
      r'mise run test -- --tags e2e --total-shards 2 --shard-index ${{ matrix.shard }}'
      '$_receiptArg',
  'plugin': 'mise run test -- --tags plugin$_receiptArg',
  'icinga2-sender': 'mise exec -- dart test$_receiptArg',
  'chrome':
      'mise exec -- dart test tool/demo/test/browser_enrichment_demo_test.dart'
      '$_receiptArg',
};

Map<String, Object?> _jobs() => _map(_ci['jobs']);
Map<String, Object?> _job(String id) => _map(_jobs()[id]);

List<Map<String, Object?>> _steps(String job) {
  final steps = _job(job)['steps'];
  if (steps is! List<Object?>) fail('steps is not a list');
  return [for (final step in steps) _map(step)];
}

String? _run(Map<String, Object?> step) {
  final run = step['run'];
  return run is String ? run.trim() : null;
}

int _indexOfRun(List<Map<String, Object?>> steps, String command) {
  final matches = [
    for (var i = 0; i < steps.length; i++)
      if (_run(steps[i]) == command) i,
  ];
  expect(matches, hasLength(1), reason: 'one step runs exactly `$command`');
  return matches.single;
}

String _envPrefix(String job) => job.replaceAll('-', '_').toUpperCase();

/// The two halves of the `e2e` job, as the gate names them.
const _e2eHalves = ['e2e-0', 'e2e-1'];

const _sourceJob = 'evaluation-build';

/// Each runner that builds the image, with its CPU, its Docker pair and the
/// proofs it gives.
const _packagingJobs = {
  'packaging-x64-engine-29-6': (
    runner: 'ubuntu-24.04',
    machine: 'x86_64',
    engine: '29.6.0',
    compose: '5.1.4',
    proofs: ['native', 'bundle', 'systemd'],
  ),
  'packaging-x64-engine-29-10': (
    runner: 'ubuntu-22.04',
    machine: 'x86_64',
    engine: '29.10.2',
    compose: '5.8.1',
    proofs: ['bundle'],
  ),
  'packaging-arm64': (
    runner: 'ubuntu-24.04-arm',
    machine: 'aarch64',
    engine: '29.6.0',
    compose: '5.1.4',
    proofs: ['native', 'systemd'],
  ),
};

final _requiredJobs = [
  ..._commands.keys,
  _sourceJob,
  ..._packagingJobs.keys,
];

/// The proofs of [job], as the gate names them.
List<String> _proofs(String job) => switch (_packagingJobs[job]) {
  final target? => [for (final proof in target.proofs) '$job-$proof'],
  null => job == 'e2e' ? _e2eHalves : [job],
};

Map<String, String> _successfulJobs() => {
  for (final job in _requiredJobs) ...{
    '${_envPrefix(job)}_RESULT': 'success',
    for (final proof in _proofs(job))
      '${_envPrefix(proof)}_VERIFIED': 'success',
  },
};

Future<ProcessResult> _execute(
  Map<String, Object?> step,
  Map<String, String> env, {
  String? workingDirectory,
}) => Process.run(
  '/bin/bash',
  ['-e', '-o', 'pipefail', '-c', _run(step)!],
  environment: env,
  workingDirectory: workingDirectory,
);

Future<ProcessResult> _gate(Map<String, String> env) =>
    _execute(_steps(_gateId).single, env);

String _testDone({
  String result = 'success',
  bool hidden = false,
  bool skipped = false,
}) => jsonEncode({
  'type': 'testDone',
  'testID': 1,
  'result': result,
  'hidden': hidden,
  'skipped': skipped,
});

void main() {
  test('runs on pull requests, main pushes and manual dispatch', () {
    final on = _map(_ci['on']);
    expect(
      on.keys,
      unorderedEquals([
        ...['pull_request', 'push', 'workflow_dispatch', 'workflow_call'],
      ]),
    );
    expect(_map(on['pull_request'])['branches'], ['main']);
    expect(_map(on['push'])['branches'], ['main']);
    expect(on, isNot(contains('pull_request_target')));
  });

  test('the independent test jobs and evaluation checks are required', () {
    final gate = _job(_gateId);
    expect(gate['name'], 'Linux verification');
    expect(
      gate['needs'],
      unorderedEquals(_requiredJobs),
    );
    expect(
      gate['needs'],
      unorderedEquals(_jobs().keys.where((id) => id != _gateId)),
    );
    expect(gate['if'], r'${{ always() }}');
    expect(gate, isNot(contains('continue-on-error')));
    final env = _map(_steps(_gateId).single['env']);
    for (final MapEntry(key: job, value: command) in _commands.entries) {
      final lane = _job(job);
      expect(lane['runs-on'], 'ubuntu-24.04');
      expect(lane, isNot(contains('needs')));
      expect(lane, isNot(contains('if')));
      expect(lane, isNot(contains('continue-on-error')));
      final steps = _steps(job);
      final run = steps[_indexOfRun(steps, command)];
      expect(run, isNot(contains('if')));
      expect(run, isNot(contains('continue-on-error')));
      final proof = steps.singleWhere((step) => step['id'] == 'verify');
      if (job == 'check') {
        expect(proof, same(run));
      } else {
        expect(steps.indexOf(run), lessThan(steps.indexOf(proof)));
      }
      final prefix = _envPrefix(job);
      expect(env['${prefix}_RESULT'], '\${{ needs.$job.result }}');
      // Each e2e half has its own output, checked in the shard test below.
      if (job == 'e2e') continue;
      expect(
        _map(lane['outputs'])['verified'],
        r'${{ steps.verify.outcome }}',
      );
      expect(env['${prefix}_VERIFIED'], '\${{ needs.$job.outputs.verified }}');
    }
    expect(
      _steps(
        'chrome',
      ).firstWhere((s) => _run(s) == _commands['chrome'])['working-directory'],
      'correlia_server',
    );
    expect(
      _steps(
        'fast',
      ).firstWhere((s) => _run(s) == _commands['fast'])['working-directory'],
      'correlia_server',
    );
    expect(
      _steps('icinga2-sender').firstWhere(
        (s) => _run(s) == _commands['icinga2-sender'],
      )['working-directory'],
      'correlia_icinga2_notify',
    );
  });

  test('all successful jobs pass Linux verification', () async {
    final result = await _gate(_successfulJobs());
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  });

  test('a failed check gate fails Linux verification', () async {
    final env = _successfulJobs()..['CHECK_RESULT'] = 'failure';
    final result = await _gate(env);
    expect(result.exitCode, isNot(0));
    expect('${result.stdout}${result.stderr}', contains('check:'));
  });

  test('a failed test job fails Linux verification', () async {
    for (final job in _commands.keys.where(
      (id) => id != 'check' && id != 'e2e',
    )) {
      final env = _successfulJobs()..['${_envPrefix(job)}_RESULT'] = 'failure';
      final result = await _gate(env);
      expect(result.exitCode, isNot(0), reason: 'failed job $job');
      expect('${result.stdout}${result.stderr}', contains('$job:'));
    }
  });

  test(
    'cancelled, skipped, and missing evidence fail Linux verification',
    () async {
      for (final (key, value) in [
        ('DB_RESULT', 'cancelled'),
        ('DB_RESULT', 'skipped'),
        ('DB_RESULT', ''),
        ('DB_VERIFIED', ''),
        ('DB_VERIFIED', 'skipped'),
      ]) {
        final env = _successfulJobs()..[key] = value;
        final result = await _gate(env);
        expect(result.exitCode, isNot(0), reason: '$key=$value');
        expect('${result.stdout}${result.stderr}', contains('db:'));
      }
    },
  );

  test('the e2e tier runs as two shards with separate proof', () {
    final job = _job('e2e');
    expect(job['name'], r'End-to-end tests (shard ${{ matrix.shard }})');
    expect(job['strategy'], {
      'fail-fast': false,
      'matrix': {
        'shard': [0, 1],
      },
    });
    expect(job['timeout-minutes'], 90);
    _indexOfRun(_steps('e2e'), _commands['e2e']!);
    expect(job['outputs'], {
      for (final shard in [0, 1])
        'verified-$shard':
            '\${{ matrix.shard == $shard && '
            "job.status == 'success' && steps.verify.outcome || '' }}",
    });
    final env = _map(_steps(_gateId).single['env']);
    for (final shard in [0, 1]) {
      expect(
        env['E2E_${shard}_VERIFIED'],
        '\${{ needs.e2e.outputs.verified-$shard }}',
      );
    }
  });

  test('both e2e halves are required for Linux verification', () async {
    final passed = await _gate(_successfulJobs());
    expect(passed.exitCode, 0, reason: '${passed.stdout}\n${passed.stderr}');
    for (final (key, values, failed) in [
      for (final half in _e2eHalves)
        (
          '${_envPrefix(half)}_VERIFIED',
          ['', 'skipped', 'cancelled', 'failure'],
          [half],
        ),
      ('E2E_RESULT', ['failure', 'cancelled', 'skipped', ''], _e2eHalves),
    ]) {
      for (final value in values) {
        final result = await _gate(_successfulJobs()..[key] = value);
        expect(result.exitCode, isNot(0), reason: '$key=$value');
        for (final half in _e2eHalves) {
          expect(
            '${result.stdout}${result.stderr}',
            failed.contains(half)
                ? contains('$half:')
                : isNot(contains('$half:')),
            reason: '$key=$value',
          );
        }
      }
    }
  });

  test(
    'evaluation checks run on both supported pairs after the same source',
    () {
      expect(
        _job(_sourceJob)['uses'],
        './.github/workflows/evaluation-build.yml',
      );
      for (final MapEntry(key: job, value: target) in _packagingJobs.entries) {
        final config = _job(job);
        expect(config['needs'], _sourceJob);
        expect(config['uses'], './.github/workflows/packaging-verify.yml');
        expect(config['with'], {
          'runner': target.runner,
          'machine': target.machine,
          'engine': target.engine,
          'compose': target.compose,
          'native': target.proofs.contains('native'),
          'bundle': target.proofs.contains('bundle'),
        });
        expect(config, isNot(contains('if')));
        expect(config, isNot(contains('continue-on-error')));
      }
      final verify = _workflow(
        File('${_workflowFile.parent.path}/packaging-verify.yml'),
      );
      final export = _map(_map(verify['jobs'])['verify'])['steps']! as List;
      expect(
        export.map(_map).where((step) => '${step['run']}'.endsWith(' Export')),
        [containsPair('if', r'${{ !inputs.native }}')],
      );
    },
  );

  test('evaluation receipts are required for Linux verification', () async {
    for (final (suffix, value) in [
      ('RESULT', 'failure'),
      ('RESULT', 'cancelled'),
      ('RESULT', 'skipped'),
      ('VERIFIED', ''),
    ]) {
      final env = _successfulJobs()
        ..['${_envPrefix(_sourceJob)}_$suffix'] = value;
      final result = await _gate(env);
      expect(result.exitCode, isNot(0), reason: '$suffix=$value');
      expect('${result.stdout}${result.stderr}', contains('$_sourceJob:'));
    }
  });

  test('native image jobs are required for Linux verification', () async {
    final gate = _map(_steps(_gateId).single['env']);
    for (final MapEntry(key: job, value: target) in _packagingJobs.entries) {
      final prefix = _envPrefix(job);
      expect(gate['${prefix}_RESULT'], '\${{ needs.$job.result }}');
      for (final value in ['failure', 'skipped', 'cancelled', '']) {
        final result = await _gate(
          _successfulJobs()..['${prefix}_RESULT'] = value,
        );
        expect(result.exitCode, isNot(0), reason: '$job=$value');
        for (final proof in _proofs(job)) {
          expect('${result.stdout}${result.stderr}', contains('$proof:'));
        }
      }
      for (final proof in target.proofs) {
        final receipt = '${prefix}_${proof.toUpperCase()}_VERIFIED';
        expect(gate[receipt], '\${{ needs.$job.outputs.$proof }}');
        for (final value in ['failure', 'skipped', 'cancelled', '']) {
          final result = await _gate(_successfulJobs()..[receipt] = value);
          expect(result.exitCode, isNot(0), reason: '$receipt=$value');
          // The other proof of the same runner is not blamed.
          expect(
            RegExp('::error::').allMatches('${result.stdout}'),
            hasLength(1),
          );
          expect('${result.stdout}', contains('$job-$proof:'));
        }
      }
    }
  });

  test('native image jobs run the real check on their own CPU', () {
    final file = File('${_workflowFile.parent.path}/packaging-verify.yml');
    final workflow = _workflow(file);
    expect(workflow['permissions'], {'contents': 'read'});
    expect(file.readAsStringSync(), isNot(contains('secrets.')));
    final MapEntry(key: id, value: job) = _map(workflow['jobs']).entries.single;
    final config = _map(job);
    expect(config['runs-on'], r'${{ inputs.runner }}');
    expect(config, isNot(contains('continue-on-error')));
    final outputs = _map(
      _map(_map(workflow['on'])['workflow_call'])['outputs'],
    );
    final steps = [for (final step in config['steps']! as List) _map(step)];
    expect(
      _map(
        steps.singleWhere(
          (step) => step['uses'] == 'actions/checkout@$_checkoutSha',
        )['with'],
      )['persist-credentials'],
      false,
    );
    int indexOf(String command) =>
        steps.indexWhere((step) => _run(step)?.contains(command) ?? false);
    final pair = indexOf(r'install-ci-docker.sh "$ENGINE" "$COMPOSE"');
    final checksum = indexOf('sha256sum --strict -c SHA256SUMS\n');
    final build = indexOf(r'[[ $(uname -m) == "$MACHINE" ]]');
    expect(pair, isNonNegative);
    expect(checksum, isNonNegative);
    expect(build, greaterThan(checksum));
    for (final (proof, command) in [
      ('native', 'tool/packaging/test/image_inputs.py'),
      ('native', 'tool/packaging/test/native_image.py'),
      ('systemd', 'tool/packaging/test/systemd_install.py'),
      for (final suite in [
        ...['bundle', 'credentials', 'network', 'lifecycle', 'receive'],
        ...['upgrade', 'https_access'],
      ])
        ('bundle', 'evaluation/test/${suite}_test.dart'),
    ]) {
      final step = steps.singleWhere((step) => step['id'] == proof);
      expect(
        step['if'],
        proof == 'systemd' ? 'inputs.native' : 'inputs.$proof',
      );
      expect(step, isNot(contains('continue-on-error')));
      expect(_run(step), contains(command));
      expect(steps.indexOf(step), greaterThan(build));
      expect(
        _map(outputs[proof])['value'],
        '\${{ jobs.$id.outputs.$proof }}',
      );
      expect(
        _map(config['outputs'])[proof],
        '\${{ steps.$proof.outcome }}',
      );
    }
  });

  test('only the source pair crosses jobs', () {
    final uploads = <Map<String, Object?>>[];
    for (final file
        in _workflowFile.parent.listSync().whereType<File>().toList()) {
      expect(
        file.readAsStringSync(),
        isNot(matches(r'docker (image )?(push|save)|cache-to|--push')),
        reason: file.path,
      );
      for (final job in _map(_workflow(file)['jobs']).values.map(_map)) {
        for (final step in (job['steps'] as List? ?? []).map(_map)) {
          final action = '${step['uses'] ?? ''}'.split('@').first;
          expect(
            action,
            anyOf(
              isEmpty,
              'actions/checkout',
              'jdx/mise-action',
              'actions/upload-artifact',
              'actions/download-artifact',
            ),
            reason: file.path,
          );
          if (action == 'actions/upload-artifact') {
            uploads.add(_map(step['with']));
          } else if (action == 'actions/download-artifact') {
            expect(_map(step['with'])['name'], 'correlia-source');
          }
        }
      }
    }
    final upload = uploads.single;
    expect(upload['name'], 'correlia-source');
    expect(upload['retention-days'], 1);
    expect(upload['if-no-files-found'], 'error');
    expect('${upload['path']}'.trim().split('\n'), [
      r'${{ runner.temp }}/release/correlia-*-source.tar.gz',
      r'${{ runner.temp }}/release/SHA256SUMS',
    ]);
  });

  test('only the protected publisher can write', () {
    final release = _workflow(
      File('${_workflowFile.parent.path}/release.yml'),
    );
    expect(release['on'], 'workflow_dispatch');
    expect(release['permissions'], {'contents': 'read'});
    expect(_map(release['concurrency'])['cancel-in-progress'], false);
    final jobs = _map(release['jobs']);
    expect(jobs.keys, unorderedEquals(['checks', 'publish']));

    final checks = _map(jobs['checks']);
    expect(checks['uses'], './.github/workflows/ci.yml');
    expect(
      checks['if'],
      "github.repository == 'sh1ny/correlia' && "
      "github.ref == 'refs/heads/main'",
    );

    final publish = _map(jobs['publish']);
    expect(publish['needs'], 'checks');
    expect(publish['environment'], 'release');
    // No status function, so a failed or skipped check skips the publisher.
    expect(publish['if'], "github.run_attempt == '1'");
    expect(publish, isNot(contains('continue-on-error')));
    expect(publish['permissions'], {
      'contents': 'write',
      'actions': 'read',
      'attestations': 'read',
    });

    // Every other job in every workflow can only read.
    final writers = <String>[];
    for (final file in _workflowFile.parent.listSync().whereType<File>()) {
      final workflow = _workflow(file);
      expect(file.readAsStringSync(), isNot(contains('secrets.')));
      for (final MapEntry(key: id, value: job) in _map(
        workflow['jobs'],
      ).entries) {
        final granted = _map(job)['permissions'] ?? workflow['permissions'];
        if (_map(granted).values.any((access) => access != 'read')) {
          writers.add('${file.uri.pathSegments.last}:$id');
        }
      }
    }
    expect(writers, ['release.yml:publish']);

    final steps = [for (final step in publish['steps']! as List) _map(step)];
    final script = _run(steps.last)!;
    int at(String text) {
      expect(script, contains(text));
      return script.indexOf(text);
    }

    // Everything that can refuse comes before the first write.
    final create = at('gh release create');
    for (final guard in [
      'set -euo pipefail',
      'actions/runs/\$GITHUB_RUN_ID/approvals',
      '.state == "approved" and .user.login == "sh1ny"',
      '.environments[]; .name == "release"',
      '| grep -Fxq true',
      'git ls-remote --refs --tags origin',
      'gh api --paginate',
      'sha256sum --strict -c SHA256SUMS',
    ]) {
      expect(at(guard), lessThan(create));
    }
    expect(at('--draft --target'), greaterThan(create));
    expect(at('gh release edit'), greaterThan(create));
  });

  test('the publisher refuses before it writes', () async {
    final step = _map(
      (_map(
                _map(
                  _workflow(
                    File('${_workflowFile.parent.path}/release.yml'),
                  )['jobs'],
                )['publish'],
              )['steps']!
              as List)
          .last,
    );
    // The hash comes from the job that packed the source, not from the artifact.
    expect(
      _map(step['env'])['SUMS'],
      r'${{ needs.checks.outputs.sums }}',
    );
    final packing = _workflow(
      File('${_workflowFile.parent.path}/evaluation-build.yml'),
    );
    final outputs = _map(
      _map(_map(packing['on'])['workflow_call'])['outputs'],
    );
    expect(
      _map(outputs['sums'])['value'],
      r'${{ jobs.source.outputs.sums }}',
    );
    final source = _map(_map(packing['jobs'])['source']);
    expect(
      _map(source['outputs'])['sums'],
      r'${{ steps.pack.outputs.sums }}',
    );
    expect(
      _map(_map(_map(_ci['on'])['workflow_call'])['outputs'])['sums'],
      containsPair(
        'value',
        r'${{ jobs.evaluation-build.outputs.sums }}',
      ),
    );

    final scratch = Directory.systemTemp.createTempSync('correlia-publish-');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final calls = File('${scratch.path}/calls');
    final version = File('${scratch.path}/VERSION');
    final dist = Directory('${scratch.path}/dist')..createSync();
    final sums = File('${dist.path}/SHA256SUMS');
    void pack(String name, String content) {
      version.writeAsStringSync('$name\n');
      final archive = 'correlia-$name-source.tar.gz';
      File('${dist.path}/$archive').writeAsStringSync(content);
      final hash = Process.runSync('sha256sum', [
        archive,
      ], workingDirectory: dist.path);
      sums.writeAsStringSync('${hash.stdout}');
    }

    String hashOf(File file) =>
        '${Process.runSync('sha256sum', [file.path]).stdout}'.split(' ').first;

    final bin = Directory('${scratch.path}/bin')..createSync();
    for (final (name, body) in [
      (
        'gh',
        r'''
printf '%s\n' "$*" >> calls
case "$*" in
  *"/actions/runs/7/approvals "*) reply=$APPROVALS ;;
  *"/releases?per_page=100 "*) reply=$RELEASES ;;
  "release verify "*) (( $(grep -c '^release verify' calls) > UNSIGNED )); exit ;;
  *) exit 0 ;;
esac
[[ $reply != fail ]] || exit 29
jq -r "${@: -1}" <<<"$reply"
''',
      ),
      ('sleep', ''),
      ('git', r'[[ $TAGS != fail ]] || exit 37; printf "%s" "$TAGS"'),
    ]) {
      final file = File('${bin.path}/$name')
        ..writeAsStringSync('#!/bin/bash\n$body');
      Process.runSync('chmod', ['+x', file.path]);
    }
    String approval({
      String state = 'approved',
      String login = 'sh1ny',
      String environment = 'release',
    }) => jsonEncode([
      {
        'state': state,
        'user': {'login': login},
        'environments': [
          {'name': environment},
        ],
      },
    ]);
    Future<(int, List<String>)> publish(Map<String, String> changed) async {
      if (calls.existsSync()) calls.deleteSync();
      final result = await _execute(step, {
        'PATH': '${bin.path}:${Platform.environment['PATH']}',
        'GH_REPO': 'sh1ny/correlia',
        'GITHUB_RUN_ID': '7',
        'GITHUB_SHA': 'abc',
        'APPROVALS': approval(),
        'TAGS': '',
        'UNSIGNED': '0',
        'RELEASES': '[{"tag_name": "v1.0"}]',
        'SUMS': hashOf(sums),
        ...changed,
      }, workingDirectory: scratch.path);
      final writes = calls
          .readAsLinesSync()
          .where((call) => call.startsWith('release '))
          .toList();
      return (result.exitCode, writes);
    }

    pack('0.1.0', 'approved');
    final approved = hashOf(sums);
    for (final (name, changed) in [
      ('failed approval lookup', {'APPROVALS': 'fail'}),
      ('no approval', {'APPROVALS': '[]'}),
      ('rejection', {'APPROVALS': approval(state: 'rejected')}),
      ('another reviewer', {'APPROVALS': approval(login: 'other')}),
      ('another environment', {'APPROVALS': approval(environment: 'x')}),
      ('failed tag lookup', {'TAGS': 'fail'}),
      ('existing tag', {'TAGS': 'abc\trefs/tags/v0.1.0'}),
      ('failed release lookup', {'RELEASES': 'fail'}),
      ('existing draft', {'RELEASES': '[{"tag_name": "v0.1.0"}]'}),
      ('missing hash', {'SUMS': ''}),
    ]) {
      final (code, writes) = await publish(changed);
      expect(code, isNot(0), reason: name);
      expect(writes, isEmpty, reason: name);
    }

    const publishing = [
      'release edit v0.1.0 --draft=false',
      'release verify v0.1.0',
    ];
    final (code, writes) = await publish({});
    expect(code, 0);
    expect(writes.first, startsWith('release create v0.1.0 '));
    expect(writes.first, contains('--draft --target abc'));
    expect(writes.first, isNot(contains('--prerelease')));
    expect(writes.skip(1), publishing);

    // A changed archive, alone and with a matching checksum file.
    File(
      '${dist.path}/correlia-0.1.0-source.tar.gz',
    ).writeAsStringSync('replaced');
    final (changed, changedWrites) = await publish({});
    expect(changed, isNot(0));
    expect(changedWrites, isEmpty);
    pack('0.1.0', 'replaced');
    final (replaced, replacedWrites) = await publish({'SUMS': approved});
    expect(replaced, isNot(0));
    expect(replacedWrites, isEmpty);

    // The signature arrives late, then never.
    for (final (unsigned, result, checks) in [('2', 0, 3), ('99', 1, 13)]) {
      final (code, writes) = await publish({'UNSIGNED': unsigned});
      expect(code, result);
      expect(writes.skip(1), [
        publishing.first,
        for (var i = 0; i < checks; i++) publishing.last,
      ]);
    }

    pack('0.1.0-rc.1', 'rehearsal');
    final (rehearsal, rehearsalWrites) = await publish({});
    expect(rehearsal, 0);
    expect(
      rehearsalWrites.first,
      endsWith('--prerelease --latest=false'),
    );
  });

  test('test receipts require a real pass', () async {
    final scratch = Directory.systemTemp.createTempSync('correlia-ci-receipt-');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final report = File('${scratch.path}/ci-tests.json');
    final verify = _steps('db').singleWhere((s) => s['id'] == 'verify');
    final env = {'RUNNER_TEMP': scratch.path};
    for (final (name, events) in [
      ('missing', null),
      ('empty', ''),
      ('hidden', _testDone(hidden: true)),
      ('skipped', _testDone(skipped: true)),
      ('failure', _testDone(result: 'failure')),
    ]) {
      if (events != null) report.writeAsStringSync('$events\n');
      final result = await _execute(verify, env);
      expect(result.exitCode, isNot(0), reason: '$name receipt');
      expect('${result.stdout}${result.stderr}', contains('test'));
    }
    report.writeAsStringSync('${_testDone(skipped: true)}\n${_testDone()}\n');
    final result = await _execute(verify, env);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    final noJq = await _execute(verify, {...env, 'PATH': scratch.path});
    expect(noJq.exitCode, isNot(0));
    expect('${noJq.stdout}${noJq.stderr}', contains('jq'));
  });

  test('each test job uses the pinned setup and verifies its runner', () {
    expect(
      _map(_ci['env'])['MISE_TRUSTED_CONFIG_PATHS'],
      r'${{ github.workspace }}',
    );
    for (final job in _commands.keys) {
      final steps = _steps(job);
      final actions = steps.where((s) => s.containsKey('uses')).toList();
      expect(actions.map((s) => s['uses']), [
        'actions/checkout@$_checkoutSha',
        'jdx/mise-action@$_miseSha',
      ]);
      expect(_map(actions.first['with'])['persist-credentials'], false);
      final mise = _map(actions.last['with']);
      expect(mise['version'].toString(), '2026.11.8');
      expect(mise['install'], true);
      expect(mise['cache'], true);
      final flutter = _indexOfRun(
        steps,
        'mise exec -- flutter --version\n'
        'mise exec -- flutter pub get --enforce-lockfile',
      );
      final check = _indexOfRun(
        steps,
        job == 'check' ? 'mise run check' : 'mise run doctor',
      );
      expect(steps.indexOf(actions.last), lessThan(flutter));
      expect(flutter, lessThan(check));
      if (job != 'check') {
        expect(check, lessThan(_indexOfRun(steps, _commands[job]!)));
      }
    }
  });

  test('pr_runs_share_a_cancelling_group', () {
    final concurrency = _map(_ci['concurrency']);
    expect(
      concurrency['group'],
      r'ci-${{ github.event_name }}-${{ github.event.pull_request.number || github.run_id }}',
    );
    expect(concurrency['group'], contains('github.event.pull_request.number'));
    expect(
      concurrency['cancel-in-progress'],
      r"${{ github.event_name == 'pull_request' }}",
    );
  });

  test('main_pushes_get_unique_uncancelled_groups', () {
    final concurrency = _map(_ci['concurrency']);
    // Outside pull requests the PR number is empty, so the group falls back
    // to the run id, which is unique per run.
    expect(
      concurrency['group'],
      contains('github.event.pull_request.number || github.run_id'),
    );
    // Cancellation is only true when the event is a pull request.
    expect(
      concurrency['cancel-in-progress'],
      r"${{ github.event_name == 'pull_request' }}",
    );
  });

  test('token_is_read_only_without_secrets', () {
    expect(_ci['permissions'], {'contents': 'read'});
    for (final job in _jobs().values) {
      expect(_map(job), isNot(contains('permissions')));
    }
    expect(_workflowFile.readAsStringSync(), isNot(contains('secrets.')));
  });

  test('install filesystem probes gate the plugin tier', () {
    final steps = _steps('plugin');
    final probe = _indexOfRun(steps, 'bash tool/ci_install_fs.sh');
    expect(probe, lessThan(_indexOfRun(steps, _commands['plugin']!)));
    expect(steps[probe], isNot(contains('if')));
    expect(steps[probe], isNot(contains('continue-on-error')));
  });

  test('user_namespaces_are_enabled_and_checked_before_test_tiers', () {
    // The plugin host's foreign-owner socket test starts its fixture under
    // `unshare --user --map-root-user --map-auto`; Ubuntu 24.04 runners
    // restrict unprivileged user namespaces through AppArmor by default.
    final steps = _steps('plugin');
    final userns = steps.indexWhere((step) {
      final run = _run(step);
      return run != null &&
          run.contains(
            'sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0',
          ) &&
          run.contains('unshare --user --map-root-user --map-auto -- true');
    });
    expect(userns, greaterThanOrEqualTo(0));
    // `--map-auto` delegates the mapping to the setuid helpers and the
    // runner's subordinate ranges; each is checked by name first.
    final run = _run(steps[userns])!;
    for (final prerequisite in [
      'command -v newuidmap newgidmap',
      '/etc/subuid',
      '/etc/subgid',
    ]) {
      expect(run, contains(prerequisite));
      expect(
        run.indexOf(prerequisite),
        lessThan(run.indexOf('unshare --user')),
      );
    }
    expect(userns, lessThan(_indexOfRun(steps, _commands['plugin']!)));
    final chrome = _steps('chrome');
    final sandbox = _indexOfRun(
      chrome,
      'sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0',
    );
    expect(sandbox, lessThan(_indexOfRun(chrome, _commands['chrome']!)));
  });
}
