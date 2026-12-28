import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart';

import 'child_server.dart';
import 'output_process.dart';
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

  /// The session of the first admin, once [claimAdmin] has made one.
  String? adminToken;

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
    return adminToken = (await caller.claim(token, email, code)).token;
  }

  /// Runs [ask], which makes [child] mail the invited [email] a code, and
  /// returns that code once it can be used.
  ///
  /// The server answers before it sends the mail and saves the code after that.
  Future<String> codeAfter(
    ChildServer child,
    String email,
    Future<void> Function() ask,
  ) async {
    final pg = await outputConnection(child.database);
    Future<Object?> saved() async => (await pg.execute(
      Sql.named(
        'SELECT id::text FROM '
        'serverpod_auth_idp_email_account_otp_login_request '
        'WHERE email = @email',
      ),
      parameters: {'email': email},
    )).firstOrNull?.first;
    try {
      final earlier = (await saved(), mail.codesFor(email).length);
      await ask();
      final codes = await mail.waitForCodes(email, earlier.$2 + 1);
      while ({null, earlier.$1}.contains(await saved())) {}
      return codes.last;
    } finally {
      await pg.close();
    }
  }

  /// Asks [child] for a code for the invited [email] and returns it once it
  /// can be used.
  Future<String> mailedCode(ChildServer child, String email) => codeAfter(
    child,
    email,
    () => client(child).codeSignIn.requestCode(email),
  );

  /// Signs the invited [email] in and returns the session token.
  Future<String> signIn(ChildServer child, String email) async {
    final code = await mailedCode(child, email);
    return (await client(child).codeSignIn.signIn(email, code)).token;
  }

  /// The people calls of the first admin, claimed on [child] when nobody has.
  Future<EndpointPeople> admin(ChildServer child) async {
    final token = adminToken ?? await claimAdmin(child, 'admin@example.test');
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
