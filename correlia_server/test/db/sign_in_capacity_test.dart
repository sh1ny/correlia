@Tags(['db'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/feed/feed_runtime.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/ingest/ingress.dart';
import 'package:correlia_server/src/people/first_admin.dart';
import 'package:correlia_server/src/people/people.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:correlia_server/src/people/sign_in_runtime.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../support/ingest_schema.dart';
import '../support/pod_fixture.dart';
import '../support/secret_fixture.dart';
import '../support/sign_in_fixture.dart';
import '../support/sign_in_process.dart';
import 'ingest_config_test.dart' as ingest;
import 'ingress_http_test.dart';

const _admin = 'admin@example.test';
const _sam = 'sam@example.test';
const _places = 4;
const _canary = 'synthetic-canary';

/// A running server whose mail and clock the test controls.
final class _Fixture {
  _Fixture._(this._pod, this.session, this.mail, this.logs);

  final PodFixture _pod;

  /// The test's own session.
  final Session session;
  final RecordingMail mail;

  /// What the operator would read about sign-in.
  final List<String> logs;

  int get port => _pod.apiPort;
  Serverpod get pod => _pod.pod;

  /// Starts the server, after [mount] added its routes.
  static Future<_Fixture> start([void Function(Serverpod pod)? mount]) async {
    final pod = await PodFixture.create([]);
    addTearDown(pod.shutdown);
    mount?.call(pod.pod);
    final mail = RecordingMail();
    initializeSignIn(pod.pod, mail);
    final logs = <String>[];
    final (role, ready, log) = (
      FeedRuntime.role,
      SignInRuntime.ready,
      SignInRuntime.log,
    );
    addTearDown(() {
      FeedRuntime.role = role;
      SignInRuntime.ready = ready;
      SignInRuntime.log = log;
    });
    FeedRuntime.role = PodFixture.role;
    SignInRuntime.ready = () => pod.startup.isReady;
    SignInRuntime.log = logs.add;
    await pod.start();
    final session = await pod.pod.createSession(enableLogging: false);
    addTearDown(session.close);
    return _Fixture._(pod, session, mail, logs);
  }

  Future<RawReply> call(String path, Map<String, Object?> body) =>
      postRaw(port, path, body);

  Future<RawReply> askCode(String email) =>
      call('codeSignIn/requestCode', {'email': email});

  /// Whether every place is taken: a wrong installer token is then not read.
  Future<bool> full() async {
    final reply = await call('firstAdmin/requestCode', {
      'token': 'wrong',
      'email': _admin,
    });
    if (reply.body.contains('SignInRefusedException')) return false;
    expect(reply.body, contains('ConsoleAccessDeniedException'));
    return true;
  }

  /// Everything a code request or an attempt changes.
  Future<String> proof() async =>
      '${(await session.db.unsafeQuery('''
        SELECT (SELECT json_agg(r ORDER BY id)
                FROM serverpod_auth_idp_email_account_otp_login_request r)::text,
               (SELECT json_agg(r ORDER BY id)
                FROM serverpod_auth_idp_secret_challenge r)::text,
               (SELECT json_agg(r ORDER BY id)
                FROM serverpod_auth_idp_rate_limited_request_attempt r)::text,
               (SELECT count(*) FROM serverpod_auth_core_session)
        ''')).single.toList()}';

  /// Runs [body] while no call can read people or the setup, and lets the
  /// waiting ones go afterwards.
  Future<void> withPeopleLocked(Future<void> Function() body) =>
      session.db.transaction((tx) async {
        await session.db.unsafeSimpleExecute(
          'LOCK TABLE person, first_admin_setup IN ACCESS EXCLUSIVE MODE',
          transaction: tx,
        );
        await body();
      });

  /// The database connections that wait for another one.
  Future<int> blocked() async =>
      (await session.db.unsafeQuery(
            'SELECT count(*) FROM pg_stat_activity WHERE '
            'datname = current_database() AND '
            'cardinality(pg_blocking_pids(pid)) > 0',
          )).single.single!
          as int;

  /// The reply of [call], which must come without a look at the locked people.
  Future<RawReply> unblocked(Future<RawReply> call) async {
    RawReply? reply;
    call.then<void>((value) => reply = value).ignore();
    while (reply == null) {
      expect(await blocked(), _places, reason: 'a fifth call was let in');
    }
    return reply!;
  }
}

/// Holds every delivery until the test decides its result.
final class _Gate {
  _Gate(RecordingMail mail) {
    mail.beforeSend = () async {
      final delivery = Completer<void>();
      _held.add(delivery);
      _arrived.add(null);
      return _over ? null : delivery.future;
    };
    // A failed test must not leave the server waiting for its mail.
    addTearDown(() {
      _over = true;
      for (final delivery in _held) {
        if (!delivery.isCompleted) delivery.complete();
      }
    });
  }

  var _over = false;

  final _held = <Completer<void>>[];
  final _arrived = StreamController<void>.broadcast(sync: true);

  /// The deliveries that started, finished ones included.
  int get started => _held.length;

  /// Completes once [count] deliveries started, finished ones included.
  Future<void> waitFor(int count) async {
    while (_held.length < count) {
      await _arrived.stream.first;
    }
    expect(_held, hasLength(count));
  }

  Completer<void> operator [](int index) => _held[index];
}

/// Holds what a server started under [run] puts off to a later event.
final class _Later {
  List<void Function()>? _held;

  T run<T>(T Function() body) => runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (_, parent, zone, delay, work) => parent.createTimer(
        zone,
        delay,
        _held == null || delay > Duration.zero ? work : () => _held!.add(work),
      ),
    ),
  );

  void hold() => _held = [];

  /// How much is held.
  int get count => _held!.length;

  void release() {
    final held = _held!;
    _held = null;
    for (final work in held) {
      work();
    }
  }
}

/// A caller of [_real] whose server cannot open or cannot close a session.
final class _BrokenCaller implements Session {
  _BrokenCaller(this._real, this._closing);

  final Session _real;

  /// Ends the session's cleanup, or null when no session opens.
  final Future<void>? _closing;

  @override
  Request? get request => _real.request;

  @override
  Serverpod get serverpod => _BrokenPod(_real.serverpod, _closing);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _BrokenPod implements Serverpod {
  _BrokenPod(this._real, this._closing);

  final Serverpod _real;
  final Future<void>? _closing;

  @override
  String get runMode => _real.runMode;

  @override
  ServerpodConfig get config => _real.config;

  @override
  Future<T> withSession<T>(
    Future<T> Function(Session session) callback, {
    bool enableLogging = true,
  }) async {
    final closing = _closing;
    if (closing == null) throw StateError(_canary);
    final result = await _real.withSession(
      callback,
      enableLogging: enableLogging,
    );
    await closing;
    return result;
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Runs [body] with one clock for the server and the test.
Future<void> _timed(Future<void> Function() body) => MovableClock().run(body);

void main() {
  test(
    'twelve invitees leave room for a real alert',
    () => _timed(() async {
      late IngressSubsystem ingress;
      final f = await _Fixture.start((pod) {
        ingress = IngressSubsystem(
          pod: pod,
          bootstrap: ingressInput,
          ready: () => true,
          log: (_) {},
        )..mountRoutes(IngressHost(pod.webServer));
      });
      await initializeIngestSchema(f.session);
      await IngestConfigRepository(
        f.session,
        secretStore: testSecretStore,
      ).publish(ingressInput());
      await ingress.start();
      addTearDown(ingress.stop);
      Future<Object?> receipts() async => (await f.session.db.unsafeQuery(
        'SELECT count(*) FROM raw_inbox',
      )).single.single;
      final invitees = [for (var i = 0; i < 12; i++) 'person$i@example.test'];
      for (final email in invitees) {
        await addPerson(f.session, email);
      }
      expect(await receipts(), 0);

      final gate = _Gate(f.mail);
      final replies = await Future.wait(
        invitees.take(_places).map(f.askCode),
      );
      await gate.waitFor(_places);
      replies.addAll(await Future.wait(invitees.skip(_places).map(f.askCode)));
      for (final reply in replies) {
        expect((reply.status, reply.body), (200, replies.first.body));
      }
      expect(SignInRuntime.active, _places);
      final alert = await postRaw(
        f.pod.webServer.port!,
        'hooks/alertmanager/${ingest.sourceId}',
        {},
        headers: {'authorization': 'Bearer ${ingest.token(1)}'},
      );
      expect(alert.status, 202);
      expect(await receipts(), 1);
      expect((SignInRuntime.active, gate.started), (_places, _places));
      expect(f.mail.sent, isEmpty);

      f.mail.beforeSend = null;
      for (var i = 0; i < _places; i++) {
        gate[i].complete();
      }
      await signInWork();
      expect(
        f.mail.sent.map((mail) => mail.address),
        unorderedEquals(invitees.take(_places)),
      );
      await f.askCode(invitees.last);
      await signInWork();
      final signedIn = await f.call('codeSignIn/signIn', {
        'email': invitees.last,
        'code': f.mail.codeFor(invitees.last),
      });
      expect(signedIn.status, 200);
    }),
  );

  test(
    'equal wire replies precede lookup and membership at lookup wins',
    () => _timed(() async {
      final later = _Later();
      final f = await later.run(_Fixture.start);
      const removed = 'removed@example.test';
      final admin = await addPerson(f.session, _admin, role: .admin);
      f.session.updateAuthenticated(
        AuthenticationInfo(admin.authUserId.uuid, {}, authId: 'test'),
      );
      await addPerson(f.session, _sam);
      await addPerson(f.session, removed);
      final before = await f.proof();
      Future<void> equalReplies(List<String> emails) async {
        final replies = await Future.wait(emails.map(f.askCode));
        for (final reply in replies) {
          expect((reply.status, reply.body), (200, replies.first.body));
          expect(reply.headers['set-cookie'], isNull);
        }
      }

      later.hold();
      const stranger = 'stranger@example.test';
      await equalReplies([_sam, removed, stranger, '$_sam, $stranger']);
      expect(SignInRuntime.active, _places);
      expect(later.count, _places);
      expect(f.mail.sent, isEmpty);
      expect(await f.proof(), before);
      await People.remove(f.session, removed);
      later.release();
      await signInWork();
      expect(f.mail.sent.single.address, _sam);
      final proof = {'email': _sam, 'code': f.mail.codeFor(_sam)};
      expect((await f.call('codeSignIn/signIn', proof)).status, 200);
      expect((await f.call('codeSignIn/signIn', proof)).status, isNot(200));
      expect(f.logs, isEmpty);

      // The same order without a hold: every reply comes while the lookup
      // still waits for the people table.
      await f.withPeopleLocked(() async {
        await equalReplies([_sam, stranger]);
        await waitForBlocked(f.session, 2);
        expect(f.mail.sent, hasLength(1));
      });
      await signInWork();
      expect(f.mail.sent, hasLength(2));

      // A crowd for a person whom another call holds gives up without waiting.
      await f.session.db.transaction((tx) async {
        await f.session.db.unsafeQuery(
          'SELECT id FROM person FOR UPDATE',
          transaction: tx,
        );
        await equalReplies([for (var i = 0; i < 30; i++) _sam]);
        await signInWork();
      });
      expect(f.mail.sent, hasLength(2));
    }),
  );

  test(
    'both endpoints and every dispatch form share four places',
    () => _timed(() async {
      final f = await _Fixture.start();
      const other = 'other@example.test';
      final token = (await FirstAdmin.newToken(f.session))!;
      await addPerson(f.session, _sam);
      await addPerson(f.session, other);
      final normal = await f.askCode(_sam);
      expect(normal.status, 200);
      await f.call('firstAdmin/requestCode', {'token': token, 'email': _admin});
      await signInWork();
      final fifth = [
        ('codeSignIn', 'requestCode', {'email': _sam}, null),
        (
          'codeSignIn',
          'signIn',
          {'email': _sam, 'code': f.mail.codeFor(_sam)},
          'SignInRefusedException',
        ),
        (
          'firstAdmin',
          'requestCode',
          {'token': token, 'email': _admin},
          'ConsoleAccessDeniedException',
        ),
        (
          'firstAdmin',
          'claim',
          {'token': token, 'email': _admin, 'code': f.mail.codeFor(_admin)},
          'SignInRefusedException',
        ),
      ];
      final before = await f.proof();
      final sent = f.mail.sent.length;

      late Future<List<RawReply>> held;
      await f.withPeopleLocked(() async {
        const proof = {'token': 'wrong', 'email': _admin, 'code': '000000'};
        held = Future.wait([
          f.askCode(other),
          f.call('codeSignIn/signIn', proof),
          f.call('firstAdmin/requestCode', proof),
          f.call('firstAdmin/claim', proof),
        ]);
        await waitForBlocked(f.session, _places);
        for (final (endpoint, method, arguments, refusal) in fifth) {
          for (final (form, call) in [
            ('path', f.call('$endpoint/$method', arguments)),
            (
              'query',
              f.call(
                '${Uri(
                  path: endpoint,
                  queryParameters: {'method': method, ...arguments},
                )}',
                {},
              ),
            ),
            ('body', f.call(endpoint, {'method': method, ...arguments})),
          ]) {
            final reason = '$endpoint.$method by $form';
            final reply = await f.unblocked(call);
            if (refusal == null) {
              expect(reply.status, normal.status, reason: reason);
              expect(reply.body, normal.body, reason: reason);
            } else {
              expect(reply.status, isNot(200), reason: reason);
              expect(reply.body, contains(refusal), reason: reason);
              expect(reply.body, isNot(contains('server_starting')));
            }
            expect(reply.headers['set-cookie'], isNull, reason: reason);
          }
        }
        expect(await f.blocked(), _places);
        expect(f.mail.sent, hasLength(sent));
        expect(await f.proof(), before);
      });
      await held;
      await signInWork();
      expect(f.mail.sent.skip(sent).map((mail) => mail.address), [other]);

      // The refused calls spent nothing: the same proof works now.
      for (final (endpoint, method, arguments, _) in [fifth[1], fifth[3]]) {
        final retry = await f.call('$endpoint/$method', arguments);
        expect(retry.status, 200, reason: endpoint);
      }
    }),
  );

  test(
    'disconnect and failures return exactly one place after cleanup',
    () => _timed(() async {
      final f = await _Fixture.start();
      await f.session.db.unsafeExecute(
        'CREATE FUNCTION refuse_commit() RETURNS trigger LANGUAGE plpgsql AS '
        "\$\$ BEGIN RAISE EXCEPTION '$_canary'; END \$\$; "
        'CREATE CONSTRAINT TRIGGER refuse_commit AFTER INSERT ON '
        'serverpod_auth_idp_email_account_otp_login_request '
        'DEFERRABLE INITIALLY DEFERRED FOR EACH ROW '
        "WHEN (NEW.email LIKE 'uncommitted%') "
        'EXECUTE FUNCTION refuse_commit()',
      );
      var people = 0;
      Future<String> invited([String name = 'person']) async {
        final email = '$name${people++}@example.test';
        await addPerson(f.session, email);
        return email;
      }

      // Every caller leaves while the mail server still has the message.
      final gate = _Gate(f.mail);
      Future<void> askAndLeave(String email) async {
        final body = jsonEncode({'email': email});
        final started = gate.started;
        final caller = await Socket.connect(
          InternetAddress.loopbackIPv4,
          f.port,
        );
        caller
          ..done.ignore()
          ..write(
            'POST /codeSignIn/requestCode HTTP/1.1\r\n'
            'Host: 127.0.0.1:${f.port}\r\n'
            'Content-Type: application/json\r\n'
            'Content-Length: ${body.length}\r\n\r\n$body',
          );
        await caller.flush();
        await gate.waitFor(started + 1);
        caller.destroy();
      }

      final uncommitted = await invited('uncommitted');
      for (final email in [
        await invited(),
        uncommitted,
        await invited(),
        await invited(),
      ]) {
        await askAndLeave(email);
      }

      // Each end frees its own place, and only then.
      for (final end in [
        () => gate[0].completeError(StateError(_canary)),
        gate[1].complete,
        gate[2].complete,
      ]) {
        expect(await f.full(), isTrue);
        end();
        await signInWork(_places - 1);
        expect(await f.full(), isFalse);
        await askAndLeave(await invited());
      }
      expect(await f.full(), isTrue);
      for (var i = 3; i < gate.started; i++) {
        gate[i].complete();
      }
      await signInWork();
      final requests = await f.session.db.unsafeQuery(
        'SELECT count(*) FROM '
        'serverpod_auth_idp_email_account_otp_login_request '
        "WHERE email LIKE 'uncommitted%'",
      );
      expect(requests.single.single, 0);

      // Neither do failures without a wait keep a place.
      f.mail.beforeSend = () => throw StateError(_canary);
      for (var i = 0; i <= _places; i++) {
        expect((await f.askCode(await invited())).status, 200);
        await signInWork();
      }
      for (var i = 0; i <= _places; i++) {
        await expectLater(
          SignInRuntime.admit<void>(
            StateError('full'),
            () => throw const FormatException(),
          ),
          throwsFormatException,
        );
      }

      // Nor does a session that cannot open or fails while it closes.
      f.mail.beforeSend = null;
      final methods =
          f.pod.endpoints.connectors['codeSignIn']!.methodConnectors;
      final method = methods['requestCode']! as MethodConnector;
      for (final closing in [null, Completer<void>()]) {
        closing?.future.ignore();
        methods['requestCode'] = MethodConnector(
          name: method.name,
          params: method.params,
          returnsVoid: method.returnsVoid,
          call: (session, params) =>
              method.call(_BrokenCaller(session, closing?.future), params),
        );
        final failures = f.logs.length;
        final sent = f.mail.sent.length;
        expect((await f.askCode(await invited())).status, 200);
        if (closing != null) {
          while (f.mail.sent.length == sent) {
            await Future<void>.delayed(Duration.zero);
          }
          expect(SignInRuntime.active, 1);
          closing.completeError(StateError(_canary));
        }
        await signInWork();
        expect(f.logs, hasLength(failures + 1));
      }
      expect(await f.full(), isFalse);
      final log = f.logs.join('\n');
      expect(log, contains('A sign-in code request failed'));
      for (final private in [
        _canary,
        '@example.test',
        for (final mail in f.mail.sent) mail.code,
      ]) {
        expect(log, isNot(contains(private)));
      }
    }),
  );
}
