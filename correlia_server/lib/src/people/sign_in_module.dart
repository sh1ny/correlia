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

/// Removes the module's own calls, except signing out this browser for an
/// active person.
///
/// Repeats at every start and after a development reload, which both rebuild
/// the list of calls.
void restrictSignInModule(Serverpod pod) =>
    pod.experimental.registerStartHook((pod) {
      for (final name in ['serverpod_auth_core', 'serverpod_auth_idp']) {
        final connectors = pod.endpoints.modules[name]!.connectors;
        final status = connectors['status'];
        connectors.clear();
        if (status?.methodConnectors['signOutDevice']
            case final MethodConnector signOut) {
          connectors['status'] = EndpointConnector(
            name: 'status',
            endpoint: status!.endpoint,
            methodConnectors: {
              signOut.name: MethodConnector(
                name: signOut.name,
                params: signOut.params,
                returnsVoid: signOut.returnsVoid,
                call: (session, params) async {
                  SignInRuntime.check(session);
                  await People.require(session);
                  return signOut.call(session, params);
                },
              ),
            },
          );
        }
      }
    });
