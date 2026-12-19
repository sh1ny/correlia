/// The `access` server commands (D6): `invite`, `first-admin-token` and
/// `end-all-sessions`, parsed before Serverpod's options and run against the
/// database in one transaction, after the key check (D29).
library;

import 'dart:io';

import 'package:args/args.dart';
import 'package:postgres/postgres.dart' as pg;
import 'package:serverpod_shared/serverpod_shared.dart'
    show PasswordManager, PostgresDatabaseConfig, ServerpodConfig;

import '../runtime/config_file.dart';
import '../runtime/process_options.dart' show ExitCodes;
import 'access_rules.dart' show PersonRole;
import 'console_origin.dart';
import 'first_admin_setup.dart';
import 'key_check.dart';
import 'key_watch.dart';

/// One parsed `access` command.
sealed class AccessCommand {
  const AccessCommand();
}

/// `access invite <address> <viewer|operator|admin> [--name <name>]`.
final class InviteCommand extends AccessCommand {
  /// An invitation of [address] as [role], named [name].
  const InviteCommand(this.address, this.role, this.name);

  /// The address as given.
  final String address;

  /// The role to give.
  final PersonRole role;

  /// The display name, if given.
  final String? name;
}

/// `access first-admin-token`.
final class FirstAdminTokenCommand extends AccessCommand {
  /// The token command.
  const FirstAdminTokenCommand();
}

/// `access end-all-sessions [--accept-new-service-secret]
/// [--accept-new-console-origin]`.
final class EndAllSessionsCommand extends AccessCommand {
  /// The reset with [flags].
  const EndAllSessionsCommand(this.flags);

  /// Which mismatches the reset accepts and records.
  final ResetFlags flags;
}

/// The result of parsing an `access` command line.
sealed class AccessParse {
  const AccessParse();
}

/// A usable command line: [command] in run mode [mode], when given.
final class AccessParsed extends AccessParse {
  /// A parsed [command].
  const AccessParsed(this.command, this.mode);

  /// The command.
  final AccessCommand command;

  /// The `--mode` value, or null.
  final String? mode;
}

/// A rejected command line (exit status 2).
final class AccessUsageError extends AccessParse {
  /// A usage error with [message].
  const AccessUsageError(this.message);

  /// What was wrong, with the usage.
  final String message;
}

const _usage = '''
Usage:
  access invite <address> <viewer|operator|admin> [--name <name>] [--mode <mode>]
  access first-admin-token [--mode <mode>]
  access end-all-sessions [--accept-new-service-secret] [--accept-new-console-origin] [--mode <mode>]''';

ArgParser _parser() {
  final parser = ArgParser()..addOption('mode');
  parser
    ..addCommand('invite', ArgParser()..addOption('name'))
    ..addCommand('first-admin-token')
    ..addCommand(
      'end-all-sessions',
      ArgParser()
        ..addFlag('accept-new-service-secret', negatable: false)
        ..addFlag('accept-new-console-origin', negatable: false),
    );
  for (final command in parser.commands.values) {
    command.addOption('mode');
  }
  return parser;
}

/// Parses [args], the words after `access`.
AccessParse parseAccessCommand(List<String> args) {
  final ArgResults results;
  try {
    results = _parser().parse(args);
  } on FormatException catch (error) {
    return AccessUsageError('${error.message}\n$_usage');
  }
  final sub = results.command;
  if (sub == null) return const AccessUsageError(_usage);
  final mode = (sub.option('mode') ?? results.option('mode'))?.trim();
  if (mode != null && mode.isEmpty) {
    return const AccessUsageError('--mode needs a value\n$_usage');
  }
  final AccessCommand command;
  switch (sub.name) {
    case 'invite':
      if (sub.rest case [final address, final roleName]) {
        final role = PersonRole.parse(roleName);
        if (role == null) {
          return AccessUsageError(
            'the role must be viewer, operator or admin\n$_usage',
          );
        }
        command = InviteCommand(address, role, sub.option('name'));
      } else {
        return const AccessUsageError(
          'invite takes an address and a role\n$_usage',
        );
      }
    case 'first-admin-token' when sub.rest.isEmpty:
      command = const FirstAdminTokenCommand();
    case 'end-all-sessions' when sub.rest.isEmpty:
      command = EndAllSessionsCommand(
        ResetFlags(
          newServiceSecret: sub.flag('accept-new-service-secret'),
          newConsoleOrigin: sub.flag('accept-new-console-origin'),
        ),
      );
    case _:
      return AccessUsageError('unexpected arguments: ${sub.rest}\n$_usage');
  }
  return AccessParsed(command, mode);
}

