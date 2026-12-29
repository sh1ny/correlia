import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

import 'evidence.dart';
import 'inputs.dart';
import 'loopbacks.dart';
import 'observations.dart';
import 'operator.dart';
import 'owned_http.dart';
import 'private_database.dart';
import 'private_server.dart';
import 'run_directory.dart';

const _stageLimit = Duration(seconds: 60);
const _buildLimit = Duration(minutes: 5);
const _verified =
    'Verified all eight delivered observations. The live console is clear.';
const _brokerName = 'jetstream';

/// Runs the simulated M2 integration exercise, never reaching live feeds.
Future<void> main(List<String> args) => runEnrichmentDemo(args);

/// Runs the production demo with optional process-test barriers.
///
/// [limitForTest] replaces every stage limit with the time left of one budget
/// that starts now. Only tests override the demo's limits.
Future<void> runEnrichmentDemo(
  List<String> args, {
  @visibleForTesting Future<void> Function(DemoChild)? beforeBrokerStopForTest,
  @visibleForTesting Future<int> Function(DemoChild)? brokerExitForTest,
  @visibleForTesting Future<void> Function(DemoChild)? beforeServerStopForTest,
  @visibleForTesting Future<int> Function(DemoChild)? serverExitForTest,
  @visibleForTesting String Function(String)? typedCodeForTest,
  @visibleForTesting Duration? limitForTest,
}) async {
  final clock = Stopwatch()..start();
  final check = switch (args) {
    [] => false,
    ['--check'] => true,
    _ => null,
  };
  if (check == null) {
    stderr.writeln('Usage: mise run demo:enrichment [--check]');
    exitCode = 64;
    return;
  }
  final cancellation = _Cancellation();
  final signals = [
    for (final signal in [ProcessSignal.sigint, ProcessSignal.sigterm])
      signal.watch().listen((_) => cancellation.request()),
  ];
  final checkout = Directory.current.absolute;
  final helper = File(p.join(checkout.path, 'tool', 'demo', 'demo_os.py'));
  DemoRun? run;
  _Demo? demo;
  try {
    run = await DemoRun.reserve(checkout, helper: helper);
    for (final entry in run.retained.entries) {
      stderr.writeln('Kept earlier demo ${entry.key}: ${entry.value}');
    }
    stdout.writeln('Demo run ${run.id}');
    demo = _Demo(
      run,
      checkout,
      cancellation,
      check: check,
      beforeBrokerStopForTest: beforeBrokerStopForTest,
      brokerExitForTest: brokerExitForTest,
      beforeServerStopForTest: beforeServerStopForTest,
      serverExitForTest: serverExitForTest,
      typedCodeForTest: typedCodeForTest,
      clock: clock,
      limitForTest: limitForTest,
    );
    await demo.exercise();
  } on DemoStartCancelled {
    if (check) {
      stderr.writeln('Demo check interrupted before verification.');
      exitCode = 1;
    } else {
      stdout.writeln('Stopping demo.');
    }
  } on Object catch (error) {
    stderr.writeln('Demo failed: $error');
    exitCode = 1;
  } finally {
    Future<void> clean(String label, FutureOr<void> Function() stop) async {
      try {
        await stop();
      } on Object catch (error) {
        stderr.writeln('Could not stop $label: $error');
        exitCode = 1;
      }
    }

    if (demo != null) await demo.cleanUp(clean);
    if (run case final reserved?) {
      await clean('the run hold', reserved.release);
      await clean('run cleanup', () async {
        final sweep = await DemoRun.sweep(
          checkout,
          helper: helper,
          id: reserved.id,
        );
        if (sweep.retained[reserved.id] case final reason?) {
          stderr.writeln('Kept ${reserved.directory.path}: $reason');
          exitCode = 1;
        } else {
          stdout.writeln('Released demo run ${reserved.id}');
        }
      });
    }
    for (final signal in signals) {
      await signal.cancel();
    }
    if (cancellation.failure case final failure? when exitCode == 0) {
      stderr.writeln('Demo failed: $failure');
      exitCode = 1;
    }
    if (exitCode == 0 && demo?._verifiedForCheck == true) {
      stdout.writeln(_verified);
    }
  }
}

