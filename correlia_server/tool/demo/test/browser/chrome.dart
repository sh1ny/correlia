import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

typedef CdpMessage = Map<String, Object?>;

/// Script every page of the browser runs first. It gives the test switches
/// a real browser has no API for: storage that throws, storage events a tab
/// misses, and a page that looks hidden.
const _testSwitches = r'''
(() => {
  const flags = { readsThrow: false, writesThrow: false, dropStorageEvents: false, hidden: false, reads: 0, pops: 0 };
  Object.defineProperty(window, '__correliaTest', { value: flags });
  const proto = Storage.prototype;
  for (const name of ['getItem', 'key']) {
    const original = proto[name];
    proto[name] = function (...args) {
      flags.reads++;
      if (flags.readsThrow) throw new DOMException('blocked', 'SecurityError');
      return original.apply(this, args);
    };
  }
  window.addEventListener('popstate', () => { flags.pops++; }, true);
  const length = Object.getOwnPropertyDescriptor(proto, 'length');
  Object.defineProperty(proto, 'length', {
    get() {
      if (flags.readsThrow) throw new DOMException('blocked', 'SecurityError');
      return length.get.call(this);
    },
  });
  for (const name of ['setItem', 'removeItem']) {
    const original = proto[name];
    proto[name] = function (...args) {
      if (flags.writesThrow) throw new DOMException('full', 'QuotaExceededError');
      return original.apply(this, args);
    };
  }
  window.addEventListener('storage', (event) => {
    if (flags.dropStorageEvents) event.stopImmediatePropagation();
  }, true);
  Object.defineProperty(document, 'visibilityState', {
    get() { return flags.hidden ? 'hidden' : 'visible'; },
  });
  Object.defineProperty(document, 'hidden', { get() { return flags.hidden; } });
})();
''';

/// The processes other than this one that hold a file or working directory
/// under [folder], or name it on their command line, read from `/proc`.
List<int> processesUsing(Directory folder) {
  final root = folder.absolute.path;
  bool under(String path) => path == root || p.isWithin(root, path);
  final found = <int>[];
  for (final entry in Directory('/proc').listSync()) {
    final id = int.tryParse(p.basename(entry.path));
    if (id == null || id == pid) continue;
    try {
      final cmdline = File('/proc/$id/cmdline').readAsStringSync();
      final links = [
        Link('/proc/$id/cwd').targetSync(),
        for (final fd in Directory('/proc/$id/fd').listSync())
          if (fd is Link) fd.targetSync(),
      ];
      if (cmdline.contains(root) || links.any(under)) found.add(id);
    } on FileSystemException {
      // The process exited, or belongs to another user.
    }
  }
  return found;
}

/// One headless Chrome with its own profile, driven over the DevTools
/// protocol. Each tab is a target with its own flattened session.
final class Chrome {
  Chrome._(this._process, this._socket, this._directory) {
    _socket.listen(_message, onDone: () => _closed = true);
  }