/// What a command prints and its exit status.
typedef CommandOutcome = ({int exitCode, String message});

/// A refusal raised inside the transaction, so it rolls back.
final class _Refused implements Exception {
  const _Refused(this.message);

  final String message;
}

const _noKeyCheck =
    'No key check exists yet: start an api process first; it records the '
    'key check. Nothing changed.';

const _unknownOutcome =
    'The commit was sent but its outcome is unknown: the change may or may '
    'not have been made, and someone may have changed the same state since. '
    'Check the current state and decide again.';

/// Runs [command] with [keys] in one transaction of [transact].
Future<CommandOutcome> runAccessCommand(
  AccessCommand command,
  AccessKeys keys,
  Transact transact,
) async {
  switch (command) {
    case EndAllSessionsCommand(:final flags):
      final result = await transact<ResetDone>((tx) async {
        return switch (await resetAccess(tx, keys, flags)) {
          (final ResetRefused refused, final row?) => throw _Refused(
            'The reset changed nothing: ${refused.describe(row, keys)}.',
          ),
          (final ResetDone done, _) => done,
          (ResetRefused(), null) => throw StateError(
            'a refusal without a key check',
          ),
        };
      });
      return _outcome(result, (done) {
        final lines = [
          'Ended ${done.endedSessions} sessions and voided every sign-in '
              'code and first-admin claim.',
          switch (done.rotation) {
            null =>
              'No key check exists yet; the first api process to start '
                  'records one.',
            final rotation => 'The key check is now at rotation $rotation.',
          },
          if (flags.newServiceSecret && done.rotation != null)
            'Recorded the new service secret and voided the first-admin '
                'token.',
          if (flags.newConsoleOrigin && done.rotation != null)
            'Recorded the console origin ${keys.origin}.',
        ];
        return lines.join('\n');
      });
    case FirstAdminTokenCommand():
      final result = await transact<FirstAdminToken>((tx) async {
        await takeBootstrapLock(tx);
        final guard = await tx.query(
          'SELECT generation FROM first_admin WHERE slot = 1 FOR UPDATE',
        );
        final row = _open(await checkKeyGate(tx, keys), keys);
        if (guard.isEmpty) throw const _Refused(_noKeyCheck);
        if (await _adminExists(tx)) {
          throw const _Refused(
            'An admin exists already, so no first-admin token is made: an '
            'admin invites people. Nothing changed.',
          );
        }
        final token = FirstAdminToken.generate();
        await writeFirstAdminToken(tx, token, row.rotation);
        return token;
      });
      return _outcome(
        result,
        (token) =>
            'First-admin token: ${token.text}\n'
            'Open ${keys.origin}/first-admin and enter it. It replaces any '
            'earlier token.',
      );
    case InviteCommand():
      final result = await transact<void>((tx) async {
        _open(await checkKeyGate(tx, keys), keys);
        if (!await _adminExists(tx)) {
          throw const _Refused(
            'No admin exists yet: the first admin comes from the token of '
            '`access first-admin-token`. Nothing changed.',
          );
        }
        // Tasks 8.1 and 8.3 add the invitation itself.
        throw const _Refused('Invitations are not available yet.');
      });
      return _outcome(result, (_) => '');
  }
}

KeyCheckRow _open(KeyGate gate, AccessKeys keys) => switch (gate) {
  KeyGateOpen(:final row) => row,
  KeyGateNoRow() => throw const _Refused(_noKeyCheck),
  KeyGateDiffers(:final row, :final refusal) => throw _Refused(
    'Refused: ${refusal.describe(row, keys, reset: false)}. Nothing changed.',
  ),
};

Future<bool> _adminExists(SqlTx tx) async =>
    (await tx.query('''
      SELECT EXISTS (SELECT 1 FROM person
        WHERE role = 'admin' AND state = 'active')
      ''')).single[0]!
        as bool;

CommandOutcome _outcome<T>(TxResult<T> result, String Function(T) done) =>
    switch (result) {
      TxCommitted(:final value) => (exitCode: 0, message: done(value)),
      TxRolledBack(error: _Refused(:final message)) => (
        exitCode: ExitCodes.failure,
        message: message,
      ),
      TxRolledBack(:final error) => (
        exitCode: ExitCodes.failure,
        message:
            'The command failed (${_errorClass(error)}) and rolled back; '
            'nothing changed.',
      ),
      TxUnknown() => (exitCode: ExitCodes.failure, message: _unknownOutcome),
    };