final class _Cancellation {
  final _stop = Completer<void>();
  DemoChild? active;
  StateError? failure;
  bool get requested => _stop.isCompleted;

  void request([StateError? cause]) {
    failure ??= cause;
    if (requested) return;
    _stop.complete();
    final child = active;
    if (child != null) unawaited(child.closeInput());
  }

  void check() {
    if (failure case final cause?) throw cause;
    if (requested) throw const DemoStartCancelled();
  }

  Future<bool> next(StreamIterator<String> input) async {
    final received = await Future.any([
      input.moveNext(),
      _stop.future.then((_) => false),
    ]);
    if (failure case final cause?) throw cause;
    return received;
  }
}

final class _Demo {
  _Demo(
    this._run,
    this._checkout,
    this._cancel, {
    required this.check,
    this.beforeBrokerStopForTest,
    this.brokerExitForTest,
    this.beforeServerStopForTest,
    this.serverExitForTest,
    this.typedCodeForTest,
    required this._clock,
    this.limitForTest,
  }) : inputs = DemoInputs(_run.directory),
       _server = DemoServer(_run, _checkout),
       console = Directory(p.join(_run.directory.path, 'console'));

  final DemoRun _run;
  final Directory _checkout;
  final _Cancellation _cancel;
  final bool check;
  final Future<void> Function(DemoChild)? beforeBrokerStopForTest;
  final Future<int> Function(DemoChild)? brokerExitForTest;
  final Future<void> Function(DemoChild)? beforeServerStopForTest;
  final Future<int> Function(DemoChild)? serverExitForTest;
  final String Function(String)? typedCodeForTest;
  final Stopwatch _clock;
  final Duration? limitForTest;
  final DemoInputs inputs;
  final Directory console;
  final DemoServer _server;
  DemoServerSession? _session;
  DemoMailbox? _mail;
  DemoOperator? _operator;
  DemoChild? _broker;
  LinuxProcess? _brokerOwner;
  bool _stoppingBroker = false;
  bool _verifiedForCheck = false;
  DemoLoopbacks? _fixtures;
  late final Uri _nats;
  late final String _natsTrustRoot;
  late final String _pluginDigest;
  var _consumeNumber = 0;

  String get _root => _run.directory.path;
  Directory get _plugins => Directory(p.join(_root, 'plugins'));
  File get _natsCA => File(p.join(_root, 'nats-root.pem'));
  String get _natsdev => p.join(_root, 'natsdev');
  DemoServerSession get _ready => _session!;
  DemoLoopbacks get _fixture => _fixtures!;
  EndpointDeadLetter get _queue => _ready.rpc.deadLetter;
  File get _viewerCode => File(p.join(_root, 'viewer-code'));

  /// The time left for [stage], or null when the normal limits apply.
  Duration? _left(String stage) {
    final limit = limitForTest;
    if (limit == null) return null;
    final left = limit - _clock.elapsed;
    if (left > Duration.zero) return left;
    throw DemoEvidenceError(stage, 'deadline', 'command completed', 'expired');
  }

