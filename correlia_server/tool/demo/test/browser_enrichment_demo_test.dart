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
  test(
    'Real Flutter app uses localhost after an API retry and clears a live alert',
    () async {
      final checkout = await demoCheckout();
      // `dart run` builds the native hashing library that sign-in needs.
      final built = await Process.run(
        Platform.resolvedExecutable,
        ['run', '--verbosity=error', 'tool/simulate.dart', '--help'],
        workingDirectory: checkout.path,
      );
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
        await build.exited.timeout(const Duration(minutes: 5)),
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
      }) => server.startReady(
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
      );
      final initial = await start('first');
      addTearDown(initial.stop);
      final operator = await DemoOperator.signIn(
        initial,
        mail,
        limit: const Duration(minutes: 5),
      );

      final chromium = await _Chrome.open(run);
      addTearDown(chromium.close);
      final web = Uri.http('localhost:${initial.web.port}', '/');
      await chromium.send('Page.navigate', {'url': '$web'});
      await chromium.signIn(codes);
      await _until(
        () async => chromium.snapshotResponses.isNotEmpty,
        diagnostic: () => chromium.diagnostic,
      );
      expect(
        chromium.snapshotResponses.first,
        'http://localhost:${initial.api.port}',
      );
      // Leave the old page before its live feed can reconnect to the thief.
      // The same Chrome tab and profile keep the normal HTTP cache.
      await chromium.send('Page.navigate', {'url': 'about:blank'});
      expect(await initial.stop(), 0);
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
      addTearDown(current.stop);
      current.rpc.authKeyProvider = operator;
      expect(current.web, initial.web);
      expect(current.api.port, isNot(thief.port));
      expect(
        File(
          p.join(run.directory.path, 'attempts', 'retry-a1.verified'),
        ).existsSync(),
        isTrue,
      );
      final started = DateTime.now().toUtc();
      expect(
        (await inputs.post(
          current,
          DemoObservation(DemoSource.generic, started),
        )).status,
        202,
      );
      await _until(
        () async =>
            (await current.rpc.alertConsole.snapshot())
                .alerts
                .singleOrNull
                ?.summary ==
            'Demo certificate expiry',
      );

      await chromium.send('Page.navigate', {'url': '$web'});
      await chromium.send('Page.bringToFront');
      await _until(
        () async => chromium.snapshotResponses.contains(
          'http://localhost:${current.api.port}',
        ),
        diagnostic: () => chromium.diagnostic,
      );
      await _until(
        () => chromium.rendered('Demo certificate expiry'),
        diagnostic: () => chromium.diagnostic,
      );
      final wakeUps = Uri(
        scheme: 'ws',
        host: 'localhost',
        port: current.api.port,
        path: '/v1/websocket',
      );
      await _until(
        () async => chromium.upgradedSockets.contains(wakeUps),
        diagnostic: () => chromium.diagnostic,
      );
      final navigations = chromium.mainNavigations;
      final wakes = chromium.wakeUpFrames;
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
      await _until(
        () async =>
            chromium.wakeUpFrames > wakes &&
            await chromium.rendered('No firing alerts'),
        diagnostic: () => chromium.diagnostic,
      );
      await _until(
        () => chromium.rendered('Live', exact: true),
        diagnostic: () => chromium.diagnostic,
      );
      expect(await chromium.rendered('Development only', exact: true), isFalse);
      expect(chromium.mainNavigations, navigations);
      expect(foreign, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );

  test('signed viewer sees the four rows clear', () async {
    final checkout = await demoCheckout();
    final demo = await Process.start(Platform.resolvedExecutable, [
      'run',
      '--verbosity=error',
      p.join('tool', 'demo', 'enrichment_demo.dart'),
    ], workingDirectory: checkout.path);
    addTearDown(() async {
      demo.kill(ProcessSignal.sigint);
      await demo.exitCode;
    });
    final errors = demo.stderr.transform(utf8.decoder).join();
    final lines = demo.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .asBroadcastStream();
    Future<Match> printed(Pattern text) async {
      try {
        return await lines
            .expand(text.allMatches)
            .first
            .timeout(const Duration(minutes: 8));
      } on StateError {
        fail('The demo ended early: ${await errors}');
      }
    }

    final [console, code, _] = await Future.wait([
      printed(RegExp(r'^Console: (.+)$')),
      printed(RegExp(r'Read the latest code in (.+)\. Choose Alerts\.$')),
      printed('press Enter to send recoveries.'),
    ]);
    final run = await DemoRun.reserve(
      checkout,
      helper: File(p.join(checkout.path, 'tool', 'demo', 'demo_os.py')),
    );
    addTearDown(run.release);
    final chromium = await _Chrome.open(run);
    addTearDown(chromium.close);
    await chromium.send('Page.navigate', {'url': console[1]});
    final codes = File(code[1]!);
    await chromium.signIn(codes);
    await chromium.click('[role=button]', 'Alerts');
    for (final row in [
      'Demo checkout latency',
      'Demo Ruler capacity',
      'demo-icinga!disk CRITICAL',
      'Demo certificate expiry',
    ]) {
      await _until(
        () => chromium.rendered(row),
        diagnostic: () => chromium.diagnostic,
      );
    }
    final navigations = chromium.mainNavigations;

    final verified = printed('Verified all eight delivered observations.');
    demo.stdin.writeln();
    await verified;
    await _until(
      () => chromium.rendered('No firing alerts'),
      diagnostic: () => chromium.diagnostic,
    );
    expect(chromium.mainNavigations, navigations);
    demo.kill(ProcessSignal.sigint);
    expect(await demo.exitCode, 0, reason: await errors);
    expect(codes.existsSync(), isFalse);
  }, timeout: const Timeout(Duration(minutes: 12)));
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

