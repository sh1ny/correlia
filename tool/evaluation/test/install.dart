import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

final _bundlePath = Platform.environment['CORRELIA_EVAL_TEST_BUNDLE'];
final _jetStreamProbe = File(
  'evaluation/test/jetstream_probe.py',
).absolute.path;
final _browser = File('evaluation/test/browser.mjs').absolute.path;

/// The image of the test's own network clients.
const pythonImage =
    'python:3.13-alpine@sha256:2dafa4c95926379dcc636436837cce19e084c7c42cf65f141e011529febca06e';

/// The person every fixture claims as first admin.
const installer = 'installer@example.test';

/// The name that the example site and the test certificate carry.
const siteName = 'alerts.example.org';

const _mailpit =
    'axllent/mailpit:v1.35.1@sha256:1f1a10999bb1ff72519f4d2693b1e08d878dd90f3beeb6abb5ecf1889f960721';

/// Creates a test authority and one certificate for the mail server and site.
const _certificates =
    '''
openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 2 \\
  -subj '/CN=Correlia test authority' -addext 'keyUsage=critical,keyCertSign' 2>/dev/null
openssl req -newkey rsa:2048 -nodes -keyout server.key -out server.csr \\
  -subj /CN=smtp-test 2>/dev/null
printf 'subjectAltName=DNS:smtp-test,DNS:$siteName\\nauthorityKeyIdentifier=keyid\\n' > server.ext
openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial \\
  -days 2 -extfile server.ext -out server.pem 2>/dev/null
''';

/// Builds a synthetic Alertmanager firing or resolution.
Map<String, Object?> fixturePayload(
  String name, {
  DateTime? startsAt,
  DateTime? endsAt,
}) {
  final started = (startsAt ?? DateTime.now()).toUtc().toIso8601String();
  final status = endsAt == null ? 'firing' : 'resolved';
  final labels = {
    'alertname': name,
    'instance': 'fixture.invalid',
    'severity': 'critical',
  };
  return {
    'version': '4',
    'groupKey': 'fixture-$name',
    'status': status,
    'receiver': 'correlia',
    'groupLabels': {'alertname': name},
    'commonLabels': labels,
    'commonAnnotations': <String, String>{},
    'externalURL': 'http://127.0.0.1:19093',
    'alerts': [
      {
        'status': status,
        'labels': labels,
        'annotations': <String, String>{},
        'startsAt': started,
        'endsAt': endsAt?.toUtc().toIso8601String() ?? '0001-01-01T00:00:00Z',
        'generatorURL': '',
        'fingerprint': '1234567890abcdef',
      },
    ],
  };
}

/// Asks [server] for the live wake-ups and returns how it answers. With [held]
/// the subscription stays open and every later message goes there.
Future<String> subscribe(
  String server, {
  String? bearer,
  Map<String, String> headers = const {},
  HttpClient? client,
  List<String>? held,
}) async {
  final socket = await WebSocket.connect(
    '$server/v1/websocket',
    headers: headers,
    customClient: client,
  );
  final answer = Completer<String>();
  socket.cast<String>().listen(
    (message) =>
        answer.isCompleted ? held?.add(message) : answer.complete(message),
    onDone: () => answer.isCompleted ? null : answer.complete('null'),
  );
  if (held != null) addTearDown(socket.close);
  try {
    socket.add(
      jsonEncode({
        'type': 'omsc',
        'data': {
          'en': 'alertConsole',
          'm': 'wakeUps',
          'cid': '2f1f9d3e-6f0b-4a41-9f1a-3a3c1f2d5b60',
          'args': '{}',
          'is': <String>[],
          if (bearer != null) 'auth': 'Bearer $bearer',
          if (headers.containsKey('Cookie')) 'am': 'cookie',
        },
      }),
    );
    return switch (jsonDecode(await answer.future)) {
      {'type': 'omsr', 'data': {'res': final String response}} => response,
      final other => throw StateError('Unexpected answer: $other'),
    };
  } finally {
    if (held == null) await socket.close();
  }
}

/// One test-owned Compose installation and its independent private inputs.
final class EvaluationInstall {
  EvaluationInstall._(this.directory)
    : project = directory.uri.pathSegments.reversed.skip(1).first.toLowerCase();

  /// The isolated installation directory, without a development checkout.
  Directory directory;

  /// The Compose name, also used to identify test-owned Docker resources.
  final String project;

  /// The test's own second version, once [update] has switched to it.
  String? _secondImage;