  Future<void> exercise() async {
    _cancel.check();
    stdout.writeln('Building the private broker, output plugin and console.');
    final repo = _checkout.parent.path;
    await _command('build-nats', 'go', [
      '-C',
      p.join(repo, 'tool', 'natsdev'),
      'build',
      '-mod=readonly',
      '-trimpath',
      '-o',
      _natsdev,
      '.',
    ], limit: _buildLimit);
    openPluginDirectory(_plugins.path).close();
    final plugin = File(p.join(_plugins.path, 'output-nats'));
    await _command('build-plugin', 'go', [
      '-C',
      p.join(repo, 'plugins'),
      'build',
      '-mod=readonly',
      '-trimpath',
      '-o',
      plugin.path,
      './output-nats',
    ], limit: _buildLimit);
    await _command('protect-plugin', '/usr/bin/chmod', ['700', plugin.path]);
    _pluginDigest = (await sha256.bind(plugin.openRead()).first).toString();
    final flutterDirectory = Directory(p.join(repo, 'correlia_flutter'));
    await _command(
      'build-console',
      '/usr/bin/flock',
      [
        '-w',
        '${_buildLimit.inSeconds}',
        p.join(_run.lockFile.parent.path, 'flutter.lock'),
        'flutter',
        'build',
        'web',
        '--base-href',
        '/',
        '--output',
        console.path,
        '--dart-define=SERVER_URL=',
        '--no-web-resources-cdn',
      ],
      directory: flutterDirectory,
      limit: _buildLimit,
    );
    _cancel.check();
    await inputs.prepare();
    _fixtures = await DemoLoopbacks.start(inputs.signingKey);
    _mail = await DemoMailbox.start(viewerCode: check ? null : _viewerCode);
    await _startBroker();

    final rev1 = await _revision(1, null);
    await _start('storage', rev1, ProcessRole.api);
    final time = DateTime.now().toUtc().subtract(const Duration(seconds: 1));
    final firing = [
      for (final source in DemoSource.values) DemoObservation(source, time),
    ];
    final [alertmanager, thanos, icinga, generic] = firing;
    final active1 = await _activeSnapshot(1);
    await _admit(thanos, 503);
    final storage = await _queue.status();
    requireDemo(storage.pressure, 'storage', 'HTTP 503', 'pressure');
    requireDemo(storage.pendingRows, 0, 'HTTP 503', 'pending rows');
    await _stopServer();

    final rev2 = await _revision(2, active1);
    await _start('inbox', rev2, ProcessRole.api);
    final pin2 = await _activeSnapshot(2);
    requireDemo(pin2 != active1, true, 'revision 2', 'new snapshot');
    await _admit(generic, 202);
    requireDemo(
      (await _queue.status()).pendingRows,
      1,
      'inbox pressure',
      'occupied slot',
    );
    await _admit(thanos, 503);
    final full = await _queue.status();
    requireDemo(full.pressure, 'inbox', 'HTTP 503', 'pressure');
    requireDemo(full.pendingRows, 1, 'HTTP 503', 'pending rows');
    await _stopServer();

    await _start('resume', rev2, ProcessRole.all);
    requireDemo(
      await _activeSnapshot(2),
      pin2,
      'revision 2 restart',
      'snapshot',
    );
    final rawFilter = QueueFailureFilter(
      kind: QueueFailureKind.raw,
      scopeId: DemoSource.generic.id,
    );
    final raw = await _onlyFailure(
      rawFilter,
      'unmapped_field',
      'raw dead letter',
    );
    requireDemo(raw.snapshotId, pin2, 'raw dead letter', 'stored snapshot');
    final rawRef = '${raw.scopeId} #${raw.occurrence}';
    stdout.writeln('Raw dead letter $rawRef: ${raw.errorClass}');
    await _poll('inbox recovery', () async {
      final queue = await _queue.status();
      return queue.pendingRows == 0 && queue.pressure == null ? true : null;
    });
    await _admit(thanos, 202);
    final receipt = await thanosReceipt(_run, _ready, thanos);
    await _drained();
    await _stopServer();
    stdout.writeln(
      'Verified inbox and storage HTTP 503 with Retry-After, then successful admission.',
    );

    final rev3 = await _revision(3, pin2);
    await _start('replay', rev3, ProcessRole.all);
    final pin3 = await _activeSnapshot(3);
    requireDemo(pin3 != pin2, true, 'revision 3', 'new snapshot');
    verifyDemoReplay(
      'raw replay',
      raw.occurrence,
      await _queue.replay(QueueFailureKind.raw, raw.occurrence),
    );
    await _admit(alertmanager, 202);
    await _admit(icinga, 202);
    final deliveryFilter = QueueFailureFilter(
      kind: QueueFailureKind.delivery,
      scopeId: demoWebhookOutput,
    );
    final dead = await _onlyFailure(
      deliveryFilter,
      'http_permanent',
      'delivery dead letter',
    );
    final deliveryRef = '${dead.scopeId} #${dead.occurrence}';
    stdout.writeln('Delivery dead letter $deliveryRef: ${dead.errorClass}');
    requireDemo(
      _fixture.deliveries.length,
      1,
      'delivery dead letter',
      'received calls',
    );
    requireDemo(
      demoOutputLane(await _queue.status(), demoWebhookOutput).usedRows,
      1,
      'delivery dead letter',
      'reserved rows',
    );
    await _drained();
    final beforeReplay = verifyDemoEvents(firing, await _retained());
    final general = beforeReplay[generic.name]!.event;
    verifyDemoRaw(general, raw.workId, raw.workAt, 'raw replay');
    requireDemo(
      general.pipeline.version,
      pin3,
      'raw replay',
      'replay snapshot',
    );
    final ruler = beforeReplay[thanos.name]!.event;
    verifyDemoRaw(ruler, receipt.id, receipt.time, 'Thanos enrichment');
    final receiptTime = EventTimestamp.parse(
      receipt.time.toUtc().toIso8601String(),
    );
    verifyDemoQueryTime(
      receiptTime,
      ruler.observedAt,
      _fixture.queries,
      calls: 1,
    );
    final annotated = beforeReplay[alertmanager.name]!;
    requireDemo(
      _fixture.deliveries.single.id,
      annotated.event.eventId,
      'initial webhook',
      'event ID',
    );
    requireDemo(
      equalDemoBytes(
        _fixture.deliveries.single.bytes,
        utf8.encode(annotated.wire),
      ),
      true,
      'initial webhook',
      'exact event bytes',
    );

    for (final observation in [thanos, alertmanager, generic]) {
      await _verifySimulator(
        observation,
        beforeReplay[observation.name]!.event,
        pin3,
        observation == thanos ? pin2 : pin3,
      );
    }
    verifyDemoQueryTime(
      receiptTime,
      ruler.observedAt,
      _fixture.queries,
      calls: 2,
    );
    requireDemo(
      (await _failures(rawFilter)).isEmpty,
      true,
      'raw replay',
      'cleared dead letter',
    );
    stdout.writeln('Raw replay $rawRef: committed to JetStream.');
    stdout.writeln(
      'Verified the stored simulator traces, including the Thanos instant query.',
    );

    _fixture.acceptDelivery = true;
    await replayDemoDelivery(
      _queue,
      dead,
      acknowledged: () {
        _fixture.checkRequests();
        return _fixture.deliveries.length == 2;
      },
      verifyRecovered: () async {
        final [first, second] = _fixture.deliveries;
        requireDemo(
          (second.id, second.signature) == (first.id, first.signature),
          true,
          'delivery replay',
          'unchanged headers',
        );
        requireDemo(
          equalDemoBytes(first.bytes, second.bytes),
          true,
          'delivery replay',
          'unchanged bytes',
        );
        final afterReplay = verifyDemoEvents(firing, await _retained());
        for (final name in beforeReplay.keys) {
          final before = beforeReplay[name]!;
          final after = afterReplay[name]!;
          requireDemo(
            before.sequence == after.sequence && before.wire == after.wire,
            true,
            name,
            'unchanged JetStream row',
          );
        }
      },
      report: stdout.writeln,
      limit: _left('delivery replay') ?? _stageLimit,
      checkCancelled: _cancel.check,
    );
    final actor = _operator!.actor;
    requireDemo(
      (await replayActors(_run, _ready)).toString(),
      ['operator $actor', 'operator $actor'].toString(),
      'replays',
      'recorded person',
    );
    stdout.writeln('Both replays are recorded for the signed-in admin.');
    await _checkLive(firing);
    _table(firing);
    stdout.writeln('Console: ${_ready.consoleUrl}');
    if (!check) {
      stdout.writeln(
        'Sign in as $demoViewer. Read the latest code in ${_viewerCode.path}. Choose Alerts.',
      );
    }
    stdout.writeln(
      'Inspect JetStream: ${_quote(_natsdev)} consume --url ${_quote('$_nats')} --tls-ca ${_quote(_natsCA.path)}',
    );

    StreamIterator<String>? input;
    try {
      if (!check) {
        input = StreamIterator(
          stdin.transform(utf8.decoder).transform(const LineSplitter()),
        );
        stdout.writeln(
          'Confirm the four firing alerts in the console, then press Enter to send recoveries.',
        );
        if (!await _cancel.next(input)) throw const DemoStartCancelled();
      }
      _checkBroker();
      final end = DateTime.now().toUtc();
      final recovery = [
        for (final source in DemoSource.values)
          DemoObservation(source, time, ended: end),
      ];
      for (final observation in recovery) {
        await _admit(observation, 202);
      }
      await _drained();
      verifyDemoEvents([...firing, ...recovery], await _retained());
      await _checkLive(const []);
      _fixture.checkRequests();
      requireDemo(_fixture.queries.length, 2, 'recoveries', 'no extra queries');
      requireDemo(
        _fixture.deliveries.length,
        2,
        'recoveries',
        'no extra delivery',
      );
      _checkBroker();
      _table(recovery);
      if (check) {
        _verifiedForCheck = true;
        return;
      }
      stdout.writeln(_verified);
      if (input != null) {
        stdout.writeln(
          'Check the same console page without reloading. Press Ctrl-C to stop.',
        );
        while (await _cancel.next(input)) {
          /* Wait for the terminal to interrupt. */
        }
      }
    } finally {
      await input?.cancel();
    }
  }

