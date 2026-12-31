import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../../test/support/demo_checkout.dart';
import '../inputs.dart';
import '../observations.dart';
import '../operator.dart';
import '../private_server.dart';
import '../run_directory.dart';

void main() {
  test('Late prompt and verification advance the viewer', () async {
    final process = _FakeDemo();
    await _skipping(const Duration(minutes: 8), () async {
      final demo = _ViewerDemo(_Watch(), process);
      final prompt = demo.prompt();
      await pumpEventQueue();
      process.warn('Kept earlier demo old: busy');
      process.say(
        'Console: http://localhost:1/\n'
        'Read the latest code in /run/code. Choose Alerts.\n'
        'Confirm the alerts, then press Enter to send recoveries.',
      );
      expect(await prompt, ('http://localhost:1/', '/run/code'));
      final verified = demo.recover();
      expect(await process.typed.stream.first, utf8.encode('\n'));
      await pumpEventQueue();
      process.say('Verified all eight delivered observations.');
      await verified;
      final stopped = demo.interrupt();
      process.end(0);
      expect(await stopped, 0);
      await demo.interrupt();
    });
    expect(process.signals, [ProcessSignal.sigint]);
  });

  test('Guard names missing observation and shows both open pipes', () async {
    final process = _FakeDemo()
      ..say('Console: http://localhost:1/')
      ..warn('Kept earlier demo old: busy');
    await _skipping(
      const Duration(minutes: 25),
      () => _expectFailure(_ViewerDemo(_Watch(), process).prompt(), [
        'No observation in',
        'Waiting for: the path of the sign-in code',
        'Console: http://localhost:1/',
        'Kept earlier demo old: busy',
      ]),
    );
  });

  test('Error or unexpected exit ends the active step', () async {
    for (final (end, reason) in [
      ((_FakeDemo demo) => demo.warn('Demo failed: inbox'), 'failed: inbox'),
      ((_FakeDemo demo) => demo.exit.complete(0), 'The demo exited with 0'),
      ((_FakeDemo demo) => demo.exit.complete(3), 'The demo exited with 3'),
    ]) {
      final watch = _Watch();
      final process = _FakeDemo();
      _ViewerDemo(watch, process);
      final held = watch.step('the row X', () => Completer<void>().future);
      end(process);
      await _expectFailure(held, [reason, 'Waiting for: the row X']);
    }
    // An error during the requested stop outweighs the clean exit after it.
    final watch = _Watch();
    final process = _FakeDemo()
      ..warn('Could not stop JetStream: stuck')
      ..end(0);
    final demo = _ViewerDemo(watch, process);
    await _expectFailure(watch.step('a clean exit', demo.interrupt), [
      'Could not stop JetStream: stuck',
    ]);
  });

  test('Ignored interrupt ends in one forced stop after two minutes', () async {
    final process = _FakeDemo();
    await _skipping(const Duration(minutes: 2), () {
      final watch = _Watch();
      final demo = _ViewerDemo(watch, process);
      return _expectFailure(watch.step('a clean exit', demo.interrupt), [
        'The demo did not stop',
        'Waiting for: a clean exit',
      ]);
    });
    expect(process.signals, [ProcessSignal.sigint, ProcessSignal.sigkill]);
  });

  test(
    'Real Flutter app uses localhost after an API retry and clears a live alert',
    () async {
      final watch = _Watch();
      final checkout = await watch.step('the checkout', demoCheckout);
      // `dart run` builds the native hashing library that sign-in needs.
      final help = Process.run(
        Platform.resolvedExecutable,
        ['run', '--verbosity=error', 'tool/simulate.dart', '--help'],
        workingDirectory: checkout.path,
      );
      final built = await watch.step('the simulator help', () => help);
      expect(built.exitCode, 0, reason: '${built.stderr}');
      final helper = File(p.join(checkout.path, 'tool', 'demo', 'demo_os.py'));
      final run = await DemoRun.reserve(checkout, helper: helper);
      expect(
        run.directory.path,
        p.join(checkout.path, '.serverpod', 'demo', run.id),
      );
      expect(
        run.lockFile.path,
        p.join(checkout.path, '.serverpod', 'demo-locks', '${run.id}.lock'),
      );
      expect(run.lockFile.existsSync(), isTrue);
      addTearDown(run.release);
      final bundle = Directory(p.join(run.directory.path, 'console'));
      final build = await run.launch(
        'flutter',
        DemoLaunchMode.guard,
        'flutter',
        [
          'build',
          'web',
          '--base-href',
          '/',
          '--output',
          bundle.path,
          '--dart-define=SERVER_URL=',
          '--no-web-resources-cdn',
        ],
        workingDirectory: Directory(
          p.join(checkout.parent.path, 'correlia_flutter'),
        ),
      );
      addTearDown(build.stop);
      expect(
        await watch.step('the console build', () => build.exited),
        0,
        reason: build.stderrFile.readAsStringSync(),
      );
      expect(
        File(
          p.join(bundle.path, 'assets', 'assets', 'config.json'),
        ).existsSync(),
        isTrue,
      );
      final inputs = DemoInputs(run.directory);
      await inputs.prepare();
      final config = File(p.join(run.directory.path, 'fixture.yaml'))
        ..writeAsStringSync(jsonEncode(_config));
      final server = DemoServer(run, checkout);
      final codes = File(p.join(run.directory.path, 'viewer-code'));
      final mail = await DemoMailbox.start(viewerCode: codes);
      addTearDown(mail.close);
      Future<DemoServerSession> start(
        String phase, {
        Future<DemoPorts> Function()? select,
      }) => watch.step('the $phase server to be ready', () {
        final starting = server.startReady(
          phase,
          ProcessRole.all,
          consoleDirectory: bundle,
          checkMode: true,
          ingestConfig: config,
          secretKey: inputs.encryptionKey,
          secretImport: inputs.importer,
          mailPort: mail.port,
          // This browser test lives outside test/ so the default tiers stay browser-free.
          // ignore: invalid_use_of_visible_for_testing_member
          pickPortsForTest: select,
          stopRequested: () => watch.failed,
          startupLimit: watch.left,
          httpLimit: watch.left,
        );
        // A start that outlives the first failure is stopped before the run ends.
        addTearDown(
          () => starting.then(
            (session) => session.stop(),
            onError: (Object error) => printOnFailure('$error'),
          ),
        );
        return starting;
      });
      var selecting = true;
      final initial = await _skipping(
        const Duration(minutes: 1),
        held: () => selecting,
        () => start(
          'first',
          select: () async {
            // The old limit passes here. All later timers are real.
            await pumpEventQueue();
            selecting = false;
            return (
              api: await _port(),
              web: await _port(),
              insights: await _port(),
            );
          },
        ),
      );
      final planStop = watch.exits('The first server', initial.child.exited);
      final operator = await watch.step(
        'the admin sign-in',
        () => DemoOperator.signIn(initial, mail, limit: watch.left),
      );

      final chromium = await _Chrome.open(watch, run);
      final web = Uri.http('localhost:${initial.web.port}', '/alerts');
      await chromium.send('Page.navigate', {'url': '$web'});
      await chromium.signIn(codes);
      await watch.until(
        'the first alert snapshot',
        () async => chromium.snapshotResponses.isNotEmpty,
      );
      expect(
        chromium.snapshotResponses.first,
        'http://localhost:${initial.api.port}',
      );
      // Leave the old page before its live feed can reconnect to the thief.
      // The same Chrome tab and profile keep the normal HTTP cache.
      await chromium.send('Page.navigate', {'url': 'about:blank'});
      planStop();
      expect(await watch.step('the first server to stop', initial.stop), 0);
      final thief = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        initial.api.port,
      );
      final foreign = <Uri>[];
      thief.listen((request) async {
        foreign.add(request.uri);
        request.response.statusCode = HttpStatus.serviceUnavailable;
        await request.response.close();
      });
      addTearDown(() => thief.close(force: true));
      var attempt = 0;
      final current = await start(
        'retry',
        select: () async => (
          api: ++attempt == 1 ? thief.port : await _port(),
          web: initial.web.port,
          insights: await _port(),
        ),
      );
      watch.exits('The retried server', current.child.exited);
      current.rpc.authKeyProvider = operator;
      expect(current.web, initial.web);
      expect(current.api.port, isNot(thief.port));
      expect(
        File(
          p.join(run.directory.path, 'attempts', 'retry-a1.verified'),
        ).existsSync(),
        isTrue,
      );
      watch.pending = 'the accepted alert';
      final started = DateTime.now().toUtc();
      expect(
        (await inputs.post(
          current,
          DemoObservation(DemoSource.generic, started),
        )).status,
        202,
      );
      await watch.until(
        'the stored alert',
        () async =>
            (await current.rpc.alertConsole.snapshot())
                .alerts
                .singleOrNull
                ?.summary ==
            'Demo certificate expiry',
      );

      await chromium.send('Page.navigate', {'url': '$web'});
      await chromium.send('Page.bringToFront');
      await watch.until(
        'a snapshot from the new API',
        () async => chromium.snapshotResponses.contains(
          'http://localhost:${current.api.port}',
        ),
      );
      await chromium.shows('Demo certificate expiry');
      final wakeUps = Uri(
        scheme: 'ws',
        host: 'localhost',
        port: current.api.port,
        path: '/v1/websocket',
      );
      await watch.until(
        'the live WebSocket',
        () async => chromium.upgradedSockets.contains(wakeUps),
      );
      final navigations = chromium.mainNavigations;
      final wakes = chromium.wakeUpFrames;
      watch.pending = 'the accepted recovery';
      expect(
        (await inputs.post(
          current,
          DemoObservation(
            DemoSource.generic,
            started,
            ended: started.add(const Duration(microseconds: 1)),
          ),
        )).status,
        202,
      );
      await watch.until(
        'the live recovery',
        () async =>
            chromium.wakeUpFrames > wakes &&
            await chromium.rendered('No firing alerts'),
      );
      await chromium.shows('Live', exact: true);
      watch.pending = 'the screen without "Development only"';
      expect(await chromium.rendered('Development only', exact: true), isFalse);
      expect(chromium.mainNavigations, navigations);
      expect(foreign, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 35)),
  );

  test('Zero viewer budget names build-nats and exits with 1', () async {
    final watch = _Watch();
    final checkout = await watch.step('the checkout', demoCheckout);
    final demo = await _startViewer(watch, checkout, 'viewer-expired');
    await _expectFailure(
      demo.printed('the storage server', 'Starting storage'),
      [],
    );
    expect(await demo.finished, 1);
    expect(
      demo.errors,
      contains(
        'Demo failed: build-nats: '
        'deadline expected command completed, got expired',
      ),
    );
  }, timeout: const Timeout(Duration(minutes: 35)));

  test('signed viewer sees the four rows clear', () async {
    final watch = _Watch();
    final checkout = await watch.step('the checkout', demoCheckout);
    final demo = await _startViewer(watch, checkout, 'viewer');
    final (console, code) = await demo.prompt();
    final run = await DemoRun.reserve(
      checkout,
      helper: File(p.join(checkout.path, 'tool', 'demo', 'demo_os.py')),
    );
    addTearDown(run.release);
    final chromium = await _Chrome.open(watch, run);
    await chromium.send('Page.navigate', {'url': console});
    final codes = File(code);
    await chromium.signIn(codes);
    // A headless window is narrow, so the links are in the menu.
    await chromium.openMenu();
    await chromium.click('a[href="/alerts"]', 'Alerts');
    for (final row in [
      'Demo checkout latency',
      'Demo Ruler capacity',
      'demo-icinga!disk CRITICAL',
      'Demo certificate expiry',
    ]) {
      await chromium.shows(row);
    }
    final navigations = chromium.mainNavigations;

    await demo.recover();
    await chromium.shows('No firing alerts');
    expect(chromium.mainNavigations, navigations);
    expect(await watch.step('a clean demo exit', demo.interrupt), 0);
    expect(codes.existsSync(), isFalse);
  }, timeout: const Timeout(Duration(minutes: 35)));
}

