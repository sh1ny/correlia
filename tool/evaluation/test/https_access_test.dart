import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'install.dart';

const _hangGuard = Timeout(Duration(minutes: 8));
const _origin = 'https://$siteName';
const _hook = '/hooks/alertmanager/a63282a7-6aa6-4d61-97c3-66ff84362db1';
const _files = ['compose.yaml', 'compose.smtp.yaml', 'compose.https.yaml'];
const _admitted = '198.18.36.10';
const _probes = ['livez', 'readyz', 'startupz'];
final _probe = File('evaluation/test/network_probe.py').absolute.path;

typedef _Reply = ({int status, Map<String, Object?> headers, String body});

/// One request, by default a JSON call as the console makes it.
Map<String, Object?> _call(
  String path, {
  String method = 'POST',
  Object? body,
  Map<String, String> headers = const {},
}) => {
  'method': method,
  'path': path,
  'headers': {
    if (method == 'POST') 'Content-Type': 'application/json',
    ...headers,
  },
  'body': switch (body) {
    null => method == 'POST' ? '{}' : '',
    final String text => text,
    _ => jsonEncode(body),
  },
};

Map<String, String> _bearer(String token) => {'Authorization': 'Bearer $token'};

Future<void> _nothingOn(int port) => expectLater(
  Socket.connect('127.0.0.1', port),
  throwsA(isA<SocketException>()),
);

const _upgrade = {
  'Connection': 'Upgrade',
  'Upgrade': 'websocket',
  'Sec-WebSocket-Version': '13',
  'Sec-WebSocket-Key': 'dGhlIHNhbXBsZSBub25jZQ==',
};

/// An installation with authenticated mail behind the shipped site.
final class _Site {
  _Site._(this.install, this.settings);

  final EvaluationInstall install;
  final Map<String, String> settings;

  /// The container of a host web server, or null for the packaged one.
  String? host;

  /// Prepares the site without starting anything. The packaged site admits
  /// only the client service `admitted`, and a host site only this computer.
  static Future<_Site> prepare({bool packaged = true}) async {
    final install = await EvaluationInstall.create();
    await install.prepare();
    final mail = await install.smtpServer();
    final site = _Site._(install, mail.settings);
    await site.place('198.18.36.20');
    await site.select(packaged: packaged);
    var config = await install.file('nginx.conf.example').readAsString();
    config = config.replaceFirst(
      '192.0.2.0/24',
      packaged ? '$_admitted/32' : '127.0.0.1/32',
    );
    await install
        .file('nginx.conf')
        .writeAsString(
          packaged
              ? config.replaceAll('//127.0.0.1:', '//correlia:')
              : config.replaceFirst('listen 443', 'listen 127.0.0.1:443'),
        );
    await Directory('${install.directory.path}/tls').create();
    await install
        .file('server.pem')
        .copy(install.file('tls/fullchain.pem').path);
    await install.file('server.key').copy(install.file('tls/key.pem').path);
    await install.execute('chmod', ['600', 'tls/key.pem']);
    return site;
  }

  Future<void> select({bool packaged = true, String? origin = _origin}) =>
      install.select(
        [..._files, 'compose.fixture.yaml', 'compose.clients.yaml'],
        profiles: packaged ? 'https,smtp-test' : 'smtp-test',
        settings: {...settings, 'SERVERPOD_ALLOWED_ORIGINS': ?origin},
      );

  /// Gives Correlia [address] at its next creation, and two clients their own.
  ///
  /// Also moves the packaged nginx to host port 8443. The tests must not publish
  /// it on 443, because some GitHub machines run a program that holds that port.
  Future<void> place(String address) =>
      install.file('compose.clients.yaml').writeAsString('''
networks: {default: {ipam: {config: [{subnet: 198.18.36.0/24}]}}}
services:
  nginx: {ports: !override ['8443:443']}
  correlia: {networks: {default: {ipv4_address: $address}}}
  admitted: &client
    image: $pythonImage
    command: [sleep, infinity]
    init: true
    volumes: ['$_probe:/probe.py:ro', './ca.pem:/ca.pem:ro']
    networks: {default: {ipv4_address: $_admitted}}
  refused:
    <<: *client
    networks: {default: {ipv4_address: 198.18.36.11}}
''');

  /// Replaces the first [from] in the site file.
  Future<void> edit(Pattern from, String to) async {
    final config = install.file('nginx.conf');
    final text = await config.readAsString();
    expect(text, contains(from));
    await config.writeAsString(text.replaceFirst(from, to));
  }

