import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

final _bundlePath = Platform.environment['CORRELIA_EVAL_TEST_BUNDLE'];
final _jetStreamProbe = File(
  'evaluation/test/jetstream_probe.py',
).absolute.path;

/// The pinned Python image the probes run in.
const pythonImage =
    'python:3.13-alpine@sha256:8451adc2cf05f2fb0c76ef80e3a9f9b6866b1d20137f6d39e9dc955c41cb7f56';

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

/// The bundle's one console origin.
const consoleOrigin = 'http://127.0.0.1:18082';

/// The private file holding the inbox's `user:password` line.
const inboxPasswordName = 'inbox.password';

/// One test-owned Compose installation and its independent private inputs.
final class EvaluationInstall {
  EvaluationInstall._(this.directory);

  /// The isolated installation directory, without a development checkout.
  final Directory directory;

  /// The Compose name, also used to identify test-owned Docker resources.
  String get project =>
      directory.uri.pathSegments.reversed.skip(1).first.toLowerCase();

  /// Prepares an installation from the job's already built bundle.
  static Future<EvaluationInstall> create() async {
    final directory = await Directory.systemTemp.createTemp('correlia-m3c6-');
    final install = EvaluationInstall._(directory);
    addTearDown(() async {
      try {
        if (File('${directory.path}/compose.yaml').existsSync()) {
          await install.checked(['down', '-v', '--remove-orphans']);
        }
      } finally {
        await directory.delete(recursive: true);
      }
    });
    final bundle = _bundlePath;
    if (bundle == null) {
      throw StateError('Set CORRELIA_EVAL_TEST_BUNDLE to the checked bundle');
    }
    await install.copyBundle(bundle);
    return install;
  }

  /// Copies the unmodified Compose file for configuration-only checks.
  Future<void> copyShippedLayout(String path) =>
      File('$_bundlePath/compose.yaml').copy(file(path).path);

  /// Replaces shipped files, leaving the operator's files and project intact.
  Future<void> copyBundle(String bundle) async {
    for (final entity in Directory(bundle).listSync().whereType<File>()) {
      final name = entity.uri.pathSegments.last;
      if (name == 'compose.yaml') {
        final layout = (await entity.readAsString()).replaceFirst(
          RegExp(
            r'^x-evaluation-project: &evaluation-project [a-z0-9-]+$',
            multiLine: true,
          ),
          'x-evaluation-project: &evaluation-project $project',
        );
        await file(name).writeAsString(layout);
      } else if (name != 'correlia-image.tar' && !name.endsWith('.md')) {
        await entity.copy('${directory.path}/$name');
      }
    }
    expect((await execute('chmod', ['700', 'setup'])).exitCode, 0);
  }

  /// Returns an installation-relative file.
  File file(String name) => File('${directory.path}/$name');

  /// Runs [program] in the installation with the same project identity as Compose.
  Future<ProcessResult> execute(
    String program,
    List<String> args, {
    Map<String, String> environment = const {},
  }) => Process.run(
    program,
    args,
    workingDirectory: directory.path,
    environment: {...environment, 'COMPOSE_PROJECT_NAME': project},
  );

  /// Runs a Compose command against the owned stack.
  Future<ProcessResult> compose(List<String> args) =>
      execute('docker', ['compose', ...args]);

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

  /// Runs setup without exposing its contents in the arguments.
  Future<ProcessResult> setup() => execute('./setup', const []);

  /// Sets up and starts a clean evaluation project.
  Future<void> start() async {
    final generated = await setup();
    expect(generated.exitCode, 0, reason: '${generated.stderr}');
    await checked(['up', '--wait']);
  }