  Future<File> _revision(int number, String? expected) => inputs.revision(
    number,
    expected,
    natsTrustRoot: _natsTrustRoot,
    nats: _nats,
    fixtures: _fixture.origin,
    pluginDigest: _pluginDigest,
  );

  Future<void> _start(String phase, File revision, ProcessRole role) async {
    _cancel.check();
    stdout.writeln('Starting $phase (${role.name}).');
    final session = _session = await _server.startReady(
      phase,
      role,
      consoleDirectory: console,
      checkMode: check,
      ingestConfig: revision,
      secretKey: inputs.encryptionKey,
      secretImport: inputs.importer,
      mailPort: _mail?.port,
      pluginDirectory: _plugins,
      stopRequested: () => _cancel.requested,
      startupLimit: _left(phase) ?? _stageLimit,
      httpLimit: _left(phase),
    );
    final exit = serverExitForTest?.call(session.child) ?? session.child.exited;
    unawaited(
      exit.then((code) {
        if (identical(_session, session)) {
          _cancel.request(
            StateError('Serverpod $phase exited unexpectedly (code $code)'),
          );
        }
      }),
    );
    try {
      if (_operator case final operator?) {
        _mail?.server = session;
        session.rpc.authKeyProvider = operator;
      } else {
        _operator = await DemoOperator.signIn(
          session,
          _mail!,
          limit: _left('$phase sign-in') ?? _stageLimit,
          typedCodeForTest: typedCodeForTest,
        );
        stdout.writeln('Signed in the demo admin with an emailed code.');
        // An interactive run mails the viewer's codes later.
        if (check) await _closeMail();
      }
      await session.rpc.alertConsole.snapshot().timeout(
        _left('$phase snapshot') ?? _stageLimit,
      );
    } on Object {
      // An interrupt or a lost process is the real cause.
      _cancel.check();
      rethrow;
    }
  }