String _errorClass(Object error) => switch (error) {
  pg.ServerException(:final code?) => 'SQL state $code',
  _ => error.runtimeType.toString(),
};

/// [Transact] over one open connection: a failure before the body returns
/// rolls back; one after it leaves the commit's outcome unknown (D6, D28).
Transact pgTransact(pg.Connection connection) =>
    <T>(Future<T> Function(SqlTx tx) body) async {
      var bodyDone = false;
      try {
        final value = await connection.runTx<T>((session) async {
          final value = await body(_PgSqlTx(session));
          bodyDone = true;
          return value;
        });
        return TxCommitted<T>(value);
      } on Object catch (error) {
        return bodyDone ? TxUnknown<T>(error) : TxRolledBack<T>(error);
      }
    };

final class _PgSqlTx implements SqlTx {
  const _PgSqlTx(this._session);

  final pg.TxSession _session;

  @override
  Future<List<List<Object?>>> query(
    String sql, [
    Map<String, Object?> parameters = const {},
  ]) async {
    final result = await _session.execute(
      pg.Sql.named(sql),
      parameters: parameters,
    );
    return [for (final row in result) row.toList()];
  }
}

/// Runs `access ...` when [args] starts with `access`, and returns its exit
/// status; null for any other command line.
///
/// It reads the run mode (`--mode`, then `SERVERPOD_RUN_MODE`, then
/// development) and loads the passwords and the config through Serverpod's
/// own loaders, so it takes the same secret and database as a server
/// started the same way (A15).
Future<int?> runAccessCommandLine(
  List<String> args, {
  required Map<String, String> environment,
  required IOSink out,
  required IOSink err,
  String serverDir = '.',
}) async {
  if (args case ['access', ...final rest]) {
    final (command, mode) = switch (parseAccessCommand(rest)) {
      AccessParsed(:final command, :final mode) => (command, mode),
      AccessUsageError(:final message) => (null, message),
    };
    if (command == null) {
      err.writeln(mode);
      return ExitCodes.usage;
    }
    final runMode = mode ?? environment['SERVERPOD_RUN_MODE'] ?? 'development';
    final passwords = PasswordManager(
      runMode: runMode,
    ).loadPasswords(serverDir: serverDir);
    final config = ServerpodConfig.load(
      runMode,
      null,
      passwords,
      serverDir: serverDir,
    );
    if (serviceSecretProblem(config.serviceSecret) case final problem?) {
      err.writeln('Refused: $problem. Nothing changed.');
      return ExitCodes.failure;
    }
    final origin = switch (checkAllowedOrigins(
      allowedOriginsAsWritten(environment, '$serverDir/config/$runMode.yaml'),
    )) {
      ConsoleOrigin(:final origin) => origin,
      ConsoleOriginRefused(:final message) => () {
        err.writeln('Refused: $message. Nothing changed.');
        return null;
      }(),
    };
    if (origin == null) return ExitCodes.failure;
    final database = config.database;
    if (database is! PostgresDatabaseConfig) {
      err.writeln('Refused: the commands need a PostgreSQL database.');
      return ExitCodes.failure;
    }
    if (database.dataPath case final path? when path.isNotEmpty) {
      // Task 8.3 adds the embedded database's discovery and checks.
      err.writeln(
        'Refused: the commands do not reach an embedded database yet. '
        'Nothing changed.',
      );
      return ExitCodes.failure;
    }
    final pg.Connection connection;
    try {
      connection = await pg.Connection.open(
        pg.Endpoint(
          host: database.host,
          port: database.port,
          database: database.name,
          username: database.user,
          password: database.password,
          isUnixSocket: database.isUnixSocket,
        ),
        settings: pg.ConnectionSettings(
          sslMode: database.requireSsl
              ? pg.SslMode.require
              : pg.SslMode.disable,
          connectTimeout: const Duration(seconds: 5),
          queryTimeout: const Duration(seconds: 60),
          timeZone: 'UTC',
        ),
      );
    } on Object catch (error) {
      err.writeln(
        'Refused: the database is not reachable (${_errorClass(error)}). '
        'Nothing changed.',
      );
      return ExitCodes.failure;
    }
    try {
      final outcome = await runAccessCommand(
        command,
        AccessKeys.fromSecret(config.serviceSecret!, origin),
        pgTransact(connection),
      );
      (outcome.exitCode == 0 ? out : err).writeln(outcome.message);
      return outcome.exitCode;
    } finally {
      await connection.close();
    }
  }
  return null;
}
