@Tags(['db'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/feed/feed_runtime.dart';
import 'package:correlia_server/src/people/first_admin.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:correlia_server/src/people/sign_in_runtime.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../support/pod_fixture.dart';
import '../support/sign_in_fixture.dart';
import '../support/sign_in_process.dart';

const _admin = 'admin@example.test';
const _sam = 'sam@example.test';
const _places = 4;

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

  static Future<_Fixture> start() async {
    final pod = await PodFixture.create([]);
    addTearDown(pod.shutdown);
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

  /// Completes once sign-in work holds [places] places.
  Future<void> until(int places) async {
    while (SignInRuntime.active != places) {
      await Future<void>.delayed(Duration.zero);
    }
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

/// Runs [body] with one clock for the server and the test.
Future<void> _timed(Future<void> Function() body) => MovableClock().run(body);

void main() {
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
      await f.until(0);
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
      await f.until(0);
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
      const canary = 'synthetic-canary';
      await f.session.db.unsafeExecute(
        'CREATE FUNCTION refuse_commit() RETURNS trigger LANGUAGE plpgsql AS '
        "\$\$ BEGIN RAISE EXCEPTION '$canary'; END \$\$; "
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
        () => gate[0].completeError(StateError(canary)),
        gate[1].complete,
        gate[2].complete,
      ]) {
        expect(await f.full(), isTrue);
        end();
        await f.until(_places - 1);
        expect(await f.full(), isFalse);
        await askAndLeave(await invited());
      }
      expect(await f.full(), isTrue);
      for (var i = 3; i < gate.started; i++) {
        gate[i].complete();
      }
      await f.until(0);
      final requests = await f.session.db.unsafeQuery(
        'SELECT count(*) FROM '
        'serverpod_auth_idp_email_account_otp_login_request '
        "WHERE email LIKE 'uncommitted%'",
      );
      expect(requests.single.single, 0);

      // Neither do failures without a wait keep a place.
      f.mail.beforeSend = () => throw StateError(canary);
      for (var i = 0; i <= _places; i++) {
        expect((await f.askCode(await invited())).status, 200);
        await f.until(0);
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
      expect(await f.full(), isFalse);
      final log = f.logs.join('\n');
      expect(log, contains('A sign-in code request failed'));
      for (final private in [
        canary,
        '@example.test',
        for (final mail in f.mail.sent) mail.code,
      ]) {
        expect(log, isNot(contains(private)));
      }
    }),
  );
}