  Future<void> _closeMail() async {
    final mail = _mail;
    _mail = null;
    await mail?.close();
  }

  Future<void> _stopServer() async {
    final session = _session;
    if (session == null) return;
    // Disarm this exact attempt before closing its lease. A late exit cannot
    // cancel a later phase.
    _session = null;
    final code = await session.stop(requireIntentional: check);
    requireDemo(code, 0, 'Serverpod', 'clean exit code');
  }

  Future<void> _startBroker() async {
    _cancel.check();
    final limit = _left(_brokerName);
    final broker = _broker = await _run.launch(
      _brokerName,
      DemoLaunchMode.nats,
      _natsdev,
      [
        'serve',
        '--store',
        p.join(_root, 'jetstream'),
        '--max-store',
        '${32 << 20}',
        '--shutdown-receipt',
        _run.receipt(_brokerName).path,
        '--attempt-token',
        _run.attemptToken(_brokerName),
        '--demo-tls-ca',
        _natsCA.path,
        if (limit != null) ...[
          '--ready-limit',
          _goDuration(limit),
          '--stop-limit',
          _goDuration(limit),
        ],
      ],
    );
    final exit = brokerExitForTest?.call(broker) ?? broker.exited;
    unawaited(
      exit.then((code) {
        if (!_stoppingBroker && !_cancel.requested) {
          _cancel.request(
            StateError('JetStream exited unexpectedly (code $code)'),
          );
        }
      }),
    );
    _cancel.active = broker;
    final String line;
    try {
      if (_cancel.requested) await broker.closeInput();
      line = await broker.waitForLine(
        RegExp(r'^ready tls://127\.0\.0\.1:[0-9]+$'),
        timeout: _left(_brokerName) ?? _stageLimit,
      );
    } on Object {
      _cancel.check();
      rethrow;
    } finally {
      _cancel.active = null;
    }
    _cancel.check();
    _nats = Uri.parse(line.substring('ready '.length));
    final identity = broker.targetIdentity!;
    _brokerOwner = LinuxProcess(identity.pid, identity.started);
    _checkBroker();
    _natsTrustRoot = await _natsCA.readAsString();
    final setup = await _command('stream', _natsdev, [
      'stream',
      '--url',
      '$_nats',
      '--tls-ca',
      _natsCA.path,
      '--exit-on-stdin-close',
      if (_left('stream') case final left?) ...[
        '--setup-limit',
        _goDuration(left),
      ],
    ], mode: DemoLaunchMode.managed);
    requireDemo(
      (await setup.stdoutFile.readAsString()).trim(),
      'stream CORRELIA_EVENTS',
      'JetStream',
      'managed stream setup',
    );
  }

