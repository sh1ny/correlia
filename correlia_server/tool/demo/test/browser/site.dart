import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../../../../test/support/access_process.dart';
import '../../../../test/support/child_server.dart';
import '../../../../test/support/incident_operator_process.dart';
import '../../../../test/support/person_access.dart';
import '../../../../test/support/test_smtp_server.dart';
import 'api_proxy.dart';
import 'chrome.dart';

export '../../../../test/support/access_process.dart';
export '../../../../test/support/child_server.dart';
export '../../../../test/support/incident_operator_process.dart'
    show OperatorProcess, operatorIncident, withOperatorProcess;
export '../../../../test/support/person_access.dart';
export '../../../../test/support/test_smtp_server.dart';
export 'api_proxy.dart';
export 'chrome.dart';

/// The mail sender every browser test's server uses.
const _sender = 'correlia@example.test';

Directory? _bundle;

/// The built console, made once per test file.
///
/// `CORRELIA_BROWSER_CONSOLE` names a bundle built beforehand; otherwise
/// this builds one with Flutter into a temporary folder the file's
/// teardown deletes.
Future<Directory> consoleBundle() async {
  if (_bundle case final Directory bundle) return bundle;
  final prebuilt = Platform.environment['CORRELIA_BROWSER_CONSOLE'];
  if (prebuilt != null && prebuilt.isNotEmpty) {
    return _bundle = Directory(prebuilt);
  }
  final scratch = Directory.systemTemp.createTempSync('correlia-browser-');
  final bundle = Directory(p.join(scratch.path, 'console'));
  final flutter = Directory(
    p.join(Directory.current.absolute.parent.path, 'correlia_flutter'),
  );
  final log = File(p.join(scratch.path, 'build.log'));
  final build = await Process.start('mise', [
    'exec',
    '--',
    'flutter',
    'build',
    'web',
    '--base-href',
    '/',
    '--output',
    bundle.path,
    '--dart-define=SERVER_URL=',
    '--no-web-resources-cdn',
  ], workingDirectory: flutter.path);
  final sink = log.openWrite();
  await Future.wait([
    build.stdout.pipe(sink),
    build.stderr.drain<void>(),
  ]);
  final code = await build.exitCode.timeout(const Duration(minutes: 10));
  if (code != 0) {
    fail('flutter build web exited $code: ${log.readAsStringSync()}');
  }
  return _bundle = bundle;
}

/// Deletes the bundle [consoleBundle] built, if it built one.
void deleteConsoleBundle() {
  final bundle = _bundle;
  _bundle = null;
  if (bundle == null) return;
  if (Platform.environment['CORRELIA_BROWSER_CONSOLE'] case final String s
      when s.isNotEmpty) {
    return;
  }
  bundle.parent.deleteSync(recursive: true);
}

/// One Correlia installation for a browser test: an api process serving
/// the built console, a mail catcher for its codes, its database and an
/// API proxy the browser's calls can pass through.
final class Site {
  Site._(this.operator, this.smtp, this.pg, this.proxy, this.files);

  final OperatorProcess operator;
  final TestSmtpServer smtp;
  final Connection pg;
  final ApiProxy proxy;
  final Directory files;
  late ChildServer api;
  final _overrides = <String, String>{};
  final _mailsRead = <int>{};

  /// Starts a site on [operator]'s database with any [overrides].
  static Future<Site> start(
    OperatorProcess operator, {
    Map<String, String> overrides = const {},
  }) async {
    final bundle = await consoleBundle();
    final smtp = await TestSmtpServer.start();
    addTearDown(smtp.close);
    final files = Directory.systemTemp.createTempSync('correlia-site-');
    addTearDown(() => _deleteFolder(files));
    final pg = await operator.connect();
    final proxy = await ApiProxy.start(0);
    addTearDown(proxy.close);
    final site = Site._(operator, smtp, pg, proxy, files);
    site._overrides.addAll({
      'CORRELIA_TEST_CONSOLE_DIR': bundle.path,
      'CORRELIA_TEST_SIGN_IN_MAIL': jsonEncode({
        'host': '127.0.0.1',
        'port': smtp.port,
        'sender': _sender,
        'security': 'none',
      }),
      ...overrides,
    });
    // An `all` process runs the pipeline too, so posted alerts reach the
    // lists.
    site.api = await operator.startAccess(
      role: 'all',
      overrides: site._overrides,
    );
    proxy.target = site.api.apiPort;
    return site;
  }