  /// Runs the fixture against only the owned broker inside its private namespace.
  Future<String> broker(List<String> args) async {
    final id = (await checked(['ps', '-q', 'postgres'])).trim();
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

  /// The session cookie (`name=value`) of the person [signIn] signed in,
  /// sent by [http] unless a call asks to be anonymous.
  String? session;

  /// Sends one local HTTP request and reads its status, body and any
  /// `Set-Cookie` values. The request carries [session] unless [anonymous]
  /// is set or [cookie] names another one.
  Future<({int status, String body, List<String> setCookie})> http(
    int port,
    String path, {
    Object? payload,
    String? host,
    String? origin,
    String? bearer,
    String? cookie,
    bool anonymous = false,
    String? basicAuth,
  }) async {
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final uri = Uri.http('127.0.0.1:$port', path);
      final request = payload == null
          ? await client.getUrl(uri)
          : await client.postUrl(uri);
      request.followRedirects = false;
      if (host != null) request.headers.host = host;
      final sent = anonymous ? null : cookie ?? session;
      // A cookie call names the console origin and the cookie mode, as the
      // console in a browser does.
      if (origin ?? (sent == null ? null : consoleOrigin) case final named?) {
        request.headers.set('Origin', named);
      }
      if (sent != null) {
        request.headers.set('Cookie', sent);
        request.headers.set('x-serverpod-auth-mode', 'cookie');
      }
      if (bearer != null) {
        request.headers.set('Authorization', 'Bearer $bearer');
      }
      if (basicAuth != null) {
        request.headers.set(
          'Authorization',
          'Basic ${base64Encode(utf8.encode(basicAuth))}',
        );
      }
      if (payload != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(payload));
      }
      final response = await request.close();
      return (
        status: response.statusCode,
        body: await response.transform(utf8.decoder).join(),
        setCookie: response.headers[HttpHeaders.setCookieHeader] ?? const [],
      );
    } finally {
      client.close(force: true);
    }
  }

  /// The inbox's `user:password` line from the private files.
  String inboxLogin() =>
      file('.private/$inboxPasswordName').readAsStringSync().trim();

  /// Runs the first-admin token command in the Correlia container, as the
  /// bundle's instructions do, and returns the token.
  Future<String> firstAdminToken() async {
    final output = await checked([
      'exec',
      '-T',
      'correlia',
      '/opt/correlia/bin/main',
      'access',
      'first-admin-token',
      '--mode',
      'development',
    ]);
    return RegExp(r'First-admin token: (\S+)').firstMatch(output)!.group(1)!;
  }

  final _readMail = <String>{};

  /// Reads the next unread code mailed to [address] from the catcher's
  /// inbox, signed in with the inbox password.
  Future<String> codeFor(
    String address, {
    Duration within = const Duration(minutes: 2),
  }) => observe(() async {
    final list = await http(
      18025,
      '/api/v1/messages',
      anonymous: true,
      basicAuth: inboxLogin(),
    );
    if (list.status != 200) return null;
    final messages = (jsonDecode(list.body) as Map)['messages'] as List;
    for (final message in messages.cast<Map<String, Object?>>().reversed) {
      final id = message['ID']! as String;
      final to = (message['To']! as List).cast<Map<String, Object?>>();
      if (_readMail.contains(id) || !to.any((t) => t['Address'] == address)) {
        continue;
      }
      final read = await http(
        18025,
        '/api/v1/message/$id',
        anonymous: true,
        basicAuth: inboxLogin(),
      );
      if (read.status != 200) return null;
      _readMail.add(id);
      final text = (jsonDecode(read.body) as Map)['Text']! as String;
      return RegExp(r'(?<!\d)\d{6}(?!\d)').firstMatch(text)!.group(0)!;
    }
    return null;
  }, within: within);

  /// Creates the first admin with a token from the token command and a
  /// code from the catcher, and keeps the session cookie in [session].
  Future<void> signIn({String address = 'admin@evaluation.invalid'}) async {
    final token = await firstAdminToken();
    final asked = await http(
      18080,
      '/firstAdmin/requestCode',
      payload: {'token': token, 'address': address},
      anonymous: true,
    );
    expect(asked.status, 200, reason: asked.body);
    final entered = await http(
      18080,
      '/firstAdmin/enterCode',
      payload: {
        'token': token,
        'address': address,
        'code': await codeFor(address),
      },
      anonymous: true,
    );
    expect(entered.status, 200, reason: entered.body);
    session = entered.setCookie.single.split(';').first;
    person = jsonDecode(entered.body) as Map<String, Object?>;
  }

  /// The signed-in person [signIn] or [signInWithCode] returned last.
  Map<String, Object?>? person;

  /// Signs [address] in through `signIn`, with a code from the catcher,
  /// and returns the session cookie, also kept in [session].
  ///
  /// A request inside the per-person limit is answered as usual but sends
  /// nothing, so the request is repeated until a code arrives.
  Future<String> signInWithCode(String address) async {
    final code = await observe(() async {
      final asked = await http(
        18080,
        '/signIn/requestCode',
        payload: {'address': address},
        anonymous: true,
      );
      expect(asked.status, 200, reason: asked.body);
      try {
        return await codeFor(address, within: const Duration(seconds: 15));
      } on StateError {
        return null;
      }
    }, within: const Duration(minutes: 4));
    final entered = await http(
      18080,
      '/signIn/enterCode',
      payload: {'address': address, 'code': code},
      anonymous: true,
    );
    expect(entered.status, 200, reason: entered.body);
    person = jsonDecode(entered.body) as Map<String, Object?>;
    return session = entered.setCookie.single.split(';').first;
  }

  /// The id of the person listed with [address].
  Future<int> personId(String address) async {
    final page = await http(
      18080,
      '/people/list',
      payload: {'limit': 100, 'addressPrefix': address},
    );
    expect(page.status, 200, reason: page.body);
    final people = ((jsonDecode(page.body) as Map)['people'] as List)
        .cast<Map<String, Object?>>();
    return people.singleWhere((p) => p['email'] == address)['personId']! as int;
  }

  /// Invites [address] as [role] with the current [session].
  Future<void> invite(String address, String role) async {
    final invited = await http(
      18080,
      '/people/invite',
      payload: {'address': address, 'role': role},
    );
    expect(invited.status, 200, reason: invited.body);
  }

  /// Waits for a committed observation, bounded by the test's hang guard.
  Future<T> observe<T>(
    Future<T?> Function() probe, {
    Duration within = const Duration(minutes: 2),
  }) async {
    final guard = Stopwatch()..start();
    while (guard.elapsed < within) {
      if (await probe() case final T value) return value;
      // These probes read separate processes. Yield until their next observation.
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError('The fixture did not produce the expected observation');
  }

  /// The services `docker compose ps` lists, with their state and health.
  Future<Map<String, Map<String, Object?>>> services() async {
    final rows = (await checked(['ps', '-a', '--format', 'json']))
        .trim()
        .split('\n')
        .where((line) => line.isNotEmpty)
        .map((line) => jsonDecode(line) as Map<String, Object?>);
    return {for (final row in rows) row['Service']! as String: row};
  }

  /// Expects [start] to have stopped at Compose's mount check because the
  /// inbox password file is missing (D33): Compose names the file, and no
  /// container of the project ever ran, the preflight included.
  Future<void> expectStoppedAtInboxMount(ProcessResult start) async {
    expect(start.exitCode, isNot(0));
    final said = '${start.stdout}${start.stderr}';
    expect(said, contains('bind source path does not exist'));
    expect(said, contains('.private/$inboxPasswordName'));
    final services = await this.services();
    expect(services, isNotEmpty);
    for (final MapEntry(key: service, value: row) in services.entries) {
      expect(row['State'], 'created', reason: service);
    }
  }

  /// Waits until the Compose service [service] reports [health].
  Future<void> health(String service, String health) => observe(
    () async => (await services())[service]?['Health'] == health ? true : null,
  );

  /// Every container log of the project, Correlia's included.
  Future<String> logs() => checked(['logs', '--no-color']);

  /// The values of every private file, which no log may hold.
  List<String> privateValues() => [
    for (final file in Directory(
      '${directory.path}/.private',
    ).listSync().whereType<File>())
      for (final line in file.readAsLinesSync())
        for (final part in line.split(RegExp(r'[\s:"{},]+')))
          if (part.length >= 20) part,
  ];

  /// Reads the stable names of the files created by setup.
  Map<String, String> privateFiles() => {
    for (final file in Directory(
      '${directory.path}/.private',
    ).listSync().whereType<File>())
      file.uri.pathSegments.last: base64Encode(file.readAsBytesSync()),
  };
}
