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

  /// Throws [ConsoleAccessDeniedException] unless this server is ready and
  /// [ConsoleAccessPolicy.check] admits the call.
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

  /// The most sign-in calls this process works on at once.
  ///
  /// Each holds a database connection for its whole transaction and can need a
  /// second one. The pool has ten, and alert intake shares it.
  static const _places = 4;
  static int _active = 0;

  /// The calls that hold a place now, even when their caller has left.
  static int get active => _active;

  /// Whether every place is taken.
  static bool get full => _active == _places;

  /// Runs [work] in one of the places, or throws [refusal] at once.
  ///
  /// Nothing waits for a place. It is free again when [work] has ended.
  static Future<T> admit<T>(Object refusal, Future<T> Function() work) async {
    if (full) throw refusal;
    _active++;
    try {
      return await work();
    } finally {
      _active--;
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