  /// Starts another api process of this installation with [overrides] on
  /// top of the site's own, and makes it the site's process.
  Future<ChildServer> restart({
    Map<String, String> overrides = const {},
    bool wait = true,
  }) async {
    if (!api.hasExited) await api.stop();
    api = await operator.startAccess(
      role: 'all',
      overrides: {..._overrides, ...overrides},
      wait: wait,
    );
    proxy.target = api.apiPort;
    return api;
  }

  /// The console origin the browser opens.
  String get origin => originOf(api);

  /// The console page at [path].
  String page([String path = '/']) => '$origin$path';

  /// The API address the console is told, which passes through the proxy.
  String get proxiedApi => 'http://localhost:${proxy.port}/';

  /// Opens a tab on [path] whose API calls go through the proxy.
  Future<ChromeTab> open(Chrome chrome, [String path = '/']) async {
    final tab = await chrome.tab();
    await tab.pointApiAt(proxiedApi);
    await tab.open(page(path));
    return tab;
  }

  /// Puts [person]'s session cookie in the browser, as a sign-in would.
  Future<void> holdSession(Chrome chrome, SeededPerson person) =>
      chrome.setCookie(sessionCookieName(), person.secret);

  /// The session cookie the browser holds now, if any.
  Future<String?> cookie(Chrome chrome) async {
    for (final cookie in await chrome.cookies()) {
      if (cookie['name'] == sessionCookieName()) {
        return cookie['value']! as String;
      }
    }
    return null;
  }

  /// The next code mailed to [address].
  Future<String> codeFor(String address) async {
    late String code;
    await until(() {
      // Mails to other people stay unread for their own wait.
      for (var i = 0; i < smtp.mails.length; i++) {
        final mail = smtp.mails[i];
        if (_mailsRead.contains(i)) continue;
        if (!mail.to.any((to) => to.contains(address))) continue;
        _mailsRead.add(i);
        code = RegExp(
          r'(?<!\d)\d{6}(?!\d)',
        ).firstMatch(mail.text)!.group(0)!;
        return true;
      }
      return false;
    }, describe: () async => 'a mail to $address');
    return code;
  }

  /// Signs in [address] on [tab], which shows the sign-in page.
  Future<void> signIn(ChromeTab tab, String address) async {
    await askCode(tab, address);
    await enterCode(tab, await codeFor(address));
  }

  /// Asks for a code for [address] on [tab]'s sign-in page.
  Future<void> askCode(ChromeTab tab, String address) async {
    await tab.type('Email address', address);
    await tab.press('Send me a code');
    await tab.waitFor('Code', exact: true);
  }

  /// Enters [code] on [tab]'s code step.
  Future<void> enterCode(ChromeTab tab, String code) async {
    await tab.type('Code', code);
    await tab.press('Sign in');
  }

  /// The state of session [sessionId]: `live` or `ended:<reason>`.
  Future<String> sessionState(int sessionId) => sessionStateOf(pg, sessionId);

  /// Live sessions of [personId].
  Future<int> liveSessions(int personId) async =>
      (await pg.execute(
            Sql.named(
              'SELECT count(*) FROM person_session '
              'WHERE "personId"=@id AND "endedAt" IS NULL',
            ),
            parameters: {'id': personId},
          )).single[0]!
          as int;

  /// Makes the incident and alert lists show a firing alert [name], posted
  /// to the webhook at [host].
  Future<void> alert(String name, {String host = '127.0.0.1'}) =>
      postAlert(api, name, host: host);
}