  void _checkBroker() {
    _cancel.check();
    if (!_brokerOwner!.ownsListener(_nats.port)) {
      throw StateError('JetStream no longer owns its private listener');
    }
  }

  Future<String> _activeSnapshot(int revision) async {
    final time = EventTimestamp.parse(DateTime.now().toUtc().toIso8601String());
    final input = CanonicalEvent.create(
      source: SourceContext(
        sourceInstance: DemoSource.generic.id,
        sourceKind: DemoSource.generic.kind,
      ),
      kind: EventKind.alert,
      status: EventStatus.firing,
      severity: EventSeverity.info,
      summary: 'Config probe',
      identityFields: {'probe': IdentityComponent.fromText('configuration')},
      observationKey: ObservationKey.native('configuration-probe'),
      observedAt: time,
      processedAt: time,
      raw: EventRawReference(
        ref: 'raw:${time.toRfc3339()}/00000000-0000-4000-8000-000000000001',
        sha256: '0' * 64,
        size: 0,
      ),
      pipeline: EventPipeline(version: 'configuration-probe'),
    );
    final probe = await _ready.rpc.ruleSimulator.simulate(
      eventJson: utf8.decode(CloudEvent(event: input).toJsonBytes()),
    );
    requireDemo(
      probe.error?.code,
      null,
      'revision $revision',
      'simulator probe',
    );
    requireDemo(
      probe.snapshotRevision,
      revision,
      'revision $revision',
      'revision',
    );
    requireDemo(
      probe.ruleSource == 'active' && probe.snapshotId != null,
      true,
      'revision $revision',
      'active pin',
    );
    return probe.snapshotId!;
  }