Future<_ViewerDemo> _startViewer(
  _Watch watch,
  Directory checkout,
  String scenario,
) async {
  final process = await Process.start(Platform.resolvedExecutable, [
    'run',
    '--verbosity=error',
    p.join('test', 'support', 'enrichment_demo_driver.dart'),
    scenario,
  ], workingDirectory: checkout.path);
  final demo = _ViewerDemo(watch, process);
  addTearDown(demo.interrupt);
  return demo;
}

final _config = {
  'format_version': 2,
  'revision': 1,
  'sources': [
    {
      'id': DemoSource.generic.id,
      'kind': 'generic',
      'enabled': true,
      'credentials': [
        {'type': 'bearer', 'ref': 'generic'},
      ],
      'mapping': 'checks',
      'output_ids': <String>[],
    },
  ],
  'outputs': <Object?>[],
  'mappings': [
    {
      'name': 'checks',
      'mapping_format': 1,
      'identity': {'host': '/host', 'check': '/check'},
      'observation_id': '/id',
      'source_time': {'pointer': '/time', 'format': 'rfc3339'},
      'status': {
        'pointer': '/state',
        'values': {'PROBLEM': 'firing', 'OK': 'resolved'},
      },
      'severity': {'constant': 'warning'},
      'summary': {'copy': '/summary'},
      'labels': {
        'region': {'copy': '/region'},
      },
    },
  ],
};