  /// Prepares an installation from the job's extracted bundle, whose image is built.
  static Future<EvaluationInstall> create() async {
    final directory = await Directory.systemTemp.createTemp('correlia-m3c6-');
    final install = EvaluationInstall._(directory);
    addTearDown(() async {
      try {
        if (install.file('compose.yaml').existsSync()) {
          await install.checked(['down', '-v', '--remove-orphans']);
        }
      } finally {
        await install.reclaim(install.directory);
        await install.directory.delete(recursive: true);
        if (install._secondImage case final image?) {
          await install._docker(['image', 'rm', image]);
        }
      }
    });
    final bundle = _bundlePath;
    if (bundle == null) {
      throw StateError(
        'Set CORRELIA_EVAL_TEST_BUNDLE to the extracted bundle folder',
      );
    }
    await install.copyBundle(bundle);
    return install;
  }

  /// Replaces shipped files, leaving the operator's files and project intact.
  Future<void> copyBundle([String? bundle]) async {
    for (final entity in Directory(
      bundle ?? _bundlePath!,
    ).listSync().whereType<File>()) {
      final name = entity.uri.pathSegments.last;
      if (!name.endsWith('.md')) {
        await entity.copy('${directory.path}/$name');
      }
    }
  }

  /// The name of the image that the bundle runs.
  String get image =>
      _secondImage ??
      Platform.environment['CORRELIA_IMAGE'] ??
      RegExp(
        r'\$\{CORRELIA_IMAGE:-(.+)\}',
      ).firstMatch(file('compose.yaml').readAsStringSync())![1]!;

  /// Runs a shell [script] as [user] in a disposable container that sees only
  /// the private folder at [path].
  Future<String> _private(
    String script, {
    String path = '.private/server',
    String user = '10001:10001',
    List<String> args = const [],
    String input = '',
  }) async {
    return _docker([
      ...['run', '--rm', '-i', '--pull', 'never', '--network', 'none'],
      ...['--user', user, '--entrypoint', 'sh', '--workdir', '/private'],
      '--mount',
      'type=bind,source=${directory.path}/$path,target=/private',
      ...[image, '-euc', script, 'sh', ...args],
    ], input: input);
  }

  /// Runs [script] as root on the whole private folder.
  Future<String> privateFolder(String script, [List<String> args = const []]) =>
      _private(script, path: '.private', user: '0:0', args: args);

  /// Runs a Docker command and returns its successful output.
  Future<String> _docker(List<String> args, {String input = ''}) async {
    final docker = await Process.start('docker', args);
    final out = docker.stdout.transform(utf8.decoder).join();
    final err = docker.stderr.transform(utf8.decoder).join();
    docker.stdin.write(input);
    await docker.stdin.close();
    expect(await docker.exitCode, 0, reason: await err);
    return out;
  }

  /// Gives the private files in [folder] back to the test's user, so it can
  /// delete them.
  Future<void> reclaim(Directory folder) async {
    if (!Directory('${folder.path}/.private').existsSync()) return;
    final owner = await Process.run('stat', ['-c', '%u:%g', folder.path]);
    await _asRoot(
      {folder: '/folder'},
      r'chown -R "$1" /folder',
      ['${owner.stdout}'.trim()],
    );
  }

  /// Runs [script] as root in a container that sees only [folders].
  Future<String> _asRoot(
    Map<Directory, String> folders,
    String script, [
    List<String> args = const [],
  ]) => _docker([
    ...['run', '--rm', '--pull', 'never', '--network', 'none'],
    ...['--user', '0:0', '--entrypoint', 'sh'],
    for (final MapEntry(key: folder, value: target) in folders.entries) ...[
      '--mount',
      'type=bind,source=${folder.path},target=$target',
    ],
    ...[image, '-euc', script, 'sh', ...args],
  ]);

  /// Moves the stopped installation to a second version in a new folder, as
  /// the update guide does. The first version keeps its folder and its image.
  Future<void> update() async {
    final old = directory;
    final next = await Directory.systemTemp.createTemp('correlia-m3c6-');
    addTearDown(() async {
      await reclaim(old);
      await old.delete(recursive: true);
    });
    await _asRoot(
      {old: '/old', next: '/next'},
      r'''
for name in .env .private ingest.yaml nginx.conf tls; do
  if test -e "/old/$name"; then cp -a -- "/old/$name" /next/; fi
done
''',
    );
    final second = 'correlia:second-$project';
    await _docker([
      ...['build', '--tag', second, '-'],
    ], input: 'FROM $image\nLABEL org.correlia.test=second\n');
    directory = next;
    _secondImage = second;
    await copyBundle();
  }

  /// The ID of the image that [name] names.
  Future<String> imageId(String name) async =>
      (await _docker(['image', 'inspect', '--format', '{{.Id}}', name])).trim();