  Future<String> up() => install.checked(['up', '-d', '--wait']);

  /// Runs the site in the host's own network, as an operator's nginx.
  Future<void> startHostNginx() async {
    final image = RegExp('image: (nginx:.+)').firstMatch(
      await install.file('compose.https.yaml').readAsString(),
    )![1]!;
    final name = '${install.project}-nginx';
    addTearDown(() => install.execute('docker', ['rm', '-f', name]));
    final started = await install.execute('docker', [
      ...['run', '-d', '--name', name, '--network', 'host'],
      for (final (source, target) in [
        ('nginx.conf', 'conf.d/default.conf'),
        ('tls', 'tls'),
      ]) ...[
        '-v',
        '${install.directory.path}/$source:/etc/nginx/$target:ro',
      ],
      image,
    ]);
    expect(started.exitCode, 0, reason: '${started.stderr}');
    host = name;
    await install.observe(() async {
      try {
        (await Socket.connect('127.0.0.1', 443)).destroy();
        return true;
      } on SocketException {
        return null;
      }
    });
  }

  /// Sends [requests] through the site as the client service [from], or from
  /// this computer to a host web server.
  Future<List<_Reply>> ask(
    List<Map<String, Object?>> requests, {
    String from = 'admitted',
    bool together = false,
  }) async {
    final compose = ['compose', 'exec', '-T', from, 'python', '/probe.py'];
    final replies = await feed(requests, host == null ? 'docker' : 'python3', [
      ...host == null
          ? [...compose, 'send', 'nginx']
          : [_probe, 'send', '127.0.0.1'],
      if (together) 'together',
    ]);
    return [
      for (final reply in jsonDecode(replies) as List)
        if (reply case {
          'status': final int status,
          'headers': final Map<String, Object?> headers,
          'body': final String body,
        })
          (status: status, headers: headers, body: body),
    ];
  }

  /// Runs [program] with [input] as JSON and returns its output.
  Future<String> feed(Object? input, String program, List<String> args) async {
    final client = await Process.start(
      program,
      args,
      workingDirectory: install.directory.path,
      environment: {'COMPOSE_PROJECT_NAME': install.project},
    );
    final out = client.stdout.transform(utf8.decoder).join();
    final err = client.stderr.transform(utf8.decoder).join();
    client.stdin.add(utf8.encode(jsonEncode(input)));
    await client.stdin.close();
    expect(await client.exitCode, 0, reason: await err);
    return out;
  }

  Future<List<int>> statuses(
    List<Map<String, Object?>> requests, {
    String from = 'admitted',
  }) async => [
    for (final reply in await ask(requests, from: from)) reply.status,
  ];

  /// The access log, once it holds [count] lines that match [line].
  Future<String> log(Pattern line, [int count = 1]) =>
      install.observe(() async {
        final result = host == null
            ? await install.compose(['logs', '--no-log-prefix', 'nginx'])
            : await install.execute('docker', ['logs', host!]);
        final text = '${result.stdout}${result.stderr}';
        return line.allMatches(text).length < count ? null : text;
      });

  /// Runs `nginx` with [args] in the running web server.
  Future<String> nginx(List<String> args) async {
    final result = host == null
        ? await install.compose(['exec', '-T', 'nginx', 'nginx', ...args])
        : await install.execute('docker', ['exec', host!, 'nginx', ...args]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return '${result.stdout}';
  }

  /// Every address and port that Docker publishes for this project.
  Future<Set<String>> published() async {
    final ids = (await install.checked(['ps', '-q'])).trim().split('\n');
    final inspected = await install.execute('docker', ['inspect', ...ids]);
    return {
      for (final container in jsonDecode('${inspected.stdout}') as List)
        if (container case {
          'NetworkSettings': {'Ports': final Map<String, Object?> ports},
        })
          for (final bindings in ports.values.nonNulls)
            for (final binding in bindings as List)
              if (binding case {'HostIp': final ip, 'HostPort': final port})
                '$ip $port',
    };
  }

  /// Adds a signing key and the path token to the example source, and returns
  /// the key.
  Future<String> allowEveryCredential() async {
    const key = 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8';
    final secrets = jsonDecode(await install.readServerFile('secrets.json'));
    await install.writeServerFile(
      'secrets.json',
      jsonEncode({...secrets as Map<String, Object?>, 'signing': key}),
    );
    final ingest = install.file('ingest.yaml');
    const only = 'credentials: [{type: bearer, ref: alertmanager}]';
    final config = await ingest.readAsString();
    expect(config, contains(only));
    await ingest.writeAsString(
      config.replaceFirst(
        only,
        'credentials: [{type: bearer, ref: alertmanager}, {type: hmac, ref: signing}]\n'
        '    path_token_enabled: true',
      ),
    );
    return key;
  }

  Future<String> receipts() => install.sql('SELECT count(*) FROM raw_inbox');
}

/// A headless Chrome on the console of a host site.
final class _Browser {
  _Browser._(this._process)
    : _replies = StreamIterator(
        _process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );

  final Process _process;
  final StreamIterator<String> _replies;

  static Future<_Browser> start(EvaluationInstall install) async {
    final pin = await install.execute('sh', [
      '-euc',
      r'''
openssl x509 -in server.pem -pubkey -noout | openssl pkey -pubin -outform der |
  openssl dgst -sha256 -binary | base64
''',
    ]);
    // The helper leads its own session, so the teardown can stop Chrome with it.
    final process = await Process.start('setsid', [
      'node',
      File('evaluation/test/https_browser.mjs').absolute.path,
      '${install.directory.path}/chrome',
      _origin,
      '${pin.stdout}'.trim(),
    ]);
    unawaited(process.stderr.pipe(stderr));
    addTearDown(() async {
      // Fails when the helper is already gone, which is no new fault.
      process.stdin.close().ignore();
      await process.exitCode.timeout(
        const Duration(seconds: 10),
        onTimeout: () async {
          await Process.run('pkill', ['-KILL', '-s', '${process.pid}']);
          return process.exitCode;
        },
      );
    });
    return _Browser._(process);
  }

  /// Runs one command of `https_browser.mjs`.
  ///
  /// A failure names the command and its arguments, but not the text of
  /// `type`, which can be the setup token or the code.
  Future<Object?> call(String command, [List<String> args = const []]) async {
    _process.stdin.writeln(jsonEncode([command, ...args]));
    final shown = command == 'type' ? args.take(1) : args;
    final step = [command, ...shown].join(' ');
    final replied = await _replies.moveNext().timeout(
      const Duration(minutes: 2),
      onTimeout: () => fail('No reply within two minutes: $step'),
    );
    expect(replied, isTrue, reason: '$step failed');
    return jsonDecode(_replies.current);
  }

  /// Presses [button] and requires that its call to [path] succeeds.
  Future<String> press(String button, String path) async {
    final reply = await call('press', [button, '/rpc/$path']) as Map;
    expect(reply['status'], 200, reason: button);
    return reply['body'] as String;
  }

  /// Enters the open form for [installer] and returns the reply body.
  Future<String> enter(EvaluationInstall install, {String? token}) async {
    final endpoint = token == null ? 'codeSignIn' : 'firstAdmin';
    if (token != null) await call('type', ['Token from the server log', token]);
    final label = token == null ? 'Email address' : 'Your email address';
    await call('type', [label, installer]);
    final code = await install.codeAfter(
      installer,
      () => press('Send me a code', '$endpoint/requestCode'),
    );
    await call('type', ['Code', code]);
    final body = token == null
        ? await press('Sign in', 'codeSignIn/signIn')
        : await press('Create the admin', 'firstAdmin/claim');
    await call('sees', ['Signed in as $installer, admin']);
    // The status is wider until then, and "Sign out" moves when it changes.
    await call('sees', ['Live']);
    return body;
  }

  Future<List<Map<String, Object?>>> cookies(String url) async =>
      (await call('cookies', [url]) as List).cast<Map<String, Object?>>();

