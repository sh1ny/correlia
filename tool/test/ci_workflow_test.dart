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

const _evaluationJobs = [
  'evaluation-build',
  'evaluation-engine-29-6',
  'evaluation-engine-29-10',
];

/// Each required native image job with its runner and the CPU it must report.
const _nativeJobs = {
  'linux-image-amd64': (runner: 'ubuntu-24.04', machine: 'x86_64'),
  'linux-image-arm64': (runner: 'ubuntu-24.04-arm', machine: 'aarch64'),
};

Map<String, String> _successfulJobs() => {
  for (final job in [
    ..._commands.keys,
    ..._evaluationJobs,
    ..._nativeJobs.keys,
  ]) ...{
    '${_envPrefix(job)}_RESULT': 'success',
    for (final proof in job == 'e2e' ? _e2eHalves : [job])
      '${_envPrefix(proof)}_VERIFIED': 'success',
  },
};

Future<ProcessResult> _execute(
  Map<String, Object?> step,
  Map<String, String> env,
) => Process.run(
  '/bin/bash',
  ['-e', '-o', 'pipefail', '-c', _run(step)!],
  environment: env,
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
      unorderedEquals(['pull_request', 'push', 'workflow_dispatch']),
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
      unorderedEquals([
        ..._commands.keys,
        ..._evaluationJobs,
        ..._nativeJobs.keys,
      ]),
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
    'evaluation checks run on both supported pairs after the same build',
    () {
      expect(
        _job('evaluation-build')['uses'],
        './.github/workflows/evaluation-build.yml',
      );
      for (final (job, engine, compose) in [
        ('evaluation-engine-29-6', '29.6.0', '5.1.4'),
        ('evaluation-engine-29-10', '29.10.2', '5.8.1'),
      ]) {
        final config = _job(job);
        expect(config['needs'], 'evaluation-build');
        expect(config['uses'], './.github/workflows/evaluation-verify.yml');
        expect(config['with'], {'engine': engine, 'compose': compose});
        expect(config, isNot(contains('if')));
        expect(config, isNot(contains('continue-on-error')));
      }
    },
  );

  test('evaluation receipts are required for Linux verification', () async {
    for (final (job, suffix, value) in [
      ('evaluation-build', 'RESULT', 'failure'),
      ('evaluation-engine-29-6', 'RESULT', 'cancelled'),
      ('evaluation-engine-29-10', 'RESULT', 'skipped'),
      for (final job in _evaluationJobs) (job, 'VERIFIED', ''),
    ]) {
      final env = _successfulJobs()..['${_envPrefix(job)}_$suffix'] = value;
      final result = await _gate(env);
      expect(result.exitCode, isNot(0), reason: '$job $suffix=$value');
      expect('${result.stdout}${result.stderr}', contains('$job:'));
    }
    final result = await _gate(_successfulJobs());
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  });

  test('native image jobs are required for Linux verification', () async {
    for (final job in _nativeJobs.keys) {
      for (final (suffix, value) in [
        ('RESULT', 'failure'),
        ('RESULT', 'skipped'),
        ('RESULT', 'cancelled'),
        ('VERIFIED', ''),
        ('VERIFIED', 'failure'),
      ]) {
        final env = _successfulJobs()..['${_envPrefix(job)}_$suffix'] = value;
        final result = await _gate(env);
        expect(result.exitCode, isNot(0), reason: '$job $suffix=$value');
        expect('${result.stdout}${result.stderr}', contains('$job:'));
      }
    }
    final env = _map(_steps(_gateId).single['env']);
    for (final job in _nativeJobs.keys) {
      final prefix = _envPrefix(job);
      expect(env['${prefix}_RESULT'], '\${{ needs.$job.result }}');
      expect(env['${prefix}_VERIFIED'], '\${{ needs.$job.outputs.verified }}');
    }
  });

  test('native image jobs run the real check on their own CPU', () {
    for (final MapEntry(key: job, value: target) in _nativeJobs.entries) {
      final config = _job(job);
      expect(config['needs'], 'evaluation-build');
      expect(config['uses'], './.github/workflows/linux-image.yml');
      expect(config['with'], {
        'runner': target.runner,
        'machine': target.machine,
      });
      expect(config, isNot(contains('if')));
      expect(config, isNot(contains('continue-on-error')));
    }
    final file = File('${_workflowFile.parent.path}/linux-image.yml');
    final workflow = _workflow(file);
    expect(workflow['permissions'], {'contents': 'read'});
    expect(file.readAsStringSync(), isNot(contains('secrets.')));
    final MapEntry(key: id, value: job) = _map(workflow['jobs']).entries.single;
    final native = _map(job);
    expect(native['runs-on'], r'${{ inputs.runner }}');
    expect(native, isNot(contains('continue-on-error')));
    final outputs = _map(
      _map(_map(workflow['on'])['workflow_call'])['outputs'],
    );
    expect(
      _map(outputs['verified'])['value'],
      '\${{ jobs.$id.outputs.verified }}',
    );
    expect(
      _map(native['outputs'])['verified'],
      r'${{ steps.verify.outcome }}',
    );
    final steps = [for (final step in native['steps']! as List) _map(step)];
    expect(
      _map(
        steps.singleWhere(
          (step) => step['uses'] == 'actions/checkout@$_checkoutSha',
        )['with'],
      )['persist-credentials'],
      false,
    );
    final verify = steps.singleWhere((step) => step['id'] == 'verify');
    expect(verify, isNot(contains('continue-on-error')));
    expect(_run(verify), contains(r'[[ $(uname -m) == "$MACHINE" ]]'));
    expect(_run(verify), contains('tool/packaging/test/native_image.py'));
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