  /// The ID of the image that the server's container runs.
  Future<String> runningImage() async {
    final container = (await checked(['ps', '-q', 'correlia'])).trim();
    final args = ['inspect', '--format', '{{.Image}}', container];
    return (await _docker(args)).trim();
  }

  /// Reads the server's private file [name] as the server's user.
  Future<String> readServerFile(String name) =>
      _private(r'cat -- "$1"', args: [name]);

  /// Replaces the content of the server's private file [name] in place.
  Future<void> writeServerFile(String name, String content) =>
      _private(r'cat > "$1"', args: [name], input: content);

  /// The bearer that the bundled Alertmanager sends.
  Future<String> bearer() async =>
      (await file('.private/alertmanager.bearer').readAsString()).trim();

  /// Returns an installation-relative file.
  File file(String name) => File('${directory.path}/$name');

  /// Runs [program] in the installation with the same project identity as Compose.
  Future<ProcessResult> execute(
    String program,
    List<String> args, {
    Map<String, String> settings = const {},
  }) => Process.run(
    program,
    args,
    workingDirectory: directory.path,
    environment: {
      ...settings,
      'COMPOSE_PROJECT_NAME': project,
      'CORRELIA_IMAGE': ?_secondImage,
    },
  );

  /// Runs a Compose command against the owned stack.
  Future<ProcessResult> compose(
    List<String> args, {
    Map<String, String> settings = const {},
  }) => execute('docker', ['compose', ...args], settings: settings);

  /// Runs a Compose command and returns its successful output.
  Future<String> checked(List<String> args) async {
    final result = await compose(args);
    expect(
      result.exitCode,
      0,
      reason: 'docker compose $args: ${result.stderr}',
    );
    return '${result.stdout}';
  }

  /// Starts a stack whose app cannot become healthy, and gives up sooner than
  /// the shipped health check does.
  Future<ProcessResult> startDoomed() async {
    await file('compose.doomed.yaml').writeAsString('''
services:
  correlia:
    healthcheck: {retries: 5}
''');
    return compose([
      ...['-f', 'compose.yaml', '-f', 'compose.doomed.yaml'],
      ...['up', '--wait'],
    ]);
  }

  /// The service whose mailbox receives the codes.
  var mailbox = 'mail';

  /// The Compose files of the stack with that mailbox.
  var mailFiles = ['-f', 'compose.yaml', '-f', 'compose.mail.yaml'];

  /// Saves the installation's choice in `.env`. Later commands need no flags.
  Future<void> select(
    List<String> files, {
    String profiles = '',
    Map<String, String> settings = const {},
  }) async {
    mailFiles = [];
    await file('.env').writeAsString(
      [
        "COMPOSE_FILE='${files.join(':')}'\n",
        "COMPOSE_PROFILES='$profiles'\n",
        for (final MapEntry(:key, :value) in settings.entries)
          "$key='$value'\n",
      ].join(),
    );
  }

  /// Adds a mail server that requires TLS and a login, in
  /// `compose.fixture.yaml` under the profile `smtp-test`.
  Future<({Map<String, String> settings, String password})> smtpServer() async {
    final password = 'canary-$project';
    await file('.private/smtp.password').writeAsString('$password\n');
    await privateFolder(
      'chmod 600 smtp.password; chown 10001:10001 smtp.password',
    );
    await file('smtp-login').writeAsString('mailer:$password\n');
    final certificates = await execute('sh', ['-euc', _certificates]);
    expect(certificates.exitCode, 0, reason: '${certificates.stderr}');
    await file('compose.fixture.yaml').writeAsString('''
services:
  correlia:
    volumes: ['./ca.pem:/etc/ssl/certs/ca-certificates.crt:ro']
  smtp-test:
    image: $_mailpit
    profiles: [smtp-test]
    environment:
      MP_SMTP_TLS_CERT: /fixture/server.pem
      MP_SMTP_TLS_KEY: /fixture/server.key
      MP_SMTP_REQUIRE_STARTTLS: 'true'
      MP_SMTP_AUTH_FILE: /fixture/smtp-login
    volumes: ['.:/fixture:ro']
    healthcheck:
      test: [CMD, wget, -q, -O, /dev/null, 'http://127.0.0.1:8025/readyz']
      interval: 1s
''');
    mailbox = 'smtp-test';
    return (
      password: password,
      settings: const {
        'CORRELIA_SMTP_HOST': 'smtp-test',
        'CORRELIA_SMTP_PORT': '1025',
        'CORRELIA_SMTP_SENDER': 'correlia@example.test',
        'CORRELIA_SMTP_USERNAME': 'mailer',
      },
    );
  }