  Future<({List<Object?> hosts, List<Object?> sockets})> traffic() async =>
      switch (await call('traffic')) {
        {
          'hosts': final List<Object?> hosts,
          'sockets': final List<Object?> sockets,
        } =>
          (hosts: hosts, sockets: sockets),
        final other => throw StateError('Unexpected answer: $other'),
      };
}

const _attributes = {
  'domain': siteName,
  'path': '/',
  'secure': true,
  'httpOnly': true,
  'sameSite': 'Lax',
};

const _loopback = {'127.0.0.1 18080', '127.0.0.1 18082'};

void main() {
  test('host site reaches only loopback with real SMTP selected', () async {
    final site = await _Site.prepare(packaged: false);
    final install = site.install;
    await site.up();
    await site.startHostNginx();
    await site.nginx(['-t']);
    expect(await site.published(), _loopback);
    final services = await install.checked(['ps', '--services']);
    expect(services.split('\n'), isNot(contains('nginx')));
    final settings = await install.checked(['exec', '-T', 'correlia', 'env']);
    expect(
      settings.split('\n').where((line) => line.startsWith('SERVERPOD_A')),
      unorderedEquals([
        'SERVERPOD_ALLOWED_ORIGINS=$_origin',
        'SERVERPOD_AUTH_COOKIE_SECURE=true',
      ]),
    );

    final [page, config] = await site.ask([
      _call('/incidents', method: 'GET'),
      _call('/assets/assets/config.json', method: 'GET'),
    ]);
    expect(page.status, 200);
    expect(jsonDecode(config.body), {'apiUrl': '$_origin/rpc/'});

    // The code comes through the selected mail server.
    await install.claimAdmin(installer);
  }, timeout: _hangGuard);

  test('missing origin site or key never opens a fallback', () async {
    final site = await _Site.prepare();
    final install = site.install;
    for (final origin in [null, '']) {
      await site.select(origin: origin);
      final refused = await install.compose(['up', '-d', '--wait']);
      expect(refused.exitCode, isNot(0));
      expect('${refused.stderr}', contains('SERVERPOD_ALLOWED_ORIGINS'));
    }
    await site.select();
    expect(await install.checked(['ps', '-aq']), isEmpty);

    final config = install.file('nginx.conf');
    final kept = await config.rename('${config.path}.kept');
    final siteless = await install.compose(['up', '-d', '--wait']);
    expect(siteless.exitCode, isNot(0));
    expect('${siteless.stderr}', contains('nginx.conf'));
    expect(
      FileSystemEntity.typeSync(config.path),
      FileSystemEntityType.notFound,
    );
    // Compose refuses the missing file before it starts any container.
    expect(await install.checked(['ps', '-q']), isEmpty);

    await kept.rename(config.path);
    await install.file('tls/key.pem').delete();
    await install.compose(['up', '-d', '--wait']);
    await install.observe(() async {
      final state = await install.checked([
        ...['ps', '-a', '--format', '{{.State}} {{.ExitCode}}', 'nginx'],
      ]);
      return state.trim() == 'exited 1' ? true : null;
    });
    expect(await site.published(), _loopback);
    await _nothingOn(8443);
    // `up --wait` returns when nginx exits, even if Correlia is still starting.
    await install.observe(() async {
      final state = await install.checked([
        ...['ps', '-a', '--format', '{{.State}} {{.Health}}', 'correlia'],
      ]);
      return state.trim() == 'running healthy' ? true : null;
    });
    expect((await install.http(18082, '/incidents')).status, 200);
  }, timeout: _hangGuard);

  test('only nginx publishes 443 and follows app replacement', () async {
    final site = await _Site.prepare();
    final install = site.install;
    // The shipped files alone, without the file that moves nginx to 8443.
    final shipped = await install.checked([
      for (final file in _files) ...['-f', file],
      ...['config', '--format', 'json'],
    ]);
    final ports = switch (jsonDecode(shipped)) {
      {'services': {'nginx': {'ports': final List<Object?> ports}}} => ports,
      _ => fail('The shipped files publish no port for nginx'),
    };
    expect(ports, [
      allOf(
        containsPair('published', '443'),
        containsPair('target', 443),
        containsPair('protocol', 'tcp'),
        isNot(contains('host_ip')),
      ),
    ]);
    await site.up();
    await site.nginx(['-t']);
    expect(await site.published(), {..._loopback, '0.0.0.0 8443', ':: 8443'});
    final bearer = await install.signInAdmin();
    Future<int> read() async => (await site.statuses([
      _call(
        '/rpc/incidentConsole/snapshot',
        headers: _bearer(bearer),
      ),
    ])).single;
    expect(await read(), 200);

    // A full start replaces the app at another address and restarts nginx.
    await site.place('198.18.36.21');
    await site.up();
    expect(await read(), 200);

    // Replacing only the app, as after a new mail password, does not.
    await site.place('198.18.36.22');
    await install.checked([
      ...['up', '-d', '--wait', '--force-recreate', '--no-deps', 'correlia'],
    ]);
    expect(await read(), anyOf(502, 504));
    await install.checked(['restart', 'nginx']);
    expect(await read(), 200);

    await install.checked(['stop']);
    expect((await install.checked(['ps', '-q'])).trim(), isEmpty);
    await site.up();
    expect(await read(), 200);
  }, timeout: _hangGuard);

  test(
    'site checks host and peer before pages config RPC stream and hooks',
    () async {
      final site = await _Site.prepare();
      final install = site.install;
      await site.up();
      await install.claimAdmin(installer);
      const config = '/assets/assets/config.json';
      final [page, settings, wrongName, live] = await site.ask([
        _call('/incidents', method: 'GET'),
        _call(config, method: 'GET'),
        _call(config, method: 'GET', headers: {'Host': 'other.invalid'}),
        _call('/v1/websocket', method: 'GET', headers: _upgrade),
      ]);
      expect(page.status, 200);
      expect(settings.body, '{"apiUrl":"$_origin/rpc/"}');
      expect((wrongName.status, live.status), (421, 101));
      expect(wrongName.body, isNot(contains('apiUrl')));

      const forwarded = {
        'Forwarded': 'for=$_admitted',
        'X-Forwarded-For': _admitted,
        'X-Real-IP': _admitted,
      };
      final denied = await site.ask([
        _call('/incidents', method: 'GET', headers: forwarded),
        _call(config, method: 'GET', headers: forwarded),
        _call('/rpc/me/get', headers: forwarded),
        _call(
          '/v1/websocket',
          method: 'GET',
          headers: {..._upgrade, ...forwarded},
        ),
        _call(
          _hook,
          body: fixturePayload('Denied'),
          headers: {
            ...forwarded,
            ..._bearer(await install.bearer()),
          },
        ),
      ], from: 'refused');
      expect([for (final reply in denied) reply.status], List.filled(5, 403));
      expect(denied.any((reply) => reply.body.contains('apiUrl')), isFalse);
      final refused = RegExp(
        r'^198\.18\.36\.11 \[\S+\] \w+ \S+ 403 upstream=- [\d.]+$',
        multiLine: true,
      );
      expect(refused.allMatches(await site.log(refused, 5)), hasLength(5));
      expect(await site.receipts(), '0');

      expect(
        await site.statuses([
          for (final probe in _probes) ...[
            _call('/$probe', method: 'GET'),
            _call('/$probe/', method: 'GET'),
          ],
        ]),
        List.filled(6, 404),
      );
      for (final probe in _probes) {
        expect((await install.http(18080, '/$probe')).status, 200);
      }

      // A wrong method neither mails a code nor spends the one that is out.
      final code = await install.mailedCode('codeSignIn', {'email': installer});
      await install.codeAfter(installer, () async {
        for (final method in ['GET', 'HEAD']) {
          expect(
            await site.statuses([
              _call(
                '/rpc/codeSignIn/requestCode?email=$installer',
                method: method,
              ),
              _call(
                '/rpc/codeSignIn/signIn?email=$installer&code=$code',
                method: method,
              ),
              _call('/rpc/readyz', method: method),
            ]),
            [403, 403, 403],
          );
        }
        final [signedIn] = await site.ask([
          _call(
            '/rpc/codeSignIn/signIn',
            body: {'email': installer, 'code': code},
          ),
        ]);
        expect(signedIn.status, 200);
        // The only request that may bring the one message counted here.
        await install.http(
          18080,
          '/codeSignIn/requestCode',
          payload: {'email': installer},
        );
      });
    },
    timeout: _hangGuard,
  );

  test('two_sender_burst', () async {
    final site = await _Site.prepare();
    final install = site.install;
    // The second sender is admitted too. Each has its own address.
    await site.edit('$_admitted/32', '198.18.36.10/31');
    await site.up();
    final effective = await site.nginx(['-T']);
    expect(effective, contains('zone=correlia_signin:1m rate=10r/m;'));
    expect(effective, contains('zone=correlia_signin burst=5 nodelay;'));
    const email = 'nobody@example.test';
    Map<String, Object?> spoofed(int sender, String path, Object body) => _call(
      path,
      body: body,
      headers: {'X-Forwarded-For': '192.0.2.$sender'},
    );
    final crowd = [
      for (var i = 0; i < 5; i++) ...[
        spoofed(i, '/rpc/codeSignIn/requestCode', {'email': email}),
        spoofed(i, '/rpc/codeSignIn', {
          'method': 'signIn',
          'email': email,
          'code': '000000',
        }),
        spoofed(i, '/rpc/firstAdmin?method=requestCode', {
          'token': 'x',
          'email': email,
        }),
        spoofed(i, '/rpc/firstAdmin/claim', {
          'token': 'x',
          'email': email,
          'code': '000000',
        }),
      ],
    ];
    final burst = await site.ask(crowd, together: true);
    final limited = burst.where((reply) => reply.status == 429).length;
    expect(limited, greaterThan(0));
    expect(burst.length - limited, greaterThanOrEqualTo(6));
    // What the first sender spent does not count for others.
    final [other] = await site.ask([crowd.first], from: 'refused');
    expect(other.status, 200);
    expect(
      await site.statuses([
        _call('/rpc/me/get'),
        _call('/incidents', method: 'GET'),
        _call(
          _hook,
          body: fixturePayload('BesideTheBurst'),
          headers: _bearer(await install.bearer()),
        ),
      ]),
      [401, 200, 202],
    );
    stdout.writeln('One sender: $limited of ${burst.length} calls got 429.');
  }, timeout: _hangGuard);

  test('bearer and signed bytes reach intake once', () async {
    final site = await _Site.prepare();
    final install = site.install;
    final key = await site.allowEveryCredential();
    await site.up();
    final session = await install.signInAdmin();
    final bearer = await install.bearer();
    final signed = {
      ..._call(
        _hook,
        // Spaces, a newline and more than ASCII must arrive as they are.
        body:
            '${const JsonEncoder.withIndent('  ').convert(fixturePayload('Signed-Zażółć'))}\n ',
        headers: {'Idempotency-Key': 'delivery-1'},
      ),
      'key': key,
    };
    expect(
      await site.statuses([
        _call(
          _hook,
          body: fixturePayload('WithBearer'),
          headers: _bearer(bearer),
        ),
        _call('$_hook/$bearer', body: fixturePayload('WithPathToken')),
        signed,
        signed,
      ]),
      [202, 202, 202, 202],
    );
    expect(await site.receipts(), '3');
    await install.observe(() async {
      final [seen] = await site.ask([
        _call(
          '/rpc/alertConsole/snapshot',
          headers: _bearer(session),
        ),
      ]);
      expect(seen.status, 200, reason: seen.body);
      return [
            'WithBearer',
            'WithPathToken',
            'Signed-Zażółć',
          ].every(seen.body.contains)
          ? true
          : null;
    });
  }, timeout: _hangGuard);

  test('refusals preserve retry advice and hide secrets', () async {
    final site = await _Site.prepare();
    final install = site.install;
    final key = await site.allowEveryCredential();
    await site.up();
    await install.claimAdmin(installer);
    final bearer = await install.bearer();
    final code = await install.mailedCode('codeSignIn', {'email': installer});
    final [entered] = await site.ask([
      _call(
        '/rpc/codeSignIn/signIn?canary=query-canary',
        body: {'email': installer, 'code': code},
        headers: {'Origin': _origin, 'x-serverpod-auth-mode': 'cookie'},
      ),
    ]);
    expect(entered.status, 200);
    final cookie = '${entered.headers['set-cookie']}'.split(';').first;
    final alert = jsonEncode(fixturePayload('body-canary'));
    final wrong = 'B${bearer.substring(1, 42)}A';
    expect(
      await site.statuses([
        _call(
          _hook,
          body: alert,
          headers: {
            'Cookie': cookie,
            'x-serverpod-auth-mode': 'cookie',
          },
        ),
        _call(_hook, body: alert, headers: _bearer(wrong)),
        _call('$_hook/$wrong', body: alert),
        {..._call(_hook, body: '$alert '), 'key': key, 'signs': alert},
      ]),
      List.filled(4, 401),
    );
    expect(await site.receipts(), '0');
    final accepted = _call('$_hook/$bearer', body: alert);
    expect(await site.statuses([accepted]), [202]);

    // An overloaded server behind the same site.
    final config = install.file('nginx.conf');
    final shipped = await config.readAsString();
    await config.writeAsString(
      '${shipped.replaceAll('//correlia:18082', '//127.0.0.1:8503')}\n'
      'server { listen 127.0.0.1:8503; access_log off;\n'
      '  location / { add_header Retry-After 7 always; return 503; } }\n',
    );
    await install.checked(['restart', 'nginx']);
    final [busy] = await site.ask([accepted]);
    expect((busy.status, busy.headers['retry-after']), (503, '7'));

    await config.writeAsString(shipped);
    await install.checked(['restart', 'nginx']);
    await install.checked(['stop', 'correlia']);
    final [failed] = await site.ask([
      _call('$_hook/$bearer?canary=query-canary', body: alert),
    ]);
    expect(failed.status, anyOf(502, 504));

    String line(int status) =>
        '\n$_admitted \\[\\S+\\] POST $_hook $status upstream=$status '
        r'\d+\.\d{3}(?=\n)';
    var log = '';
    for (final status in [202, 401, 503, failed.status]) {
      log = await site.log(RegExp(line(status)));
    }
    log += await install.checked(['logs', '--no-log-prefix', 'correlia']);
    for (final (index, private) in [
      ...[bearer, wrong, key, cookie.split('=').last, installer],
      ...['query-canary', 'body-canary', 'sha256='],
    ].indexed) {
      expect(log.contains(private), isFalse, reason: 'private value $index');
    }
    expect(RegExp('\\b$code\\b').hasMatch(log), isFalse, reason: 'the code');
  }, timeout: _hangGuard);

  test(
    'built console claims signs in reloads receives a live alert and signs out',
    () async {
      final site = await _Site.prepare(packaged: false);
      final install = site.install;
      await site.up();
      await _nothingOn(443);
      await site.startHostNginx();
      final browser = await _Browser.start(install);
      const signOut = 'serverpod_auth_core.status/signOutDevice';

      await browser('open', ['/first-admin']);
      final claimed = await browser.enter(
        install,
        token: await install.setupToken(),
      );
      await browser.press('Sign out', signOut);
      await browser('sees', ['You are signed out.']);
      final signedIn = await browser.enter(install);

      final [cookie] = await browser.cookies(_origin);
      final secret = cookie['value']! as String;
      expect(
        {...cookie}..removeWhere((key, _) => !_attributes.containsKey(key)),
        _attributes,
      );
      final expires = DateTime.fromMillisecondsSinceEpoch(
        ((cookie['expires']! as num) * 1000).round(),
      );
      expect(
        expires.isBefore(
          DateTime.now().add(const Duration(days: 7, minutes: 1)),
        ),
        isTrue,
      );
      for (final (url, count) in [
        ('http://127.0.0.1:18080', 0),
        ('http://$siteName', 0),
        ('$_origin:8443', 1),
      ]) {
        expect(await browser.cookies(url), hasLength(count), reason: url);
      }
      for (final body in [claimed, signedIn]) {
        expect((jsonDecode(body) as Map)['token'], '');
      }
      final storage = await browser('storage') as String;
      expect('$claimed$signedIn$storage'.contains(secret), isFalse);

      Future<void> alert(String name) async {
        final accepted = await install.http(
          18082,
          _hook,
          payload: fixturePayload(name),
          bearer: await install.bearer(),
        );
        expect(accepted.status, 202, reason: accepted.body);
      }

      await browser('reload');
      await browser('sees', ['Signed in as $installer, admin']);
      await alert('WithoutReload');
      await browser('sees', ['WithoutReload']);
      final before = (await browser.traffic()).sockets.length;
      await install.checked(['restart', 'correlia']);
      await site.up();
      await install.observe(
        () async =>
            (await browser.traffic()).sockets.length > before ? true : null,
      );
      await alert('AfterReconnect');
      await browser('sees', ['AfterReconnect']);
      final traffic = await browser.traffic();
      expect(traffic.hosts, [_origin]);
      expect(traffic.sockets.toSet(), {'wss://$siteName/v1/websocket'});

      // The same call list holds behind the site, whatever a caller claims.
      final session = {
        'Cookie': '${cookie['name']}=$secret',
        'x-serverpod-auth-mode': 'cookie',
      };
      const local = {
        'Forwarded': 'for=127.0.0.1',
        'X-Forwarded-For': '127.0.0.1',
      };
      const viewer = 'viewer@example.test';
      final admin = {...session, ...local, 'Origin': _origin};
      expect(
        await site.statuses([
          _call('/rpc/me/get', headers: local),
          _call('/rpc/me/get', headers: admin),
          _call(
            '/rpc/people/invite',
            body: {'email': viewer, 'role': 'viewer'},
            headers: admin,
          ),
          _call(
            '/rpc/serverpod_auth_core.status/isSignedIn',
            headers: admin,
          ),
          _call('/rpc/absent/get', headers: admin),
        ]),
        [401, 200, 200, 400, 404],
      );
      for (final origin in [
        'http://127.0.0.1:18082',
        'https://other.invalid',
      ]) {
        final headers = {...session, 'Origin': origin};
        final refused = await site.ask([
          _call(
            '/rpc/codeSignIn/requestCode',
            body: {'email': installer},
            headers: {'Origin': origin},
          ),
          _call('/rpc/me/get', headers: headers),
          _call(
            '/v1/websocket',
            method: 'GET',
            headers: {..._upgrade, ...headers},
          ),
        ]);
        expect([for (final reply in refused) reply.status], [400, 403, 403]);
      }

      // A viewer's tool sends no Origin and keeps its own session.
      final code = await install.mailedCode('codeSignIn', {'email': viewer});
      final [native] = await site.ask([
        _call('/rpc/codeSignIn/signIn', body: {'email': viewer, 'code': code}),
      ]);
      final bearer = (jsonDecode(native.body) as Map)['token'] as String;
      final own = {..._bearer(bearer), ...local};
      final read = _call('/rpc/incidentConsole/snapshot', headers: own);
      final [seen, refused] = await site.ask([
        read,
        _call('/rpc/deadLetter/status', headers: own),
      ]);
      expect((seen.status, refused.status), (200, 400));
      expect(refused.body, contains('operator_access_denied'));

      // The server itself ends the viewer's open stream after the sign-out.
      final trust = SecurityContext()
        ..setTrustedCertificates(install.file('ca.pem').path);
      final trusting = HttpClient()
        ..connectionFactory = (_, _, _) async => ConnectionTask.fromSocket(
          Socket.connect('127.0.0.1', 443).then(
            (tcp) => SecureSocket.secure(tcp, host: siteName, context: trust),
          ),
          () {},
        );
      addTearDown(trusting.close);
      const live = 'wss://$siteName';
      final held = <String>[];
      expect(
        await subscribe(live, bearer: bearer, client: trusting, held: held),
        'success',
      );
      Iterable<String> got(String type) =>
          held.where((message) => message.contains('"type":"$type"'));
      await alert('WhileHeld');
      await install.observe(() async => got('msm').isEmpty ? null : true);
      expect(got('cmsc'), isEmpty, reason: 'open until the sign-out');
      expect(
        await site.statuses([_call('/rpc/$signOut', headers: _bearer(bearer))]),
        [200],
      );
      await install.observe(() async => got('cmsc').isEmpty ? null : true);
      final wakes = got('msm').length;
      await alert('AfterSignOut');
      await browser('sees', ['AfterSignOut']);
      expect(got('msm'), hasLength(wakes));

      await browser.press('Sign out', signOut);
      await browser('sees', ['You are signed out.']);
      expect(
        await site.statuses([read, _call('/rpc/me/get', headers: session)]),
        [401, 401],
      );
      for (final (token, headers) in [
        (bearer, const <String, String>{}),
        (null, session),
      ]) {
        expect(
          await subscribe(
            live,
            bearer: token,
            headers: headers,
            client: trusting,
          ),
          'authenticationFailed',
        );
      }
    },
    timeout: _hangGuard,
  );

  test('remote_https_only', () async {
    final site = await _Site.prepare();
    final install = site.install;
    await site.edit(
      '$_admitted/32  1;',
      '$_admitted/32  1;\n    192.0.2.2/32  1;',
    );

    Future<void> fromOutside(String https, [Object? input]) async {
      final args = [_probe, 'remote', install.project, https];
      final measured = await site.feed(input, 'python3', args);
      stdout.write('HTTPS $https: $measured');
    }

    await site.select(packaged: false);
    await site.up();
    await fromOutside('closed');
    await site.select();
    await site.up();
    final session = await install.signInAdmin();
    final headers = _bearer(await install.bearer());
    Map<String, Object?> alert(String name) =>
        _call(_hook, body: fixturePayload(name), headers: headers);
    await fromOutside('open', [
      [
        _call('/incidents', method: 'GET'),
        _call(
          '/rpc/incidentConsole/snapshot',
          headers: _bearer(session),
        ),
      ],
      session,
      [alert('Outside-1'), alert('Outside-2')],
    ]);

    // The guide's site for webhooks alone.
    await site.edit(
      RegExp(r'    location [^]*'),
      '    location /hooks/ { proxy_pass http://correlia:18082; }\n'
      '    location / { return 404; }\n}\n',
    );
    await install.checked(['restart', 'nginx']);
    expect(
      await site.statuses([
        _call('/incidents', method: 'GET'),
        _call('/assets/assets/config.json', method: 'GET'),
        _call('/v1/websocket', method: 'GET', headers: _upgrade),
        _call('/rpc/me/get'),
        alert('HooksOnly'),
      ]),
      [404, 404, 404, 404, 202],
    );

    await install.checked(['rm', '-sf', 'nginx']);
    await site.select(packaged: false);
    await site.up();
    await fromOutside('closed');
  }, timeout: _hangGuard);
}