/// Runs [body] as if [passed] were over for each shorter timer set while [held].
T _skipping<T>(
  Duration passed,
  T Function() body, {
  bool Function()? held,
}) => runZoned(
  body,
  zoneSpecification: ZoneSpecification(
    createTimer: (_, parent, zone, delay, callback) => parent.createTimer(
      zone,
      delay <= passed && held?.call() != false ? Duration.zero : delay,
      callback,
    ),
  ),
);

final class _FakeDemo implements Process {
  final out = StreamController<List<int>>();
  final err = StreamController<List<int>>();
  final typed = StreamController<List<int>>();
  final exit = Completer<int>();
  final signals = <ProcessSignal>[];

  void say(String text) => out.add(utf8.encode('$text\n'));
  void warn(String text) => err.add(utf8.encode('$text\n'));
  void end(int code) {
    unawaited(out.close());
    unawaited(err.close());
    exit.complete(code);
  }

  @override
  late final stdout = out.stream;
  @override
  late final stderr = err.stream;
  @override
  late final stdin = IOSink(typed);
  @override
  late final exitCode = exit.future;
  @override
  int get pid => 0;
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    signals.add(signal);
    return true;
  }
}

Future<void> _expectFailure(Future<void> run, List<String> parts) =>
    expectLater(
      run,
      throwsA(predicate((e) => stringContainsInOrder(parts).matches('$e', {}))),
    );