Future<int> _port() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

Future<void> _until(
  Future<bool> Function() observed, {
  String Function()? diagnostic,
}) async {
  final clock = Stopwatch()..start();
  while (clock.elapsed < const Duration(seconds: 90)) {
    if (await observed()) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  fail(
    'Browser or server did not produce the expected observation: '
    '${diagnostic?.call() ?? 'no diagnostics'}',
  );
}

typedef _Message = Map<String, Object?>;

final class _Chrome {
  _Chrome._(this._process, this._socket) {
    _socket.listen(_message);
  }

  static Future<_Chrome> open(DemoRun run) async {
    final executable =
        Platform.environment['CHROME_EXECUTABLE'] ?? 'google-chrome';
    final profile = p.join(run.directory.path, 'chrome-profile');
    final process = await run.launch(
      'chrome',
      DemoLaunchMode.guard,
      executable,
      [
        '--headless=new',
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
    final active = File(p.join(profile, 'DevToolsActivePort'));
    await _until(
      () async =>
          active.existsSync() && (await active.readAsLines()).length >= 2,
    );
    final port = int.parse((await active.readAsLines()).first);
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
    final chrome = _Chrome._(process, await WebSocket.connect(debugUrl));
    await chrome.send('Network.enable');
    await chrome.send('Page.enable');
    await chrome.send('Accessibility.enable');
    await chrome.send('Runtime.enable');
    return chrome;
  }

  final DemoChild _process;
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

  Future<_Message> send(String method, [_Message params = const {}]) async {
    final id = ++_next;
    final response = _pending[id] = Completer<_Message>();
    _socket.add(jsonEncode({'id': id, 'method': method, 'params': params}));
    try {
      return await response.future.timeout(const Duration(seconds: 15));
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

  Future<bool> rendered(String text, {bool exact = false}) async {
    // Click Flutter's existing accessibility control if it is still shown.
    await send('Runtime.evaluate', {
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
    final tree = await send('Accessibility.getFullAXTree');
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
    await _until(() async => codes.existsSync(), diagnostic: () => diagnostic);
    await fill('Code', codes.readAsStringSync().trim());
    await click('[role=button]', 'Sign in');
    await _until(
      () => rendered('Signed in as $demoViewer'),
      diagnostic: () => diagnostic,
    );
  }

  /// Types [text] into the field with [label].
  Future<void> fill(String label, String text) async {
    await click('input', label);
    // Flutter handles the mouse on this element once it takes over editing.
    // Text before that is lost.
    await _until(
      () async =>
          await _evaluate('''
        (() => {
          const field = document.activeElement;
          return field?.getAttribute('aria-label') === ${jsonEncode(label)} &&
            !field.dispatchEvent(new MouseEvent('mouseup', {cancelable: true}));
        })()
      ''') ==
          true,
      diagnostic: () => diagnostic,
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
    await _until(() async {
      // Also turns on Flutter's accessibility tree.
      await rendered(name);
      final found = await _evaluate('''
        (() => {
          const named = Array.from(
            document.querySelectorAll(${jsonEncode(selector)})
          ).find((element) => (
            element.getAttribute('aria-label') ?? element.textContent
          ).trim().startsWith(${jsonEncode(name)}));
          if (!named) return null;
          const box = named.getBoundingClientRect();
          return [box.x + box.width / 2, box.y + box.height / 2];
        })()
      ''');
      if (found case [final num x, final num y]) centre = (x, y);
      return centre != null;
    }, diagnostic: () => diagnostic);
    return centre!;
  }

  Future<Object?> _evaluate(String expression) async {
    final reply = await send('Runtime.evaluate', {
      'expression': expression,
      'returnByValue': true,
    });
    return (reply['result']! as _Message)['value'];
  }

  String get diagnostic =>
      'snapshot origins: $snapshotResponses; browser errors: $_diagnostics; '
      'upgraded WebSockets: $upgradedSockets; wake-ups: $wakeUpFrames; '
      'accessible names: $_accessibility';

  Future<void> close() async {
    await _socket.close();
    await _process.stop();
  }
}