  /// Runs a Compose command against the stack with its mailbox.
  Future<String> withMail(List<String> args) =>
      checked([...mailFiles, ...args]);

  /// Asks for a sign-in code through [call] and reads it from the mailbox.
  Future<String> mailedCode(String call, Map<String, String> payload) =>
      codeAfter(payload['email']!, () async {
        final asked = await http(18080, '/$call/requestCode', payload: payload);
        expect(asked.status, 200, reason: asked.body);
      });

  Future<Map<String, Object?>> _mail(String path) async =>
      jsonDecode(
            await withMail([
              ...['exec', '-T', mailbox, 'wget', '-q', '-O', '-'],
              'http://127.0.0.1:8025/api/v1/$path',
            ]),
          )
          as Map<String, Object?>;

  /// Runs [ask], which must bring one message to [email], and returns the code
  /// in it once the server has saved that code.
  Future<String> codeAfter(String email, Future<void> Function() ask) async {
    Future<String> saved() => sql(
      'SELECT id FROM serverpod_auth_idp_email_account_otp_login_request '
      "WHERE email = '$email'",
    );
    Future<Object?> count() async => (await _mail('messages'))['total'];
    final (earlier, before) = ((await count())! as int, await saved());
    await ask();
    await observe(() async => await count() == earlier ? null : true);
    await observe(() async => {'', before}.contains(await saved()) ? null : 1);
    expect(await count(), earlier + 1);
    final message = await _mail('message/latest');
    expect(
      (message['To']! as List<Object?>).cast<Map<String, Object?>>().map(
        (to) => to['Address'],
      ),
      [email],
    );
    return RegExp(
      r'code is ([0-9]{6})\.',
    ).firstMatch(message['Text']! as String)![1]!;
  }

  /// Signs [email] in with a mailed code and returns the session token.
  Future<String> signIn(String email) async {
    final code = await mailedCode('codeSignIn', {'email': email});
    final signedIn = await http(
      18080,
      '/codeSignIn/signIn',
      payload: {'email': email, 'code': code},
    );
    expect(signedIn.status, 200, reason: signedIn.body);
    return (jsonDecode(signedIn.body) as Map<String, Object?>)['token']!
        as String;
  }

  /// Runs the shipped `dead-letters` recipe and types the mailed code.
  ///
  /// With [wrongCode] a different code is typed. The output must hold neither,
  /// nor a session token.
  Future<({int status, String out, String err})> deadLetters(
    String email,
    List<String> args, {
    bool wrongCode = false,
  }) async {
    late Process recipe;
    late Future<String> out;
    late Future<void> drained;
    final err = StringBuffer();
    final mailed = await codeAfter(email, () async {
      recipe = await Process.start('./dead-letters', [
        email,
        ...args,
      ], workingDirectory: directory.path);
      out = recipe.stdout.transform(utf8.decoder).join();
      final asked = Completer<void>();
      drained = recipe.stderr.transform(utf8.decoder).listen((text) {
        err.write(text);
        if (!asked.isCompleted && '$err'.contains('Code requested.\n')) {
          asked.complete();
        }
      }).asFuture<void>();
      await Future.any([asked.future, drained]);
      expect(asked.isCompleted, isTrue, reason: '$err');
    });
    final typed = wrongCode
        ? '${(int.parse(mailed) + 1) % 1000000}'.padLeft(6, '0')
        : mailed;
    recipe.stdin.writeln(typed);
    await recipe.stdin.close();
    await drained;
    final printed = '${await out}$err';
    expect(
      printed.contains(mailed) || printed.contains(typed),
      isFalse,
      reason: 'the recipe printed a code',
    );
    expect(
      printed.contains(RegExp(r'c2Fz[\w-]{20}')),
      isFalse,
      reason: 'the recipe printed a session token',
    );
    return (status: await recipe.exitCode, out: await out, err: '$err');
  }

  /// The newest setup token in the server log.
  Future<String> setupToken() async => RegExp(
    r'First admin setup token: ([\w-]{43})',
  ).allMatches(await checked(['logs', '--no-log-prefix', 'correlia'])).last[1]!;

  /// Makes [email] the first admin with the token from the server log.
  Future<void> claimAdmin(String email) async {
    final proof = {'token': await setupToken(), 'email': email};
    final code = await mailedCode('firstAdmin', proof);
    final claimed = await http(
      18080,
      '/firstAdmin/claim',
      payload: {...proof, 'code': code},
    );
    expect(claimed.status, 200, reason: claimed.body);
  }