/// The observation a test waits for, and the first failure that ends the wait.
final class _Watch {
  _Watch() {
    final guard = Timer(_limit, () => fail('No observation in $_limit'));
    addTearDown(() {
      guard.cancel();
      printOnFailure(report);
    });
    _failure.future.ignore();
  }

  static const _limit = Duration(minutes: 25);
  final _clock = Stopwatch()..start();
  final _failure = Completer<Never>();
  final output = <String>[];
  var pending = 'the start';
  String Function()? browser;

  Duration get left => _limit - _clock.elapsed;
  bool get failed => _failure.isCompleted;
  Future<Never> get failure => _failure.future;
  String get report => [
    'Waiting for: $pending',
    ?browser?.call(),
    'Demo output so far:',
    ...output,
  ].join('\n');

  void fail(String reason) {
    if (!failed) _failure.completeError(TestFailure('$reason\n$report'));
  }

  /// Waits for [observation] or the first failure, whichever comes first.
  Future<T> step<T>(String observation, Future<T> Function() wait) {
    if (!failed) pending = observation;
    return Future.any([_failure.future, if (!failed) wait()]);
  }

  /// Polls until [observed] is true.
  Future<void> until(String observation, Future<bool> Function() observed) =>
      step(observation, () async {
        while (!await observed() && !failed) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      });

  /// Fails when [exit] completes. Call the result before a planned stop.
  void Function() exits(String name, Future<int> exit) {
    var planned = false;
    exit.then((code) => planned ? null : fail('$name exited with $code'));
    return () => planned = true;
  }
}

/// The interactive demo process, read from launch until both pipes close.
final class _ViewerDemo {
  _ViewerDemo(this._watch, this._process) {
    _planExit = _watch.exits('The demo', _process.exitCode);
    _drained = [
      _read(_process.stdout),
      _read(_process.stderr, errors),
    ].wait;
    _process.stdin.done.ignore();
  }

  final _Watch _watch;
  final Process _process;
  late final void Function() _planExit;
  late final Future<void> _drained;
  var _line = Completer<void>();
  late final _stopped = _stop();