  Future<void> _admit(DemoObservation observation, int expected) async {
    _cancel.check();
    final result = await inputs.post(_ready, observation);
    requireDemo(result.status, expected, observation.name, 'admission status');
    if (expected == 503) {
      requireDemo(
        (result.retryAfter ?? 0) > 0,
        true,
        observation.name,
        'positive Retry-After',
      );
    }
  }

  Future<List<QueueFailure>> _failures(QueueFailureFilter filter) =>
      listDemoFailures(_queue, filter);

  Future<QueueFailure> _onlyFailure(
    QueueFailureFilter filter,
    String errorClass,
    String scenario,
  ) => _poll(scenario, () async {
    final rows = await _failures(filter);
    if (rows.isEmpty) return null;
    requireDemo(rows.length, 1, scenario, 'failure count');
    requireDemo(rows.single.errorClass, errorClass, scenario, 'error class');
    requireDemo(rows.single.scopeId, filter.scopeId, scenario, 'scope');
    return rows.single;
  });

  Future<void> _drained() async {
    await _poll<bool>('committed ingest and broker output', () async {
      _fixture.checkRequests();
      final status = await _queue.status();
      final broker = demoOutputLane(status, demoNatsOutput);
      return status.pendingRows == 0 &&
              broker.usedRows == 0 &&
              broker.usedBytes == 0
          ? true
          : null;
    });
  }

  Future<List<RetainedDemoEvent>> _retained() async {
    final command = await _command('consume-${++_consumeNumber}', _natsdev, [
      'consume',
      '--url',
      '$_nats',
      '--tls-ca',
      _natsCA.path,
      '--with-sequence',
    ]);
    final result = <RetainedDemoEvent>[];
    await for (final line
        in command.stdoutFile
            .openRead()
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      if (result.length == 8) {
        throw const DemoEvidenceError(
          'JetStream',
          'retained row count',
          'at most 8',
          'more than 8',
        );
      }
      result.add(RetainedDemoEvent.parse(line));
    }
    return result;
  }

  Future<void> _verifySimulator(
    DemoObservation example,
    CanonicalEvent event,
    String active,
    String stored,
  ) async {
    final command = await _runChild(
      'simulate-${example.source.name}',
      () => _ready.launchSimulator('simulate-${example.source.name}', [
        '--json',
        '--event-id',
        event.eventId,
        '--observed-at',
        event.observedAt.toRfc3339(),
      ]),
    );
    final result = parseDemoSimulation(
      '${example.name} simulator',
      await command.stdoutFile.readAsString(),
    );
    verifyDemoSimulation(
      example,
      result,
      active,
      stored,
    );
  }

  Future<void> _checkLive(List<DemoObservation> expected) async {
    final snapshot = await _ready.rpc.alertConsole.snapshot();
    requireDemo(snapshot.omittedCount, 0, 'console', 'omissions');
    requireDemo(
      snapshot.alerts.length,
      expected.length,
      'console',
      'firing rows',
    );
    if (expected.isEmpty) return;
    final identities = await consoleFingerprints(_run, _ready);
    final bySource = {
      for (final observation in expected) observation.source.id: observation,
    };
    for (final row in snapshot.alerts) {
      final observation = bySource.remove(row.sourceInstance);
      requireDemo(
        observation != null,
        true,
        'console',
        'unique expected source',
      );
      final expectedView = expectedDemoProjection(observation!);
      final stored = identities[row.id];
      requireDemo(
        stored ==
            (fingerprint: observation.source.fingerprint, version: row.version),
        true,
        observation.name,
        'live fingerprint and version',
      );
      requireDemo(row.status, 'firing', observation.name, 'live status');
      requireDemo(
        row.summary == expectedView.summary,
        true,
        observation.name,
        'live summary',
      );
      requireDemo(
        row.severity,
        observation.source == DemoSource.icinga2 ? 'critical' : 'warning',
        observation.name,
        'live severity',
      );
    }
  }

