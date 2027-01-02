import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';
import 'package:serverpod_auth_idp_server/providers/email.dart';

import '../generated/protocol.dart';
import 'people.dart';
import 'sign_in_mail.dart';
import 'sign_in_runtime.dart';

/// Sets up emailed codes and browser sessions on [pod], before it serves.
///
/// Replaces the pod's authentication handler with the module's. Throws when a
/// private hashing value is missing from the passwords file.
void initializeSignIn(Serverpod pod, SignInMail mail) =>
    pod.initializeAuthServices(
      tokenManagerBuilders: [
        ServerSideSessionsConfigFromPasswords(
          defaultSessionLifetime: const Duration(days: 7),
          defaultSessionInactivityTimeout: const Duration(hours: 12),
        ),
      ],
      identityProviderBuilders: [
        EmailIdpConfigFromPasswords(
          otpLoginVerificationCodeLifetime: const Duration(minutes: 10),
          otpLoginVerificationCodeAllowedAttempts: 5,
          maxOtpLoginAttempts: const RateLimit(
            maxAttempts: 5,
            timeframe: Duration(hours: 1),
          ),
          sendOtpLoginVerificationCode:
              (
                session, {
                required email,
                required otpLoginRequestId,
                required verificationCode,
                required transaction,
              }) async {
                if (!await _admitted(session, email, transaction)) {
                  throw StateError('A code was requested without admission');
                }
                try {
                  await mail.sendCode(email, verificationCode);
                } on SignInMailFailure catch (failure) {
                  SignInRuntime.log('Could not send a sign-in code: $failure');
                  rethrow;
                }
              },
        ),
      ],
    );

/// Whether [email] belongs to an active person or to the first-admin claim in
/// progress. The module itself would mail a code to anyone.
Future<bool> _admitted(
  Session session,
  String email,
  Transaction? transaction,
) async =>
    await PersonRow.db.count(
          session,
          where: (t) => t.email.equals(email) & t.active.equals(true),
          transaction: transaction,
        ) >
        0 ||
    await FirstAdminSetupRow.db.count(
          session,
          where: (t) => t.pendingEmail.equals(email) & t.claimed.equals(false),
          transaction: transaction,
        ) >
        0;

/// The calls Correlia answers, by module and endpoint.
///
/// Anything else is refused to everyone, admins included. To add a call,
/// choose its minimum role, check that role in the endpoint and list the call
/// here (ADR 0048).
const _calls = {
  ('', 'alertConsole'): {'snapshot', 'feed'},
  ('', 'codeSignIn'): {'requestCode', 'signIn'},
  ('', 'deadLetter'): {'list', 'status', 'replay', 'replayBatch'},
  ('', 'firstAdmin'): {'requestCode', 'claim'},
  ('', 'icinga2Stream'): {'status'},
  ('', 'incidentConsole'): {
    'snapshot',
    'feed',
    'choices',
    'members',
    'refresh',
    'saveView',
    'removeView',
  },
  ('', 'incidentOperator'): {
    'acknowledge',
    'unacknowledge',
    'close',
    'merge',
    'split',
    'link',
    'addNote',
    'listNotes',
  },
  ('', 'mappingPreview'): {'preview'},
  ('', 'me'): {'get'},
  ('', 'people'): {'invite', 'changeRole', 'remove'},
  ('', 'ruleSimulator'): {'simulate'},
  ('', 'teams'): {'create', 'rename', 'search', 'listMembers', 'setMember'},
  (_core, 'status'): {_signOut},
};

/// The live views Correlia offers, by module and endpoint.
const _streams = {
  ('', 'alertConsole'): {'wakeUps'},
};

const _core = 'serverpod_auth_core';
const _signOut = 'signOutDevice';

/// Removes every call and live view that is not listed above.
///
/// Repeats at every start and after a development reload. Both rebuild the
/// list of calls and run this before the next request.
void restrictCalls(Serverpod pod) => pod.experimental.registerStartHook((pod) {
  _keepListed('', pod.endpoints);
  pod.endpoints.modules.forEach(_keepListed);
  final status = pod.endpoints.modules[_core]?.connectors['status'];
  if (status?.methodConnectors[_signOut] case final MethodConnector signOut) {
    status!.methodConnectors[_signOut] = MethodConnector(
      name: signOut.name,
      params: signOut.params,
      returnsVoid: signOut.returnsVoid,
      call: (session, params) async {
        await People.admit(session);
        return signOut.call(session, params);
      },
    );
  }
});

void _keepListed(String module, EndpointDispatch dispatch) {
  final registered = {...dispatch.connectors};
  dispatch.connectors.clear();
  registered.forEach((name, connector) {
    final listed = {
      for (final MapEntry(key: method, value: call)
          in connector.methodConnectors.entries)
        if ((call is MethodStreamConnector ? _streams : _calls)[(module, name)]
                ?.contains(method) ??
            false)
          method: call,
    };
    if (listed.isEmpty) return;
    dispatch.connectors[name] = EndpointConnector(
      name: connector.name,
      endpoint: connector.endpoint,
      methodConnectors: listed,
    );
  });
}
