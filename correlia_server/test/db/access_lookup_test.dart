import 'dart:convert';
import 'dart:math';

import 'package:correlia_server/src/access/access.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/serverpod_sql.dart';
import 'package:correlia_server/src/access/sign_out.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/person_access.dart' show testServiceSecret;

/// Wraps the database lookup and fails every call, counting them.
final class _FailingLookup implements SessionLookup {
  _FailingLookup(this.inner);

  final SessionLookup inner;
  var calls = 0;

  @override
  Future<SessionLookupResult> find(String cookieSecret) async {
    calls++;
    throw StateError('test lookup failure');
  }

  @override
  Future<void> touch(FoundSession session) async {
    calls++;
    throw StateError('test lookup failure');
  }
}

final class _Machines implements MachineCredentials {
  const _Machines();

  @override
  MachineCaller? resolve(String bearer) => bearer == 'incident-token'
      ? const MachineCaller('alpha', MachineScope.incident)
      : null;
}

/// Seeds a live viewer with one session and returns its cookie secret.
Future<String> _seedViewer(Session session) async {
  final random = Random.secure();
  final secret = List<int>.generate(32, (_) => random.nextInt(256));
  final handle = List<int>.generate(16, (_) => random.nextInt(256));
  final person = await session.db.unsafeQuery('''
    INSERT INTO person ("email","emailKey","emailSort","displayName","nameSort",
      "role","state","invitedAt","codeChallenge","codeHourCount")
    VALUES ('ma19@example.test','ma19@example.test','\\x'::bytea,NULL,
      '\\x'::bytea,'viewer','active',now(),0,0)
    RETURNING id
  ''');
  await session.db.unsafeExecute(
    '''
    INSERT INTO person_session ("personId","tokenDigest","handle","browser",
      "createdAt","lastUsedAt")
    VALUES (@person, @digest, @handle, 'Other on Other', now(), now())
  ''',
    parameters: QueryParameters.named({
      'person': person.single[0],
      'digest': sha256.convert(secret).bytes,
      'handle': base64Url.encode(handle).replaceAll('=', ''),
    }),
  );
  return 'cs1.${base64Url.encode(secret).replaceAll('=', '')}';
}

void main() {
  withServerpod(
    'MA19',
    testGroupTagsOverride: ['db'],
    (sessionBuilder, endpoints) {
      test('MA19 a failing lookup leaves other rules alone', () async {
        final session = sessionBuilder.build();
        final cookie = await _seedViewer(session);
        final lookup = _FailingLookup(
          DatabaseSessionLookup(
            transact: sessionTransact(session),
            log: (_) {},
          ),
        );

        Future<AccessOutcome> judge(
          String method, {
          String? bearer,
          bool local = false,
        }) => judgeCall(
          CallFacts(
            method: method,
            role: ProcessRole.api,
            ready: true,
            authorization: bearer == null
                ? const NoAuthorization()
                : BearerAuthorization(bearer),
            cookieSecret: cookie,
            sessionHeader: null,
            localAllowed: local,
          ),
          lookup: lookup,
          machines: const _Machines(),
          check: const RuleAccessCheck(),
        );

        for (final (method, bearer, local) in [
          ('incidentOperator.acknowledge', 'incident-token', false),
          ('ruleSimulator.simulate', null, true),
          ('signIn.requestCode', null, false),
        ]) {
          expect(
            await judge(method, bearer: bearer, local: local),
            isA<Proceed>(),
            reason: method,
          );
        }
        expect(lookup.calls, 0, reason: 'no allowed call read the session');

        for (final method in ['alertConsole.snapshot']) {
          expect(
            await judge(method),
            isA<Refusal>().having(
              (r) => r.answer,
              'answer',
              AccessAnswer.unavailable,
            ),
            reason: method,
          );
        }
        expect(lookup.calls, 1);

        // The sign-out reads its session in its own transaction, after the
        // shape check; when that read fails it answers 503.
        expect(
          await judge('signIn.signOut'),
          isA<Proceed>().having(
            (p) => p.caller,
            'caller',
            isA<SignOutCaller>(),
          ),
        );
        expect(lookup.calls, 1, reason: 'the sign-out rule reads no session');
        final signOut = SignOutService(
          transact: <T>(body) async =>
              TxRolledBack<T>(StateError('test lookup failure')),
          keys: AccessKeys.fromSecret(
            testServiceSecret,
            'http://localhost:8082',
          ),
          log: (_) {},
        );
        expect(
          await signOut.signOut(
            cookieSecret: cookie,
            expectedSession: 'AAAAAAAAAAAAAAAAAAAAAA',
            expectedInstallation: '0' * 32,
          ),
          isA<SignOutUnavailable>(),
        );
      });
    },
  );
}