/// Opens a Chrome whose files live in [site]'s folder and that closes at
/// the test's end.
Future<Chrome> openChrome(Site site) async {
  final chrome = await Chrome.open(site.files);
  addTearDown(chrome.close);
  return chrome;
}

/// The person's lists show: the alert list holds [alert].
Future<void> showsList(ChromeTab tab, String alert) => tab.waitFor(alert);

/// Seeds an active person with [role] and no session.
Future<({int personId, String email})> seedAccount(
  Connection pg,
  String role,
) async {
  final person = await seedPerson(pg, role);
  await pg.execute(
    Sql.named('DELETE FROM person_session WHERE id=@id'),
    parameters: {'id': person.sessionId},
  );
  return (personId: person.personId, email: person.email);
}

/// Text only the sign-in page's address step shows.
const signInStep = 'Send me a code';

/// The sentence the console shows when browser storage is blocked.
const storageBlockedNotice =
    'This browser blocks storage for this page. The console cannot be used '
    'until storage is allowed.';

/// The note shown while a sign-out is pending and unconfirmed.
const notConfirmedNotice =
    'Sign-out is not confirmed yet. Correlia keeps trying, and this browser '
    'does not use that session meanwhile.';

/// The note shown when the pending sign-out lives only in the page.
const cannotRememberNotice =
    'Sign-out is not confirmed, and this browser cannot remember it. Keep '
    'this page open until Correlia confirms it.';

/// Opens [path] in a new tab of [site] as [person], whose cookie the
/// browser then holds, and waits until the signed-in bar names them.
Future<ChromeTab> openAs(
  Site site,
  Chrome chrome,
  SeededPerson person, {
  String path = '/alerts',
}) async {
  await site.holdSession(chrome, person);
  final tab = await site.open(chrome, path);
  await consoleAs(tab, person.email);
  return tab;
}

/// Waits until [tab] shows the console signed in as [email]: the shell
/// bar's `<email> · <Role>`. An address typed into a sign-in field does
/// not count.
Future<void> consoleAs(ChromeTab tab, String email) => tab.waitFor('$email · ');

/// Waits until [tab] has [count] open streams on a live connection.
Future<void> streamsOpen(ChromeTab tab, {int count = 2}) => until(
  () =>
      [
        for (final socket in tab.openSockets) ...socket.openAnswers,
      ].where((answer) => answer == 'success').length >=
      count,
  describe: () async =>
      'open streams; sockets: ${[for (final s in tab.sockets) s.frames]}',
);

/// Whether [request] was sent under [person]'s session: with their cookie
/// or naming their session handle.
bool underSession(TabRequest request, SeededPerson person) =>
    (request.sentHeaders['cookie'] ?? '').contains(person.secret) ||
    request.headers['correlia-session'] == person.handle ||
    (request.body ?? '').contains(person.handle);

/// The console's list reads among [requests].
List<TabRequest> listReads(Iterable<TabRequest> requests) => [
  for (final request in requests)
    if (request.endpoint case 'alertConsole' || 'incidentConsole') request,
];

/// A secret one recorded request may carry: [value] as its [field]
/// argument, for the request with Chrome's id [requestId].
typedef AllowedSecret = ({String requestId, String field, String value});

/// Runs [submit], which makes one intended submission to [path] and waits
/// for its answer, and returns the secrets its requests may carry: each
/// value of [fields] as that argument of each POST to [path] that [tab]
/// sent meanwhile, Chrome's own resends included.
///
/// Fails when the submission sent no such request. A later request, such
/// as one a Back or reload sends, gets no exemption.
Future<List<AllowedSecret>> submission(
  ChromeTab tab,
  String path,
  Map<String, String> fields,
  Future<void> Function() submit,
) async {
  final before = tab.requests.length;
  await submit();
  final sent = [
    for (final request in tab.requests.skip(before))
      if (request.method == 'POST' && request.url.path == path) request,
  ];
  expect(sent, isNotEmpty, reason: 'the submission sent no $path request');
  return [
    for (final request in sent)
      for (final MapEntry(key: field, :value) in fields.entries)
        (requestId: request.id, field: field, value: value),
  ];
}