  /// The lines of stderr alone.
  final errors = <String>[];

  /// The exit code, once both pipes are read to their end.
  Future<int> get finished => _drained.then((_) => _process.exitCode);

  Future<void> _read(Stream<List<int>> pipe, [List<String>? lines]) => pipe
      .handleError((Object error) => _watch.fail('Demo output: $error'))
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter())
      .forEach((line) {
        _watch.output.add(line);
        lines?.add(line);
        if (line.startsWith(RegExp('Demo failed:|Could not stop'))) {
          _watch.fail(line);
        }
        _line.complete();
        _line = Completer();
      });

  /// Waits for [text], which may be printed already.
  Future<Match> printed(String observation, Pattern text) =>
      _watch.step(observation, () async {
        while (true) {
          final match = _watch.output.expand(text.allMatches).firstOrNull;
          if (match != null) return match;
          await _line.future;
        }
      });

  /// The console URL and the path of the code, once the demo waits for Enter.
  Future<(String, String)> prompt() async {
    final console = await printed(
      'the console URL',
      RegExp(r'^Console: (.+)$'),
    );
    final code = await printed(
      'the path of the sign-in code',
      RegExp(r'Read the latest code in (.+)\. Choose Alerts\.$'),
    );
    await printed('the Enter prompt', 'press Enter to send recoveries.');
    return (console[1]!, code[1]!);
  }

  Future<void> recover() {
    final verified = printed(
      'the verified recoveries',
      'Verified all eight delivered observations.',
    );
    _process.stdin.writeln();
    return verified;
  }

  /// Sends Ctrl-C once. A demo that is still running two minutes later is killed.
  Future<int> interrupt() => _stopped;

  Future<int> _stop() {
    _planExit();
    _process.kill(ProcessSignal.sigint);
    return finished.timeout(
      const Duration(minutes: 2),
      onTimeout: () {
        _watch.fail('The demo did not stop within two minutes of Ctrl-C');
        _process.kill(ProcessSignal.sigkill);
        return _process.exitCode;
      },
    );
  }
}

Future<int> _port() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

typedef _Message = Map<String, Object?>;

final class _Chrome {
  _Chrome._(this._watch, this._socket) {
    _watch.browser = () => diagnostic;
    _socket.listen(
      _message,
      onError: (Object error) => _watch.fail('Chrome DevTools: $error'),
      onDone: () =>
          _closing ? null : _watch.fail('Chrome closed its DevTools socket'),
    );
  }

  static Future<_Chrome> open(_Watch watch, DemoRun run) async {
    final executable =
        Platform.environment['CHROME_EXECUTABLE'] ?? 'google-chrome';
    final profile = p.join(run.directory.path, 'chrome-profile');
    final process = await run.launch(
      'chrome',
      DemoLaunchMode.guard,
      executable,
      [
        '--headless=new',
        '--window-size=800,600',
        '--force-renderer-accessibility',
        '--remote-debugging-port=0',
        '--disable-background-networking',
        '--disable-default-apps',
        '--disable-extensions',
        '--no-first-run',
        '--user-data-dir=$profile',
        'about:blank',
      ],
    );
    addTearDown(process.stop);
    final planStop = watch.exits('Chrome', process.exited);
    final active = File(p.join(profile, 'DevToolsActivePort'));
    await watch.until(
      'the DevTools port',
      () async =>
          active.existsSync() && (await active.readAsLines()).length >= 2,
    );
    final port = int.parse((await active.readAsLines()).first);
    final socket = await watch.step('the DevTools page', () => _connect(port));
    final chrome = _Chrome._(watch, socket);
    addTearDown(() {
      planStop();
      return chrome.close();
    });
    await chrome.send('Network.enable');
    await chrome.send('Page.enable');
    await chrome.send('Accessibility.enable');
    await chrome.send('Runtime.enable');
    return chrome;
  }

  static Future<WebSocket> _connect(int port) async {
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    final String debugUrl;
    try {
      final response = await (await client.get(
        '127.0.0.1',
        port,
        '/json/list',
      )).close();
      final Object? targets = jsonDecode(
        await response.transform(utf8.decoder).join(),
      );
      final page = (targets as List<Object?>).whereType<_Message>().singleWhere(
        (target) => target['type'] == 'page',
      );
      debugUrl = page['webSocketDebuggerUrl']! as String;
    } finally {
      client.close(force: true);
    }
    return WebSocket.connect(debugUrl);
  }

