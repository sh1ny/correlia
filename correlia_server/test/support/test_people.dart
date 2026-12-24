import 'dart:async';

import 'package:correlia_client/correlia_client.dart';

import 'child_server.dart';
import 'smtp_receiver.dart';

/// One signed-in person: their session [token] and their stable [id].
typedef TestPerson = ({String token, UuidValue id});

/// The name operator records give a person.
extension TestPersonActor on TestPerson {
  /// Written out here, so a change of the stored form fails the tests.
  String get actor => 'person:$id';
}

/// A private mailbox and the people who sign in through it.
class TestPeople {
  /// Uses [mail] as the only mailbox.
  TestPeople(this.mail);

  /// The mailbox every server sends to.
  final SmtpReceiver mail;

  final _clients = <Client>[];
  String? _adminToken;

  /// The settings that make a server send its mail to [mail].
  Map<String, String> get smtp => {
    'CORRELIA_SMTP_PORT': '${mail.port}',
    'CORRELIA_SMTP_SENDER': 'correlia@example.test',
  };

  /// A client of [child], signed in when it has a session [token].
  Client client(ChildServer child, [String? token]) {
    final client = Client('http://127.0.0.1:${child.apiPort}/')
      ..authKeyProvider = token == null ? null : SessionBearer(token);
    _clients.add(client);
    return client;
  }

  /// The first-admin token [child] printed at startup.
  static Future<String> installerToken(ChildServer child) async {
    await child.waitForOutput(_installerToken);
    return _installerToken.firstMatch(child.output)![1]!;
  }

  /// Makes [email] the first admin and returns their session token.
  ///
  /// Every start before the claim replaces the installer token, so [child] is
  /// the server that started last.
  Future<String> claimAdmin(ChildServer child, String email) async {
    final token = await installerToken(child);
    final caller = client(child).firstAdmin;
    await caller.requestCode(token, email);
    final code = mail.codesFor(email).last;
    return _adminToken = (await caller.claim(token, email, code)).token;
  }

  /// Signs the invited [email] in and returns the session token.
  Future<String> signIn(ChildServer child, String email) async {
    final caller = client(child).codeSignIn;
    await caller.requestCode(email);
    return (await caller.signIn(email, mail.codesFor(email).last)).token;
  }

  /// The people calls of the first admin, claimed on [child] when nobody has.
  Future<EndpointPeople> admin(ChildServer child) async {
    final token = _adminToken ?? await claimAdmin(child, 'admin@example.test');
    return client(child, token).people;
  }

  /// Invites [name] with [role] and signs them in.
  Future<TestPerson> join(
    ChildServer child,
    String name, [
    PersonRole role = PersonRole.incidentOperator,
  ]) async {
    final email = '$name@example.test';
    await (await admin(child)).invite(email, role);
    final token = await signIn(child, email);
    return (token: token, id: (await client(child, token).me.get()).id);
  }

  /// A client of [child] whose person may only read.
  Future<Client> reader(ChildServer child) async =>
      client(child, (await join(child, 'reader', PersonRole.viewer)).token);

  /// Closes every client and the mailbox.
  Future<void> close() async {
    for (final client in _clients) {
      client.close();
    }
    await mail.close();
  }
}

final _installerToken = RegExp(r'First admin setup token: ([\w-]{43})');

/// Sends one session token with every call of a client.
final class SessionBearer implements ClientAuthKeyProvider {
  /// Sends [_token].
  const SessionBearer(this._token);

  final String _token;

  @override
  Future<String?> get authHeaderValue async => 'Bearer $_token';
}
