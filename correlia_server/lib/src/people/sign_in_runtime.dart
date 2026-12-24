import 'package:email_validator/email_validator.dart';
import 'package:serverpod/serverpod.dart';

import '../console/console_access_policy.dart';
import '../feed/feed_runtime.dart';
import '../generated/protocol.dart';
import 'sign_in_mail.dart';

/// Process-wide state the sign-in and people calls need.
abstract final class SignInRuntime {
  /// Whether this process finished starting. Set by the process.
  static bool Function() ready = () => false;

  /// Receives lines for the operator. Set by the process.
  static void Function(String line) log = (_) {};

  /// Throws [ConsoleAccessDeniedException] unless a ready local server with the
  /// `api` or `all` role got this call from this computer.
  ///
  /// A caller that would be let in once the server has started gets
  /// `server_starting`, so the console can wait instead of giving up.
  static void check(Session session) {
    ConsoleAccessPolicy.check(
      session.serverpod.runMode,
      FeedRuntime.role,
      session.request,
    );
    if (!ready()) {
      throw ConsoleAccessDeniedException(message: 'server_starting');
    }
  }

  /// Logs an unexpected [error] by kind only.
  ///
  /// Its text may repeat an address, a code or a token. Refusals people cause
  /// in normal use are not logged.
  static void logFailure(String action, Object error) {
    switch (error) {
      case SignInRefusedException() ||
          SignInMailFailure() ||
          DatabaseQueryException(code: '55P03'):
        return;
      case DatabaseQueryException(:final code):
        log('$action failed: database error ${code ?? 'without a code'}');
      default:
        log('$action failed: ${error.runtimeType}');
    }
  }
}

final _plainMailbox = RegExp(
  r"^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9.-]+$",
);

/// The trimmed, lowercased form of [input], or null unless it is one plain
/// mailbox.
String? signInAddress(String input) {
  final address = input.trim().toLowerCase();
  return address.length <= 254 &&
          _plainMailbox.hasMatch(address) &&
          EmailValidator.validate(address)
      ? address
      : null;
}