/// The secret values a tab may hold only in its fields and in the
/// arguments [allowed] names, each on its own recorded request.
///
/// Every other part of those requests' bodies, and every other request,
/// is scanned like the rest of the page.
Future<void> holdsNoSecret(
  ChromeTab tab,
  List<String> secrets, {
  List<AllowedSecret> allowed = const [],
}) async {
  final surfaces = <String, String>{
    'address': '${await tab.address()}',
    'history': (await tab.historyUrls()).join('\n'),
    'history state': '${await tab.evaluate('JSON.stringify(history.state)')}',
    'localStorage': jsonEncode(await tab.storage()),
    'sessionStorage':
        '${await tab.evaluate('JSON.stringify(Object.entries(sessionStorage))')}',
    'fields': jsonEncode(await fieldValues(tab)),
    'semantics': [
      for (final node in await tab.nodes())
        '${node.name}|${node.value}|${node.description}',
    ].join('\n'),
    'console': tab.console.join('\n'),
  };
  for (final request in tab.requests) {
    surfaces['request ${request.id} url'] = '${request.url}';
    surfaces['request ${request.id} headers'] = jsonEncode({
      ...request.headers,
      ...request.sentHeaders,
    });
    surfaces['request ${request.id} body'] = _withoutAllowed(request, allowed);
  }
  for (final secret in secrets) {
    for (final MapEntry(:key, :value) in surfaces.entries) {
      expect(value, isNot(contains(secret)), reason: '$key holds a secret');
    }
  }
}

/// [request]'s body without the arguments [allowed] permits this request
/// to carry.
String _withoutAllowed(TabRequest request, List<AllowedSecret> allowed) {
  final body = request.body ?? '';
  final mine = [
    for (final entry in allowed)
      if (entry.requestId == request.id) entry,
  ];
  if (mine.isEmpty) return body;
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    return body;
  }
  if (decoded is! Map<String, Object?>) return body;
  final rest = {...decoded};
  for (final entry in mine) {
    if (rest[entry.field] == entry.value) rest.remove(entry.field);
  }
  return jsonEncode(rest);
}

/// The value of every text input in the page, shadow roots included.
Future<List<String>> fieldValues(ChromeTab tab) async {
  final values = await tab.evaluate('''
    (() => {
      const out = [];
      function walk(root) {
        for (const input of root.querySelectorAll("input, textarea")) {
          out.push(input.value);
        }
        for (const element of root.querySelectorAll("*")) {
          if (element.shadowRoot) walk(element.shadowRoot);
        }
      }
      walk(document);
      return out;
    })()
  ''');
  return [...(values! as List<Object?>).cast<String>()];
}

/// The focused input's attributes, shadow roots included.
Future<Map<String, String?>> focusedInput(ChromeTab tab) async {
  final value = await tab.evaluate('''
    (() => {
      let element = document.activeElement;
      while (element && element.shadowRoot && element.shadowRoot.activeElement) {
        element = element.shadowRoot.activeElement;
      }
      if (!element) return null;
      return {
        tag: element.tagName,
        autocomplete: element.getAttribute("autocomplete"),
        inputmode: element.getAttribute("inputmode"),
        value: element.value ?? null,
      };
    })()
  ''');
  return (value! as Map).cast<String, String?>();
}

/// Asks the installation for a first-admin token, as its operator does.
Future<String> firstAdminToken(Site site) async {
  final result = await runAccessCommand(site.operator, [
    'first-admin-token',
  ], origin: site.origin);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return RegExp(
    r'First-admin token: (\S+)',
  ).firstMatch('${result.stdout}')!.group(1)!;
}

/// Deletes [folder], retrying while Chrome's helper processes, which
/// outlive the browser process by a moment, still write to its profile.
Future<void> _deleteFolder(Directory folder) async {
  for (var attempt = 0; ; attempt++) {
    try {
      if (folder.existsSync()) folder.deleteSync(recursive: true);
      return;
    } on FileSystemException {
      if (attempt == 100) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}