  /// Starts Chrome with a fresh profile under [directory].
  static Future<Chrome> open(Directory directory) async {
    final executable =
        Platform.environment['CHROME_EXECUTABLE'] ?? 'google-chrome';
    final profile = p.join(directory.path, 'chrome-profile');
    final process = await Process.start(executable, [
      '--headless=new',
      '--force-renderer-accessibility',
      '--remote-debugging-port=0',
      '--disable-background-networking',
      '--disable-default-apps',
      '--disable-extensions',
      '--disable-background-timer-throttling',
      '--disable-renderer-backgrounding',
      '--disable-backgrounding-occluded-windows',
      '--no-first-run',
      '--user-data-dir=$profile',
      'about:blank',
    ]);
    final output = File(p.join(directory.path, 'chrome.log')).openWrite();
    unawaited(process.stdout.pipe(output).catchError((_) {}));
    unawaited(process.stderr.drain<void>().catchError((_) {}));
    final active = File(p.join(profile, 'DevToolsActivePort'));
    final clock = Stopwatch()..start();
    while (!active.existsSync() || (await active.readAsLines()).length < 2) {
      if (clock.elapsed > const Duration(seconds: 30)) {
        process.kill();
        throw StateError('Chrome did not start');
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    final lines = await active.readAsLines();
    final socket = await WebSocket.connect(
      'ws://127.0.0.1:${lines[0]}${lines[1]}',
    );
    final chrome = Chrome._(process, socket, directory);
    await chrome._send('Target.setDiscoverTargets', {'discover': true});
    return chrome;
  }

  final Process _process;
  final WebSocket _socket;
  final Directory _directory;

  /// The process ID of the browser process itself.
  int get browserPid => _process.pid;
  final _pending = <int, Completer<CdpMessage>>{};
  final _tabs = <String, ChromeTab>{};
  var _next = 0;
  var _closed = false;

  Future<CdpMessage> _send(
    String method, [
    CdpMessage params = const {},
    String? session,
  ]) async {
    if (_closed) throw StateError('Chrome is closed');
    final id = ++_next;
    final reply = _pending[id] = Completer<CdpMessage>();
    _socket.add(
      jsonEncode({
        'id': id,
        'method': method,
        'params': params,
        'sessionId': ?session,
      }),
    );
    try {
      return await reply.future.timeout(const Duration(seconds: 30));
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
      case {'id': final int id, 'result': final CdpMessage result}:
        _pending[id]?.complete(result);
      case {
        'sessionId': final String session,
        'method': final String method,
        'params': final CdpMessage params,
      }:
        _tabs[session]?._event(method, params);
    }
  }

  /// Opens a new tab at [url] with the test switches installed.
  Future<ChromeTab> tab([String url = 'about:blank']) async {
    // Each tab gets its own window, so every tab stays visible and keeps
    // drawing frames, as tabs side by side on a screen do.
    final created = await _send('Target.createTarget', {
      'url': 'about:blank',
      'newWindow': true,
    });
    final target = created['targetId']! as String;
    final attached = await _send('Target.attachToTarget', {
      'targetId': target,
      'flatten': true,
    });
    final session = attached['sessionId']! as String;
    final tab = ChromeTab._(this, target, session);
    _tabs[session] = tab;
    await tab.send('Network.enable');
    await tab.send('Page.enable');
    await tab.send('Runtime.enable');
    await tab.send('Accessibility.enable');
    await tab.send('DOM.enable');
    // Every tab has its own window, and only one window has the system's
    // focus; without this, the other tabs report no focused element.
    await tab.send('Emulation.setFocusEmulationEnabled', {'enabled': true});
    await tab.send('Page.addScriptToEvaluateOnNewDocument', {
      'source': _testSwitches,
    });
    if (url != 'about:blank') await tab.open(url);
    return tab;
  }

  /// Sets a cookie in the profile, as a sign-in reply would.
  Future<void> setCookie(
    String name,
    String value, {
    String host = 'localhost',
  }) => _send('Storage.setCookies', {
    'cookies': [
      {
        'name': name,
        'value': value,
        // A URL rather than a domain makes a host-only cookie, as the
        // server's own Set-Cookie does.
        'url': 'http://$host/',
        'path': '/',
        'httpOnly': true,
        'sameSite': 'Strict',
      },
    ],
  });

  /// Every cookie in the profile.
  Future<List<CdpMessage>> cookies() async {
    final reply = await _send('Storage.getCookies');
    return [...(reply['cookies']! as List<Object?>).cast<CdpMessage>()];
  }

  Future<void> close() async {
    if (!_closed) {
      try {
        await _send('Browser.close').timeout(const Duration(seconds: 5));
      } on Object {
        // Killed below.
      }
    }
    await _socket.close();
    _process.kill();
    await _process.exitCode.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        _process.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
    // Chrome's helper processes can outlive the browser process and still
    // write to the profile. Wait until none uses the folder, so the caller
    // can delete it; a helper still there after a while is killed.
    final clock = Stopwatch()..start();
    var killed = false;
    for (
      var helpers = processesUsing(_directory);
      helpers.isNotEmpty;
      helpers = processesUsing(_directory)
    ) {
      if (!killed && clock.elapsed > const Duration(seconds: 10)) {
        for (final helper in helpers) {
          Process.killPid(helper, ProcessSignal.sigkill);
        }
        killed = true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }
}

/// One request the tab sent, from the browser's own network record.
final class TabRequest {
  TabRequest(this.id, this.method, this.url, this.headers, this.body);
  final String id;
  final String method;
  final Uri url;
  final Map<String, String> headers;
  final String? body;

  /// Headers as sent on the wire, cookies included, once Chrome reports
  /// them.
  Map<String, String> sentHeaders = {};
  int? status;
  Map<String, String> responseHeaders = {};
  String? failure;

  /// Whether Chrome received the whole response.
  bool finished = false;

  String get endpoint =>
      url.pathSegments.where((s) => s.isNotEmpty).firstOrNull ?? '';

  @override
  String toString() => '$method ${url.path} -> ${status ?? failure}';
}

/// One WebSocket connection a tab opened, with its frames.
final class TabSocket {
  TabSocket(this.id, this.url);
  final String id;
  final Uri url;
  var closed = false;

  /// Frames in order: `true` for frames the page sent.
  final frames = <(bool, String)>[];

  /// The decoded Serverpod messages of [frames] with [type], such as
  /// `omsr` (an open stream answer) or `msse` (a stream exception).
  List<Map<String, Object?>> messages(String type, {bool? sent}) => [
    for (final (out, payload) in frames)
      if (sent == null || sent == out)
        if (_decode(payload) case {'type': final String t} && final m
            when t == type)
          m,
  ];

  static Map<String, Object?>? _decode(String payload) {
    try {
      return switch (jsonDecode(payload)) {
        final Map<String, Object?> map => map,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  /// Open-stream answers by endpoint method, each `success` or another
  /// response type.
  List<String> get openAnswers => [
    for (final m in messages('omsr', sent: false))
      if (m['data'] case {'res': final String res}) res,
  ];
}

/// One tab of the browser.
final class ChromeTab {
  ChromeTab._(this._chrome, this.target, this._session);

  final Chrome _chrome;
  final String target;
  final String _session;
  final requests = <TabRequest>[];
  final _byId = <String, TabRequest>{};
  final errors = <String>[];
  final console = <String>[];
  final sockets = <TabSocket>[];
  final _socketsById = <String, TabSocket>{};
  var closed = false;

  /// Fulfils matching requests itself, before they leave the browser.
  final _fulfil = <bool Function(Uri url), String Function(Uri url)>{};

  /// The API address [pointApiAt] gives config fetches.
  String? _apiUrl;

  /// How many of the next config fetches [pointApiAt] answers are held
  /// instead, unanswered, until [answerHeldConfig].
  int holdConfigFetches = 0;

  /// The interception ids of the held config fetches, in order.
  final heldConfigFetches = <String>[];

  /// Answers the held config fetch [id] late, naming [apiUrl]; a fetch the
  /// page has given up is gone, which is not an error.
  Future<void> answerHeldConfig(String id, String apiUrl) async {
    try {
      await send('Fetch.fulfillRequest', {
        'requestId': id,
        'responseCode': 200,
        'responseHeaders': [
          {'name': 'content-type', 'value': 'application/json'},
          {'name': 'cache-control', 'value': 'no-store'},
        ],
        'body': base64.encode(utf8.encode(jsonEncode({'apiUrl': apiUrl}))),
      });
    } on StateError catch (error) {
      if (!'$error'.contains('Invalid InterceptionId')) rethrow;
    }
  }

  /// How many more requests [holdRequests] pauses, and which.
  int _holdCount = 0;
  bool Function(String method, Uri url) _holdMatches = (_, _) => false;
  final _held = <({String interception, String? network})>[];

  /// The requests [holdRequests] paused, as the tab reported them, in the
  /// order they were paused. A paused request the tab has not reported yet
  /// is left out.
  List<TabRequest> get held => [
    for (final (interception: _, :network) in _held) ?_byId[network],
  ];

  /// How many requests [holdRequests] has paused.
  int get heldCount => _held.length;

  /// Pauses the next [count] requests of this tab that [matches] accepts,
  /// before they leave the browser, until [releaseHeld]. Other tabs'
  /// requests pass.
  Future<void> holdRequests(
    bool Function(String method, Uri url) matches, {
    int count = 1,
  }) async {
    _holdMatches = matches;
    _holdCount = count;
    await send('Fetch.enable', {
      'handleAuthRequests': _login != null,
      'patterns': [
        {'urlPattern': '*', 'requestStage': 'Request'},
      ],
    });
  }

  /// Sends the requests [holdRequests] paused on, in order.
  Future<void> releaseHeld() async {
    for (final (:interception, network: _) in _held) {
      try {
        await send('Fetch.continueRequest', {'requestId': interception});
      } on StateError catch (error) {
        // A request the page gave up while paused is gone.
        final gone = ['Invalid InterceptionId', 'Not attached'];
        if (!gone.any('$error'.contains)) rethrow;
      }
    }
  }

  /// The user name and password [answerAuth] gives to HTTP authentication
  /// challenges; with none, a challenge is cancelled.
  (String, String)? _login;
  final _sentEarly = <String, Map<String, String>>{};

  Future<CdpMessage> send(String method, [CdpMessage params = const {}]) =>
      _chrome._send(method, params, _session);

  void _event(String method, CdpMessage params) {
    switch ((method, params)) {
      case (
        'Network.requestWillBeSent',
        {
          'requestId': final String id,
          'request':
              {
                'url': final String url,
                'method': final String verb,
                'headers': final CdpMessage headers,
              } &&
              final CdpMessage request,
        },
      ):
        final entry = TabRequest(
          id,
          verb,
          Uri.parse(url),
          {
            for (final MapEntry(:key, :value) in headers.entries)
              key.toLowerCase(): '$value',
          },
          request['postData'] as String?,
        );
        requests.add(entry);
        _byId[id] = entry;
        if (_sentEarly.remove(id) case final sent?) entry.sentHeaders = sent;
      case (
        'Network.requestWillBeSentExtraInfo',
        {'requestId': final String id, 'headers': final CdpMessage headers},
      ):
        final sent = {
          for (final MapEntry(:key, :value) in headers.entries)
            key.toLowerCase(): '$value',
        };
        // Chrome may report the sent headers before the request itself.
        switch (_byId[id]) {
          case final request?:
            request.sentHeaders = sent;
          case null:
            _sentEarly[id] = sent;
        }
      case (
        'Network.responseReceived',
        {
          'requestId': final String id,
          'response': {
            'status': final int status,
            'headers': final CdpMessage headers,
          },
        },
      ):
        _byId[id]
          ?..status = status
          ..responseHeaders = {
            for (final MapEntry(:key, :value) in headers.entries)
              key.toLowerCase(): '$value',
          };
      case (
        'Network.loadingFailed',
        {'requestId': final String id, 'errorText': final String text},
      ):
        _byId[id]?.failure = text;
      case ('Network.loadingFinished', {'requestId': final String id}):
        _byId[id]?.finished = true;
      case (
        'Network.webSocketCreated',
        {'requestId': final String id, 'url': final String url},
      ):
        final socket = TabSocket(id, Uri.parse(url));
        sockets.add(socket);
        _socketsById[id] = socket;
      case ('Network.webSocketClosed', {'requestId': final String id}):
        _socketsById[id]?.closed = true;
      // A new document in the main frame ends the old one's connections;
      // Chrome reports no close for them.
      case ('Page.frameNavigated', {'frame': final CdpMessage frame})
          when frame['parentId'] == null:
        for (final socket in sockets) {
          socket.closed = true;
        }
      case (
        'Network.webSocketFrameSent',
        {
          'requestId': final String id,
          'response': {'payloadData': final String data},
        },
      ):
        _socketsById[id]?.frames.add((true, data));
      case (
        'Network.webSocketFrameReceived',
        {
          'requestId': final String id,
          'response': {'payloadData': final String data},
        },
      ):
        _socketsById[id]?.frames.add((false, data));
      case ('Fetch.authRequired', {'requestId': final String id}):
        unawaited(_answerAuth(id));
      case (
        'Fetch.requestPaused',
        {
              'requestId': final String id,
              'request': {'url': final String url, 'method': final String verb},
            } &&
            final CdpMessage paused,
      ):
        unawaited(
          _paused(id, Uri.parse(url), verb, paused['networkId'] as String?),
        );
      case (
        'Runtime.exceptionThrown',
        {'exceptionDetails': {'text': final String text}},
      ):
        errors.add(text);
      case ('Runtime.consoleAPICalled', {'args': final List<Object?> args}):
        console.add(
          args
              .whereType<CdpMessage>()
              .map((a) => '${a['value'] ?? a['description'] ?? ''}')
              .join(' '),
        );
      case ('Inspector.detached', _) || ('Target.detachedFromTarget', _):
        closed = true;
    }
  }

  Future<void> _paused(String id, Uri url, String verb, String? network) async {
    try {
      if (_holdCount > 0 && _holdMatches(verb, url)) {
        _holdCount--;
        _held.add((interception: id, network: network));
        return;
      }
      await _answerPaused(id, url);
    } on StateError catch (error) {
      // A reload or navigation cancels the paused request with its page;
      // Chrome then no longer knows the interception or the page.
      final gone = ['Invalid InterceptionId', 'Not attached to an active page'];
      if (!gone.any('$error'.contains)) rethrow;
    }
  }

  Future<void> _answerPaused(String id, Uri url) async {
    if (holdConfigFetches > 0 && url.path.endsWith('/config.json')) {
      holdConfigFetches--;
      heldConfigFetches.add(id);
      return;
    }
    for (final MapEntry(key: matches, value: body) in _fulfil.entries) {
      if (matches(url)) {
        await send('Fetch.fulfillRequest', {
          'requestId': id,
          'responseCode': 200,
          'responseHeaders': [
            {'name': 'content-type', 'value': 'application/json'},
            {'name': 'cache-control', 'value': 'no-store'},
          ],
          'body': base64.encode(utf8.encode(body(url))),
        });
        return;
      }
    }
    await send('Fetch.continueRequest', {'requestId': id});
  }

  Future<void> _answerAuth(String id) async {
    try {
      await send('Fetch.continueWithAuth', {
        'requestId': id,
        'authChallengeResponse': switch (_login) {
          (final user, final password) => {
            'response': 'ProvideCredentials',
            'username': user,
            'password': password,
          },
          null => {'response': 'CancelAuth'},
        },
      });
    } on StateError catch (error) {
      if (!'$error'.contains('Invalid InterceptionId')) rethrow;
    }
  }

  /// Answers every HTTP authentication challenge on this tab with [user]
  /// and [password], as a person typing them into the browser's prompt.
  /// Every request of the tab then passes through the interception.
  Future<void> answerAuth(String user, String password) async {
    _login = (user, password);
    await send('Fetch.enable', {
      'handleAuthRequests': true,
      'patterns': [
        {'urlPattern': '*', 'requestStage': 'Request'},
      ],
    });
  }

  /// Answers the console's config request with [apiUrl], so the console
  /// talks to the test's proxy.
  ///
  /// A later call changes the address the next config fetches are told.
  Future<void> pointApiAt(String apiUrl) async {
    final first = _apiUrl == null;
    _apiUrl = apiUrl;
    if (!first) return;
    _fulfil[(url) => url.path.endsWith('/config.json')] = (_) =>
        jsonEncode({'apiUrl': _apiUrl});
    await send('Fetch.enable', {
      'patterns': [
        {'urlPattern': '*config.json*', 'requestStage': 'Request'},
      ],
    });
  }

  Future<void> open(String url) async {
    await send('Page.navigate', {'url': url});
  }

  Future<void> reload() => send('Page.reload', {'ignoreCache': false});

  /// Presses the browser's Back button and waits until the tab has moved
  /// to the previous history entry and drawn two frames.
  Future<void> back() async {
    final before = await _historyIndex();
    await send('Page.navigateToHistoryEntry', {
      'entryId': await _previousEntry(),
    });
    // While the tab swaps documents, Chrome refuses calls on the old one;
    // such a refusal means the new page is not there yet.
    Future<bool> settled(Future<bool> Function() check) async {
      try {
        return await check();
      } on StateError {
        return false;
      }
    }

    await until(
      () => settled(() async => await _historyIndex() < before),
      describe: () async => 'the previous history entry',
    );
    await until(
      () => settled(
        () async => await evaluate('document.readyState') == 'complete',
      ),
    );
    await until(
      () => settled(() async {
        await frames();
        return true;
      }),
    );
  }

  Future<int> _historyIndex() async =>
      (await send('Page.getNavigationHistory'))['currentIndex']! as int;

  Future<int> _previousEntry() async {
    final history = await send('Page.getNavigationHistory');
    final index = history['currentIndex']! as int;
    final entries = (history['entries']! as List<Object?>).cast<CdpMessage>();
    return entries[index - 1]['id']! as int;
  }

  /// Every history entry of the tab: its URL and title.
  Future<List<String>> historyUrls() async {
    final history = await send('Page.getNavigationHistory');
    return [
      for (final entry
          in (history['entries']! as List<Object?>).cast<CdpMessage>())
        '${entry['url']} ${entry['userTypedURL']} ${entry['title']}',
    ];
  }

  /// Waits until the page has drawn two more frames.
  Future<void> frames() => evaluate(
    'new Promise((done) => requestAnimationFrame(() => '
    'requestAnimationFrame(() => done(true))))',
  );

  /// Storage reads the page made, counted by the test switch script.
  Future<int> storageReads() async =>
      (await evaluate('window.__correliaTest.reads'))! as int;

  /// Closes the tab at once, as a person closing it does.
  Future<void> destroy() async {
    closed = true;
    await _chrome._send('Target.closeTarget', {'targetId': target});
  }

  /// Runs [expression] in the page and returns its JSON value.
  Future<Object?> evaluate(String expression) async {
    final reply = await send('Runtime.evaluate', {
      'expression': expression,
      'returnByValue': true,
      'awaitPromise': true,
    });
    if (reply['exceptionDetails'] case final CdpMessage details) {
      throw StateError('Page script failed: $details');
    }
    return (reply['result']! as CdpMessage)['value'];
  }

  /// Sets one of the page's test switches.
  Future<void> setSwitch(String name, bool value) =>
      evaluate('window.__correliaTest.$name = $value');

  /// Sets a test switch before any page script runs, for every later
  /// page load of this tab.
  Future<void> switchOnLoad(String name, bool value) =>
      send('Page.addScriptToEvaluateOnNewDocument', {
        'source': 'window.__correliaTest.$name = $value;',
      });

  /// Marks the page hidden or shown and fires `visibilitychange`.
  Future<void> setHidden(bool hidden) => evaluate(
    'window.__correliaTest.hidden = $hidden; '
    'document.dispatchEvent(new Event("visibilitychange"))',
  );

  /// The page's `localStorage`, read directly.
  Future<Map<String, String>> storage() async {
    final value = await evaluate(
      'JSON.stringify(Object.fromEntries('
      'Array.from({length: window.__correliaTest.readsThrow ? 0 : '
      'localStorage.length}, (_, i) => [localStorage.key(i), '
      'localStorage.getItem(localStorage.key(i))])))',
    );
    return (jsonDecode(value! as String) as Map).cast<String, String>();
  }

  /// The page's address.
  Future<Uri> address() async =>
      Uri.parse((await evaluate('location.href'))! as String);

  /// Turns on Flutter's semantics tree once the page shows its control.
  Future<void> _semantics() => evaluate('''
    (() => {
      function enable(root) {
        const button = root.querySelector("flt-semantics-placeholder");
        if (button) { button.click(); return true; }
        return Array.from(root.querySelectorAll("*")).some(
          (element) => element.shadowRoot && enable(element.shadowRoot));
      }
      return enable(document);
    })()
  ''');

  /// The page's accessibility nodes that are not ignored.
  Future<List<AxNode>> nodes() async {
    await _semantics();
    final tree = await send('Accessibility.getFullAXTree');
    return [
      for (final node in (tree['nodes']! as List<Object?>).cast<CdpMessage>())
        if (node['ignored'] != true) AxNode(node),
    ];
  }

  /// The accessible names on the page.
  Future<List<String>> texts() async => [
    for (final node in await nodes())
      if (node.name.isNotEmpty) node.name,
  ];

  Future<bool> shows(String text, {bool exact = false}) async =>
      (await texts()).any((n) => exact ? n == text : n.contains(text));

  /// Waits until the page shows [text].
  Future<void> waitFor(String text, {bool exact = false}) => until(
    () => shows(text, exact: exact),
    describe: () async => 'page text $text; shown: ${await texts()}',
  );

  Future<AxNode> _node(
    String name, {
    Set<String>? roles,
    bool prefix = false,
  }) async {
    late List<AxNode> found;
    await until(
      () async {
        found = [
          for (final node in await nodes())
            if ((node.name == name ||
                    (prefix && node.name.startsWith('$name '))) &&
                (roles == null || roles.contains(node.role)) &&
                node.backend != null)
              node,
        ];
        return found.isNotEmpty;
      },
      describe: () async => 'node $name in ${await texts()}',
    );
    return found.first;
  }

  Future<void> _clickNode(AxNode node) async {
    // A user scrolls a control into view before clicking it; a click
    // outside the viewport reaches nothing.
    await send('DOM.scrollIntoViewIfNeeded', {'backendNodeId': node.backend});
    await frames();
    final box = await send('DOM.getBoxModel', {'backendNodeId': node.backend});
    final quad = ((box['model']! as CdpMessage)['content']! as List<Object?>)
        .cast<num>();
    final x = (quad[0] + quad[2] + quad[4] + quad[6]) / 4;
    final y = (quad[1] + quad[3] + quad[5] + quad[7]) / 4;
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

  /// Presses the button or link named [name], or whose name starts with
  /// [name] followed by a space when [prefix] is set.
  Future<void> press(String name, {bool prefix = false}) async => _clickNode(
    await _node(
      name,
      roles: {'button', 'link', 'menuitem', 'tab'},
      prefix: prefix,
    ),
  );

  /// Types [text] into the field labelled [label], replacing its content.
  Future<void> type(String label, String text) async {
    // A page still settling its layout can move the field between finding
    // it and clicking it, so the click repeats until the field has focus.
    // A field a rebuild just replaced has no box yet: the next try finds
    // its successor. A page that is still swapping routes can also replace
    // the field after the text went in, so the typing repeats until the
    // field holds the text.
    await until(() async {
      await until(() async {
        final node = await _node(label, roles: {'textbox', 'searchbox'});
        try {
          await _clickNode(node);
        } on StateError catch (error) {
          if ('$error'.contains('Could not compute box model')) return false;
          rethrow;
        }
        await frames();
        return await focused() == label;
      }, describe: () async => 'focus in $label, not in ${await focused()}');
      await key('a', modifiers: 2);
      await key('Backspace');
      await send('Input.insertText', {'text': text});
      await frames();
      return await valueOf(label) == text;
    }, describe: () async => 'the typed text in $label');
  }

  /// The value of the field labelled [label].
  Future<String> valueOf(String label) async {
    final node = await _node(label, roles: {'textbox', 'searchbox'});
    final resolved = await send('DOM.resolveNode', {
      'backendNodeId': node.backend,
    });
    final object = (resolved['object']! as CdpMessage)['objectId'];
    final reply = await send('Runtime.callFunctionOn', {
      'objectId': object,
      'functionDeclaration': 'function () { return this.value ?? ""; }',
      'returnByValue': true,
    });
    return '${(reply['result']! as CdpMessage)['value']}';
  }

  /// Presses one key, such as `Tab` or `Enter`, and waits two frames.
  Future<void> key(String key, {int modifiers = 0}) async {
    final code = switch (key) {
      'Tab' => 9,
      'Enter' => 13,
      'Backspace' => 8,
      'a' => 65,
      _ => 0,
    };
    // The page tracks held modifiers from their own key events, as a real
    // keyboard sends them.
    const held = [
      (2, 'Control', 'ControlLeft', 17),
      (8, 'Shift', 'ShiftLeft', 16),
    ];
    Future<void> modifier(String type) async {
      for (final (bit, name, code, virtual) in held) {
        if (modifiers & bit == 0) continue;
        await send('Input.dispatchKeyEvent', {
          'type': type,
          'key': name,
          'code': code,
          'windowsVirtualKeyCode': virtual,
          'modifiers': type == 'keyUp' ? modifiers & ~bit : modifiers,
        });
      }
    }

    await modifier('rawKeyDown');
    for (final type in ['rawKeyDown', 'keyUp']) {
      await send('Input.dispatchKeyEvent', {
        'type': type,
        'key': key,
        'code': key.length == 1 ? 'Key${key.toUpperCase()}' : key,
        'windowsVirtualKeyCode': code,
        'modifiers': modifiers,
        if (type == 'rawKeyDown' && key == 'Enter') 'text': '\r',
      });
    }
    await modifier('keyUp');
    // Focus moves and the page redraws on the next frames.
    await frames();
  }

  /// The name of the element that has keyboard focus.
  Future<String> focused() async {
    await _semantics();
    final active = await send('Runtime.evaluate', {
      'expression': 'document.activeElement',
    });
    final object = (active['result']! as CdpMessage)['objectId'];
    if (object == null) return '';
    final described = await send('DOM.describeNode', {'objectId': object});
    final backend = (described['node']! as CdpMessage)['backendNodeId'];
    final tree = await send('Accessibility.getPartialAXTree', {
      'backendNodeId': backend,
      'fetchRelatives': false,
    });
    for (final node in (tree['nodes']! as List<Object?>).cast<CdpMessage>()) {
      if (node['ignored'] != true) return AxNode(node).name;
    }
    return '';
  }

  /// The body of [request]'s response, once Chrome received all of it.
  Future<String> responseBody(TabRequest request) async {
    if (!request.finished) {
      throw StateError('$request has not finished loading');
    }
    final reply = await send('Network.getResponseBody', {
      'requestId': request.id,
    });
    final body = reply['body']! as String;
    return reply['base64Encoded'] == true
        ? utf8.decode(base64.decode(body))
        : body;
  }

  /// Requests this tab sent to [endpoint] (and [method], when given).
  List<TabRequest> to(String endpoint, [String? method]) => [
    for (final request in requests)
      if (request.endpoint == endpoint &&
          (method == null || request.url.path.endsWith('/$method')))
        request,
  ];

  /// The tab's stream connections that are still open.
  List<TabSocket> get openSockets => [
    for (final socket in sockets)
      if (!socket.closed) socket,
  ];

  /// HTTP requests this tab sent to the API at [port].
  List<TabRequest> apiCalls(int port) => [
    for (final request in requests)
      if (request.url.port == port && request.method != 'OPTIONS') request,
  ];

  String get diagnostic =>
      'requests: $requests; errors: $errors; console: ${console.take(20)}';
}

/// One accessibility node.
final class AxNode {
  AxNode(this._raw);
  final CdpMessage _raw;

  String get name => switch (_raw['name']) {
    {'value': final String value} => value,
    _ => '',
  };

  String get role => switch (_raw['role']) {
    {'value': final String value} => value,
    _ => '',
  };

  int? get backend => _raw['backendDOMNodeId'] as int?;

  /// The node's accessible description, such as a field's error.
  String get description => switch (_raw['description']) {
    {'value': final String value} => value,
    _ => '',
  };

  /// The node's value, such as a text field's content.
  String get value => switch (_raw['value']) {
    {'value': final Object value} => '$value',
    _ => '',
  };

  bool get focused => [
    for (final property in (_raw['properties'] as List<Object?>? ?? const []))
      if (property case {
        'name': 'focused',
        'value': {'value': true},
      })
        true,
  ].isNotEmpty;
}

/// Waits until [observed] holds, for at most [limit].
Future<void> until(
  FutureOr<bool> Function() observed, {
  Duration limit = const Duration(seconds: 60),
  Future<String> Function()? describe,
}) async {
  final clock = Stopwatch()..start();
  while (clock.elapsed < limit) {
    if (await observed()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail(
    'The browser did not reach the expected state: '
    '${await describe?.call() ?? 'no details'}',
  );
}