  /// Makes [installer] the first admin of a stack started with its mailbox and
  /// returns the token of a new session.
  Future<String> signInAdmin() async {
    await claimAdmin(installer);
    return signIn(installer);
  }

  /// Signs [installer] in on the console page of a headless Chrome and returns
  /// what `browser.mjs` reports for [expected].
  Future<String> browse([String? expected]) async {
    final code = await mailedCode('codeSignIn', {'email': installer});
    final chrome = await Process.start('node', [
      _browser,
      '${directory.path}/chrome-${DateTime.now().microsecondsSinceEpoch}',
      ?expected,
    ], workingDirectory: directory.path);
    final out = chrome.stdout.transform(utf8.decoder).join();
    final err = chrome.stderr.transform(utf8.decoder).join();
    chrome.stdin.write(jsonEncode({'email': installer, 'code': code}));
    await chrome.stdin.close();
    expect(await chrome.exitCode, 0, reason: await err);
    return out;
  }

  /// Runs setup without exposing its contents in the arguments.
  Future<ProcessResult> setup() => execute('./setup', const []);

  /// Runs setup and requires that it succeeds.
  Future<void> prepare() async {
    final generated = await setup();
    expect(generated.exitCode, 0, reason: '${generated.stderr}');
  }

  /// Sets up and starts a clean project without mail.
  Future<void> start() async {
    await prepare();
    await checked(['up', '--wait']);
  }

  /// Starts a clean project with its mailbox and signs its first admin in.
  Future<String> startSignedIn() async {
    await prepare();
    await withMail(['up', '--wait']);
    return signInAdmin();
  }

  /// Runs the fixture against only the owned broker, inside its own namespace.
  Future<String> broker(List<String> args) async {
    final id = (await checked(['ps', '-q', 'nats'])).trim();
    expect(id, matches(RegExp(r'^[0-9a-f]{12,64}$')));
    final result = await execute('docker', [
      'run',
      '--rm',
      '--name',
      '$project-jetstream-probe',
      '--network',
      'container:$id',
      '--mount',
      'type=bind,source=$_jetStreamProbe,target=/probe.py,readonly',
      pythonImage,
      'python',
      '/probe.py',
      ...args,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return '${result.stdout}'.trim();
  }

  /// Runs fixture SQL in the project-owned PostgreSQL container.
  Future<String> sql(String statement) => checked([
    'exec',
    '-T',
    '--user',
    'postgres',
    'postgres',
    'psql',
    '-X',
    '-v',
    'ON_ERROR_STOP=1',
    '-At',
    '-U',
    'postgres',
    '-d',
    'correlia',
    '-c',
    statement,
  ]).then((output) => output.trim());

  /// Sends one local HTTP request and reads its status and body.
  Future<({int status, String body})> http(
    int port,
    String path, {
    Object? payload,
    String? host,
    String? origin,
    String? bearer,
    Map<String, String> headers = const {},
  }) async {
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final uri = Uri.http('127.0.0.1:$port', path);
      final request = payload == null
          ? await client.getUrl(uri)
          : await client.postUrl(uri);
      headers.forEach(request.headers.set);
      if (host != null) request.headers.host = host;
      if (origin != null) request.headers.set('Origin', origin);
      if (bearer != null) {
        request.headers.set('Authorization', 'Bearer $bearer');
      }
      if (payload != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(payload));
      }
      final response = await request.close();
      return (
        status: response.statusCode,
        body: await response.transform(utf8.decoder).join(),
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Waits for a committed observation, bounded by the test's hang guard.
  Future<T> observe<T>(Future<T?> Function() probe) async {
    final guard = Stopwatch()..start();
    while (guard.elapsed < const Duration(minutes: 2)) {
      if (await probe() case final T value) return value;
      // These probes read separate processes. Yield until their next observation.
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError('The fixture did not produce the expected observation');
  }

  /// The owner, mode and, for a file, content digest of each private path.
  Future<Map<String, String>> privateFiles() async {
    final uid = '${(await execute('stat', ['-c', '%u', '.'])).stdout}'.trim();
    final listing = await privateFolder(r'''
      find . -mindepth 1 | sort | while read -r path; do
        digest=
        if [ -f "$path" ]; then digest=$(sha256sum < "$path"); fi
        echo "${path#./} $(stat -c '%u %a' "$path") ${digest%% *}"
      done
    ''');
    return {
      for (final line in listing.trim().split('\n'))
        if (line.trim().split(' ') case [
          final name,
          final owner,
          ...final rest,
        ])
          name: [owner == uid ? 'installer' : owner, ...rest].join(' '),
    };
  }
}