  final _Watch _watch;
  final WebSocket _socket;
  final _pending = <int, Completer<_Message>>{};
  final _snapshots = <String>{};
  final _diagnostics = <String>{};
  final _webSockets = <String, Uri>{};
  final upgradedSockets = <Uri>{};
  int wakeUpFrames = 0;
  int mainNavigations = 0;
  final snapshotResponses = <String>[];
  int _next = 0;
  List<String> _accessibility = [];
  var _codeOnScreen = false;
  var _closing = false;

  /// Sends one command as a step of its own. The step never shows [params],
  /// which can hold the typed code.
  Future<_Message> send(String method, [_Message params = const {}]) =>
      _watch.step('Chrome to answer $method', () => _call(method, params));

  /// Sends one command as a part of the pending observation.
  Future<_Message> _call(String method, [_Message params = const {}]) async {
    if (_watch.failed) return _watch.failure;
    final id = ++_next;
    final response = _pending[id] = Completer<_Message>();
    _socket.add(jsonEncode({'id': id, 'method': method, 'params': params}));
    try {
      return await Future.any([_watch.failure, response.future]);
    } finally {
      _pending.remove(id);
    }
  }

  void _message(Object? raw) {
    if (raw is! String) return;
    final Object? value = jsonDecode(raw);
    switch (value) {
      case {'id': final int id, 'error': final Object error}:
        _pending[id]?.completeError(StateError('Chrome RPC error: $error'));
      case {'id': final int id, 'result': final _Message result}:
        _pending[id]?.complete(result);
      case {
            'method': 'Page.frameNavigated',
            'params': {'frame': final _Message frame},
          }
          when !frame.containsKey('parentId'):
        mainNavigations++;
      case {
        'method': 'Network.webSocketCreated',
        'params': {'requestId': final String id, 'url': final String url},
      }:
        final endpoint = Uri.parse(url);
        if (endpoint.path == '/v1/websocket') _webSockets[id] = endpoint;
      case {
        'method': 'Network.webSocketHandshakeResponseReceived',
        'params': {
          'requestId': final String id,
          'response': {'status': 101},
        },
      }:
        if (_webSockets[id] case final Uri endpoint) {
          upgradedSockets.add(endpoint);
        }
      case {
            'method': 'Network.webSocketFrameReceived',
            'params': {
              'requestId': final String id,
              'response': {'payloadData': final String body},
            },
          }
          when _webSockets.containsKey(id) && body.contains('FeedWakeUp'):
        wakeUpFrames++;
      case {
            'method': 'Network.requestWillBeSent',
            'params': {
              'requestId': final String id,
              'request': {'url': final String url, 'method': 'POST'},
            },
          }
          when Uri.parse(url).path == '/alertConsole/snapshot':
        _snapshots.add(id);
      case {
            'method': 'Network.responseReceived',
            'params': {
              'requestId': final String id,
              'response': {'url': final String url, 'status': 200},
            },
          }
          when _snapshots.remove(id):
        snapshotResponses.add(Uri.parse(url).origin);
      case {
            'method': 'Network.loadingFailed',
            'params': {
              'requestId': final String id,
              'errorText': final String error,
            },
          }
          when _snapshots.remove(id):
        _diagnostics.add('snapshot: $error');
      case {
        'method': 'Runtime.exceptionThrown',
        'params': {'exceptionDetails': {'text': final String text}},
      }:
        _diagnostics.add(text);
    }
  }

  Future<void> shows(String text, {bool exact = false}) =>
      _watch.until('"$text" on screen', () => rendered(text, exact: exact));

  Future<bool> rendered(String text, {bool exact = false}) async {
    // Click Flutter's existing accessibility control if it is still shown.
    await _call('Runtime.evaluate', {
      'expression': '''
        function enable(root) {
          const button = root.querySelector("flt-semantics-placeholder");
          if (button) { button.click(); return true; }
          return Array.from(root.querySelectorAll("*")).some(
            (element) => element.shadowRoot && enable(element.shadowRoot)
          );
        }
        enable(document);
      ''',
    });
    final tree = await _call('Accessibility.getFullAXTree');
    final nodes = tree['nodes']! as List<Object?>;
    _accessibility = [
      for (final node in nodes)
        if (node case {'ignored': false, 'name': {'value': final String value}})
          value,
    ];
    return _accessibility.any(
      (name) => exact ? name == text : name.contains(text),
    );
  }

