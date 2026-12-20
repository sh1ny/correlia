import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../../../correlia_server/tool/demo/test/browser/chrome.dart';
import 'install.dart';

const _hangGuard = Timeout(Duration(minutes: 10));

/// Waits until [tab] has an answered request to [port] on [host] whose
/// path is [path].
Future<TabRequest> _answered(
  ChromeTab tab,
  String host,
  int port,
  String path,
) async {
  late TabRequest found;
  await until(() async {
    for (final request in tab.requests) {
      if (request.url.host == host &&
          request.url.port == port &&
          request.url.path == path &&
          (request.status != null || request.failure != null) &&
          request.sentHeaders.isNotEmpty) {
        found = request;
        return true;
      }
    }
    return false;
  });
  return found;
}

/// Any first-admin token, in its one printed form.
final _tokenShape = RegExp(r'fa1\.[A-Za-z0-9_-]{43}');

void main() {
  test("PK32 the first admin's code arrives in the catcher", () async {
    final install = await EvaluationInstall.create();
    await install.start();
    // The catcher shares Correlia's private namespace and has no setting
    // that would deliver mail elsewhere.
    final config =
        jsonDecode(await install.checked(['config', '--format', 'json']))
            as Map<String, Object?>;
    final catcher =
        (config['services']! as Map<String, Object?>)['mailpit']!
            as Map<String, Object?>;
    expect(catcher['network_mode'], 'service:postgres');
    expect(jsonEncode(catcher), isNot(contains('relay')));

    final chrome = await Chrome.open(install.directory);
    addTearDown(chrome.close);
    final token = await install.firstAdminToken();
    const address = 'pk32-admin@evaluation.invalid';
    final console = await chrome.tab('http://127.0.0.1:18082/first-admin');
    await console.waitFor('Create the first admin');
    await console.type('Token from the server log', token);
    await console.type('Your email address', address);
    await console.press('Send me a code');
    await console.type('Code', await install.codeFor(address));
    await console.press('Create the admin');
    await console.waitFor('Sign out');
    final bundle = (await chrome.cookies()).singleWhere(
      (cookie) => cookie['domain'] == '127.0.0.1',
    );
    final name = bundle['name']! as String;

    // A native install's `localhost` session reaches the inbox, which shows
    // nothing without its password; this bundle's cookie does not.
    await chrome.setCookie('native_session', 'native-value');
    final unlocked = await chrome.tab();
    await unlocked.open('http://localhost:18025/api/v1/messages');
    final refused = await _answered(
      unlocked,
      'localhost',
      18025,
      '/api/v1/messages',
    );
    expect(refused.sentHeaders['cookie'], contains('native_session='));
    expect(refused.sentHeaders['cookie'], isNot(contains('$name=')));
    expect(refused.status, 401);

    // The address the docs never give sends this bundle's cookie.
    final wrongHost = await chrome.tab();
    await wrongHost.open('http://127.0.0.1:18025/');
    final sent = await _answered(wrongHost, '127.0.0.1', 18025, '/');
    expect(sent.sentHeaders['cookie'], contains('$name='));

    // The documented address, typed into the address bar and signed in to
    // the inbox: neither the navigation nor the page's own requests carry
    // this bundle's cookie.
    final [user, password] = install.inboxLogin().split(':');
    final inbox = await chrome.tab();
    await inbox.answerAuth(user, password);
    await inbox.open('http://localhost:18025/');
    final navigation = await _answered(inbox, 'localhost', 18025, '/');
    final listed = await _answered(
      inbox,
      'localhost',
      18025,
      '/api/v1/messages',
    );
    expect(listed.status, 200);
    expect(navigation.sentHeaders['cookie'] ?? '', isNot(contains('$name=')));
    final own = inbox.requests.where(
      (request) => request.url.port == 18025 && request != navigation,
    );
    expect(own, isNotEmpty);
    for (final request in own) {
      expect(
        request.sentHeaders['cookie'] ?? '',
        isNot(contains('$name=')),
        reason: '$request',
      );
    }
  }, timeout: _hangGuard);

  test('PK33 the inbox needs its password', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    const address = 'pk33-admin@evaluation.invalid';
    await install.signIn(address: address);
    final [user, _] = install.inboxLogin().split(':');
    for (final login in [null, '$user:wrong-password', 'other:password']) {
      // A separate local client with no cookie, as another program would be.
      final answer = await install.http(
        18025,
        '/api/v1/messages',
        host: 'localhost:18025',
        anonymous: true,
        basicAuth: login,
      );
      expect(answer.status, 401, reason: '$login');
      expect(answer.body, isNot(contains(address)));
      expect(answer.body, isNot(contains('"messages"')));
    }
    final allowed = await install.http(
      18025,
      '/api/v1/messages',
      host: 'localhost:18025',
      anonymous: true,
      basicAuth: install.inboxLogin(),
    );
    expect(allowed.status, 200);
    expect(allowed.body, contains(address));
  }, timeout: _hangGuard);

  test('PK34b the inbox is healthy without its password', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final running = await install.services();
    for (final service in [
      'postgres',
      'nats',
      'correlia',
      'inside-relay',
      'host-relay',
      'mailpit',
    ]) {
      expect(running[service]?['Health'], 'healthy', reason: service);
    }
    // Health checks read no mail and hold no inbox password.
    final config =
        jsonDecode(await install.checked(['config', '--format', 'json']))
            as Map<String, Object?>;
    final services = config['services']! as Map<String, Object?>;
    for (final service in ['mailpit', 'inside-relay', 'host-relay']) {
      final spec = jsonEncode(services[service]);
      final check = jsonEncode(
        (services[service]! as Map<String, Object?>)['healthcheck'],
      );
      expect(check, isNot(contains('/api/')), reason: service);
      expect(check, isNot(contains(inboxPasswordName)), reason: service);
      if (service != 'mailpit') {
        expect(spec, isNot(contains(inboxPasswordName)), reason: service);
      }
    }

    // A catcher that stops after the rest is healthy leaves the relays
    // healthy, and answers again once it is back, with no other restart.
    final started = {
      for (final MapEntry(:key, :value) in running.entries) key: value['ID'],
    };
    await install.checked(['stop', 'mailpit']);
    final down = await install
        .http(18025, '/', anonymous: true)
        .then((answer) => answer.status, onError: (_) => -1);
    expect(down, isNot(401));
    await install.health('host-relay', 'healthy');
    await install.health('inside-relay', 'healthy');
    expect(
      (await install.http(18080, '/startupz', anonymous: true)).status,
      200,
    );
    await install.checked(['start', 'mailpit']);
    await install.health('mailpit', 'healthy');
    final again = await install.http(18025, '/', anonymous: true);
    expect(again.status, 401);
    final after = await install.services();
    for (final service in ['postgres', 'nats', 'correlia', 'inside-relay']) {
      expect(after[service]?['ID'], started[service], reason: service);
    }
    await install.checked(['down']);

    // A catcher that cannot start fails the start by name, while Correlia
    // and both relays become healthy.
    await install.file('compose.broken-catcher.yaml').writeAsString('''
services:
  mailpit:
    command: [--listen, not-an-address]
''');
    final failed = await install.compose([
      '-f',
      'compose.yaml',
      '-f',
      'compose.broken-catcher.yaml',
      'up',
      '--wait',
    ]);
    expect(failed.exitCode, isNot(0));
    expect('${failed.stderr}', contains('mailpit'));
    // The start gives up on the catcher before the others finish starting.
    for (final service in ['correlia', 'inside-relay', 'host-relay']) {
      await install.health(service, 'healthy');
    }
  }, timeout: _hangGuard);

  test('PK34 the catcher is not running', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    await install.signIn();
    const address = 'pk34-viewer@evaluation.invalid';
    final invited = await install.http(
      18080,
      '/people/invite',
      payload: {'address': address, 'role': 'viewer'},
    );
    expect(invited.status, 200, reason: invited.body);
    await install.checked(['stop', 'mailpit']);
    final asked = await install.http(
      18080,
      '/signIn/requestCode',
      payload: {'address': address},
      anonymous: true,
    );
    expect(asked.status, 200);
    final failure = await install.observe(() async {
      final log = await install.checked(['logs', '--no-color', 'correlia']);
      return log.contains('Sign-in mail not sent') ? log : null;
    });
    expect(failure, isNot(contains(address)));
    await install.checked(['start', 'mailpit']);
    await install.health('mailpit', 'healthy');
    // The failed send still spent this minute's code; a minute later the
    // person may ask again.
    await install.sql(
      'UPDATE person SET "codeLastAt" = "codeLastAt" - '
      "interval '61 seconds' WHERE id = ${await install.personId(address)}",
    );
    final again = await install.http(
      18080,
      '/signIn/requestCode',
      payload: {'address': address},
      anonymous: true,
    );
    expect(again.status, 200);
    final entered = await install.http(
      18080,
      '/signIn/enterCode',
      payload: {'address': address, 'code': await install.codeFor(address)},
      anonymous: true,
    );
    expect(entered.status, 200, reason: entered.body);
  }, timeout: _hangGuard);

  test('PK35 no sign-in secret in the container logs', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    // The start made its own token; the log names the command instead.
    final started = await install.observe(() async {
      final log = await install.logs();
      return log.contains('Run `access first-admin-token`') ? log : null;
    });
    expect(_tokenShape.hasMatch(started), isFalse);
    final token = await install.firstAdminToken();
    const address = 'pk35-admin@evaluation.invalid';
    final asked = await install.http(
      18080,
      '/firstAdmin/requestCode',
      payload: {'token': token, 'address': address},
      anonymous: true,
    );
    expect(asked.status, 200);
    final code = await install.codeFor(address);
    final entered = await install.http(
      18080,
      '/firstAdmin/enterCode',
      payload: {'token': token, 'address': address, 'code': code},
      anonymous: true,
    );
    expect(entered.status, 200, reason: entered.body);
    final secret = entered.setCookie.single.split(';').first.split('=').last;
    final logs = await install.logs();
    // A positive control: the logs are read, and Correlia's start is in them.
    expect(logs, contains('correlia-1'));
    for (final value in [token, code, secret, ...install.privateValues()]) {
      expect(logs, isNot(contains(value)));
    }
    expect(_tokenShape.hasMatch(logs), isFalse);
  }, timeout: _hangGuard);

  test('PK35b a failed start keeps private inputs out of the logs', () async {
    final install = await EvaluationInstall.create();
    expect((await install.setup()).exitCode, 0);
    final values = install.privateValues();
    final inbox = install.file('.private/$inboxPasswordName');
    for (final missing in [false, true]) {
      if (missing) {
        await install.execute('chmod', ['600', inbox.path]);
        await inbox.delete();
      } else {
        await install.execute('chmod', ['000', inbox.path]);
      }
      final start = await install.compose(['up', '--wait']);
      if (missing) {
        // Compose checks the catcher's mount before any container starts
        // (D33), so the preflight never runs.
        await install.expectStoppedAtInboxMount(start);
      } else {
        expect(start.exitCode, isNot(0));
        final said = await install.checked([
          'logs',
          '--no-color',
          'preflight',
        ]);
        expect(said, contains(inboxPasswordName));
        expect(said, contains('./setup'));
      }
      final services = await install.services();
      for (final service in [
        'postgres',
        'nats',
        'correlia',
        'inside-relay',
        'host-relay',
        'mailpit',
      ]) {
        expect(services[service]?['State'], isNot('running'), reason: service);
        expect(services[service]?['ExitCode'] ?? 0, 0, reason: service);
      }
      final logs = await install.logs();
      for (final value in values) {
        expect(logs, isNot(contains(value)));
      }
      expect('${start.stdout}${start.stderr}', isNot(contains(values.first)));
      await install.checked(['down']);
    }
  }, timeout: _hangGuard);

  test('PK35c a service secret that does not match the key check', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    await install.checked(['down']);
    // Another valid secret in the private files: the database's key check
    // still holds the first one.
    final passwords = install.file('.private/passwords.yaml');
    final original = await passwords.readAsString();
    final other = base64Url
        .encode(List<int>.generate(32, (i) => (i * 7 + 3) % 256))
        .replaceAll('=', '');
    await passwords.writeAsString(
      original.replaceFirst(
        RegExp(r'serviceSecret: "[^"]+"'),
        'serviceSecret: "$other"',
      ),
    );
    final cold = await install.compose(['up', '--wait']);
    expect(cold.exitCode, isNot(0));
    expect('${cold.stderr}', contains('correlia'));
    final services = await install.services();
    for (final relay in ['inside-relay', 'host-relay']) {
      expect(services[relay]?['State'], isNot('running'), reason: relay);
    }
    for (final port in [18080, 18082, 18025]) {
      await expectLater(
        Socket.connect(InternetAddress.loopbackIPv4, port),
        throwsA(isA<SocketException>()),
        reason: '$port',
      );
    }
    expect(
      await install.checked(['logs', '--no-color', 'correlia']),
      contains('key check'),
    );
    var logs = await install.logs();
    for (final value in [...install.privateValues(), other]) {
      expect(logs, isNot(contains(value)));
    }
    await install.checked(['down']);
    await passwords.writeAsString(original);

    // A running stack whose key check is replaced by the flagged reset with
    // another secret keeps its relays; a person's call answers 503.
    await install.checked(['up', '--wait']);
    await install.signIn();
    expect(
      (await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
      )).status,
      200,
    );
    final reset = await install.compose([
      'run',
      '--rm',
      '--no-deps',
      '--entrypoint',
      '/bin/sh',
      'correlia',
      '-c',
      'set -eu; umask 077; '
          '/opt/correlia/evaluation stage /install /run/evaluation; '
          'sed -i "s|serviceSecret: \\"[^\\"]*\\"|serviceSecret: \\"$other\\"|" '
          '/run/evaluation/passwords.yaml; '
          'cd /opt/correlia; exec /opt/correlia/bin/main access '
          'end-all-sessions --accept-new-service-secret --mode development',
    ]);
    expect(reset.exitCode, 0, reason: '${reset.stderr}');
    final clock = Stopwatch()..start();
    await install.observe(() async {
      final answer = await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
      );
      return answer.status == 503 ? true : null;
    });
    expect(clock.elapsed, lessThan(const Duration(seconds: 12)));
    final after = await install.services();
    for (final relay in ['inside-relay', 'host-relay']) {
      expect(after[relay]?['State'], 'running', reason: relay);
    }
    logs = await install.logs();
    for (final value in [...install.privateValues(), other]) {
      expect(logs, isNot(contains(value)));
    }
  }, timeout: _hangGuard);
}