  void _table(List<DemoObservation> observations) {
    for (final observation in observations) {
      final expected = expectedDemoProjection(observation);
      stdout.writeln(
        '${observation.source.name.padRight(12)} ${observation.status.padRight(8)} ${expected.severity.padRight(9)} ${expected.summary}',
      );
    }
  }

  Future<T> _poll<T>(String scenario, Future<T?> Function() check) =>
      waitDemoEvidence(
        scenario,
        check,
        limit: _left(scenario) ?? _stageLimit,
        checkCancelled: _cancel.check,
      );

  Future<DemoChild> _command(
    String name,
    String executable,
    List<String> args, {
    DemoLaunchMode mode = DemoLaunchMode.guard,
    Directory? directory,
    Duration limit = _stageLimit,
  }) => _runChild(
    name,
    () =>
        _run.launch(name, mode, executable, args, workingDirectory: directory),
    limit: limit,
  );

  Future<DemoChild> _runChild(
    String name,
    Future<DemoChild> Function() spawn, {
    Duration limit = _stageLimit,
  }) async {
    _cancel.check();
    limit = _left(name) ?? limit;
    final clock = Stopwatch()..start();
    final child = await spawn();
    _cancel.active = child;
    try {
      if (_cancel.requested) await child.closeInput();
      final status = await child.exited.timeout(limit - clock.elapsed);
      _cancel.check();
      if (status != 0 && name.startsWith('build-')) {
        final diagnostic = await _buildDiagnostic(child);
        throw StateError(
          '$name exited $status${diagnostic.isEmpty ? '' : ':\n$diagnostic'}',
        );
      }
      requireDemo(status, 0, name, 'command exit');
      return child;
    } on TimeoutException {
      await child.stop(grace: const Duration(seconds: 5));
      throw DemoEvidenceError(name, 'deadline', 'command completed', 'expired');
    } finally {
      _cancel.active = null;
    }
  }

  Future<void> cleanUp(
    Future<void> Function(String, FutureOr<void> Function()) stop,
  ) async {
    if (_cancel.active case final child?) {
      await stop('current command', child.stop);
    }
    if (_session case final session?) {
      await stop('Serverpod', () async {
        await beforeServerStopForTest?.call(session.child);
        await _stopServer();
      });
    }
    await stop('the mailbox', _closeMail);
    if (_fixtures case final fixtures?) {
      await stop('loopback fixtures', fixtures.close);
    }
    if (_broker case final broker?) {
      await stop('JetStream', () async {
        await beforeBrokerStopForTest?.call(broker);
        final ready = _brokerOwner != null && _cancel.failure == null;
        _stoppingBroker = true;
        try {
          if (ready) await broker.requestIntentionalStop();
        } finally {
          requireDemo(await broker.stop(), 0, 'JetStream', 'clean exit');
        }
        if (ready) {
          final proof = jsonDecode(
            await _run.receipt(_brokerName).readAsString(),
          );
          final proved = switch (proof) {
            {'attempt': final String token, 'intentional': true} =>
              token == _run.attemptToken(_brokerName),
            _ => false,
          };
          requireDemo(proved, true, 'JetStream', 'intentional stop receipt');
        }
      });
    }
  }
}

String _goDuration(Duration limit) => '${limit.inMicroseconds}us';

String _quote(String value) => "'${value.replaceAll("'", "'\"'\"'")}'";

Future<String> _buildDiagnostic(DemoChild child) async {
  for (final log in [child.stderrFile, child.stdoutFile]) {
    final handle = await log.open();
    try {
      final end = await handle.length();
      if (end == 0) continue;
      final length = end > 4096 ? 4096 : end;
      await handle.setPosition(end - length);
      return utf8
          .decode(await handle.read(length), allowMalformed: true)
          .trim();
    } finally {
      await handle.close();
    }
  }
  return '';
}