  /// Signs the demo viewer in through the real form, with the code in [codes].
  Future<void> signIn(File codes) async {
    await fill('Email address', demoViewer);
    expect(snapshotResponses, isEmpty, reason: 'no list before sign-in');
    expect(codes.existsSync(), isFalse, reason: 'no earlier code to mistake');
    await click('[role=button]', 'Send me a code');
    await _find('input', 'Code');
    await _watch.until('the emailed code', () async => codes.existsSync());
    _codeOnScreen = true;
    await fill('Code', codes.readAsStringSync().trim());
    await click('[role=button]', 'Sign in');
    await openMenu();
    await shows('Signed in as $demoViewer');
    _codeOnScreen = false;
    await click('[role=button]', 'Close navigation');
  }

  /// Opens the navigation menu and waits until it has stopped moving.
  ///
  /// A visible menu label can still move. The full-width drawer's trailing edge
  /// must reach the window's edge before anything in the menu is measured.
  Future<void> openMenu() async {
    await click('[role=button]', 'Open navigation');
    await _watch.until('the navigation menu to open fully', () async {
      // Keeps the names in a failure report current.
      await rendered('Close navigation');
      return await _evaluate('''
        (() => {
          const box = ${_named('[role=button]', 'Close navigation')}
            ?.getBoundingClientRect();
          return !!box && box.width > 0 && box.height > 0 &&
            Math.round(box.right) === window.innerWidth;
        })()
      ''') ==
          true;
    });
  }

  /// Types [text] into the field with [label].
  Future<void> fill(String label, String text) async {
    await click('input', label);
    // Flutter handles the mouse on this element once it takes over editing.
    // Text before that is lost.
    await _watch.until(
      'the field "$label" to take text',
      () async =>
          await _evaluate('''
        (() => {
          const field = document.activeElement;
          return field?.getAttribute('aria-label') === ${jsonEncode(label)} &&
            !field.dispatchEvent(new MouseEvent('mouseup', {cancelable: true}));
        })()
      ''') ==
          true,
    );
    await send('Input.insertText', {'text': text});
  }

  /// Clicks the element that matches [selector] and whose name starts with
  /// [name].
  Future<void> click(String selector, String name) async {
    final (x, y) = await _find(selector, name);
    for (final type in ['mousePressed', 'mouseReleased']) {
      await send('Input.dispatchMouseEvent', {
        'type': type,
        'x': x,
        'y': y,
        'button': 'left',
        'clickCount': 1,
      });
    }
  }

  /// Waits for an element and returns its centre.
  Future<(num, num)> _find(String selector, String name) async {
    (num, num)? centre;
    await _watch.until('the element "$name"', () async {
      // Also turns on Flutter's accessibility tree.
      await rendered(name);
      final found = await _evaluate('''
        (() => {
          const named = ${_named(selector, name)};
          if (!named) return null;
          const box = named.getBoundingClientRect();
          return [box.x + box.width / 2, box.y + box.height / 2];
        })()
      ''');
      if (found case [final num x, final num y]) centre = (x, y);
      return centre != null;
    });
    return centre!;
  }

  /// The script for the first [selector] match whose name starts with [name].
  static String _named(String selector, String name) =>
      '''
    Array.from(
      document.querySelectorAll(${jsonEncode(selector)})
    ).find((element) => (
      element.getAttribute('aria-label') ?? element.textContent
    ).trim().startsWith(${jsonEncode(name)}))''';

  Future<Object?> _evaluate(String expression) async {
    final reply = await _call('Runtime.evaluate', {
      'expression': expression,
      'returnByValue': true,
    });
    return (reply['result']! as _Message)['value'];
  }

  String get diagnostic =>
      'snapshot origins: $snapshotResponses; browser errors: $_diagnostics; '
      'upgraded WebSockets: $upgradedSockets; wake-ups: $wakeUpFrames; '
      'accessible names: ${_codeOnScreen ? 'hidden with the code' : _accessibility}';

  Future<void> close() {
    _closing = true;
    return _socket.close();
  }
}
