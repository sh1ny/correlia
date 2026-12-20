/// The `access` server commands (D6): `invite`, `first-admin-token` and
/// `end-all-sessions`, parsed before Serverpod's options and run against the
/// database in one transaction, after the key check (D29).
library;

import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:postgres/postgres.dart' as pg;
import 'package:serverpod_shared/serverpod_shared.dart'
    show PasswordManager, PostgresDatabaseConfig, ServerpodConfig;

import '../runtime/config_file.dart';
import '../runtime/process_options.dart' show ExitCodes;
import 'access_rules.dart' show PersonRole;
import 'command_database.dart';
import 'embedded_socket.dart';
import 'console_origin.dart';
import 'first_admin_setup.dart';
import 'key_check.dart';
import 'key_watch.dart';
import 'session_manager.dart' show insertInvitation;
import 'sign_in_address.dart';

/// One parsed `access` command.
sealed class AccessCommand {
  const AccessCommand();
}

/// `access invite <address> <viewer|operator|admin> [--name <name>]`.
final class InviteCommand extends AccessCommand {
  /// The checked [invitation].
  const InviteCommand(this.invitation);

  /// The address in its stored form, the role and the display name.
  final Invitation invitation;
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
  } on FormatException {
    return const AccessUsageError(
      'an option or flag is not one this command takes\n$_usage',
    );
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
        if (PersonRole.parse(roleName) == null) {
          return const AccessUsageError(
            'the role must be viewer, operator or admin\n$_usage',
          );
        }
        final invitation = parseInvitation(
          address,
          roleName,
          sub.option('name'),
        );
        if (invitation == null) {
          return const AccessUsageError(
            'the address is not a valid address, or the name is not 1 to '
            '$displayNameMax characters without control characters\n$_usage',
          );
        }
        command = InviteCommand(invitation);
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
      return const AccessUsageError(
        'the command takes no further arguments\n$_usage',
      );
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

/// How long a command's work may take (D6).
const commandLimit = Duration(seconds: 60);

/// How long discovery, the connection and the database checks may take
/// together (D6).
const admissionLimit = Duration(seconds: 5);

/// A limit passed before `COMMIT` was sent: the admission limit when
/// [admission], else the work's.
final class _LimitPassed implements Exception {
  const _LimitPassed({required this.admission});

  final bool admission;
}

/// Runs [command] with [keys] in one transaction of [transact], against a
/// database whose known migrations are [migrations] (read from the server
/// directory when null).
///
/// The database checks end by [admissionLimit], measured by [admitted]
/// from the start of discovery; the work is limited to [limit], measured by
/// [elapsed]. Both are stopwatches started here when null. [beforeCommit]
/// runs at the end of the work, before the limit's last check and `COMMIT`;
/// tests hold the transaction there.
Future<CommandOutcome> runAccessCommand(
  AccessCommand command,
  AccessKeys keys,
  Transact transact, {
  List<String>? migrations,
  Duration Function()? admitted,
  Duration Function()? elapsed,
  Duration limit = commandLimit,
  Future<void> Function()? beforeCommit,
}) async {
  final known = migrations ?? knownMigrations('.');
  if (known == null) {
    return (
      exitCode: ExitCodes.failure,
      message:
          "Refused: this build's migration list cannot be read. Nothing "
          'changed.',
    );
  }
  final watch = Stopwatch()..start();
  final workElapsed = elapsed ?? () => watch.elapsed;
  final admissionElapsed = admitted ?? () => watch.elapsed;
  final bounded = _bounded(
    transact,
    known,
    workLeft: () => limit - workElapsed(),
    admissionLeft: () => admissionLimit - admissionElapsed(),
    beforeCommit: beforeCommit,
  );
  switch (command) {
    case EndAllSessionsCommand(:final flags):
      final result = await bounded<ResetDone?>((tx, found) async {
        switch (found) {
          case PreAccountDatabase():
            return null;
          case ForeignDatabase(:final reason):
            throw _Refused(_foreign(reason));
          case AccountDatabase():
        }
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
      return _outcome(result, _resetUnknown(flags), (done) {
        if (done == null) {
          return 'This database predates accounts: it holds no sessions, '
              'codes or claims to end. Nothing changed.';
        }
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
      final result = await bounded<FirstAdminToken>((tx, found) async {
        _accountsOnly(found);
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
        _tokenUnknown,
        (token) =>
            'First-admin token: ${token.text}\n'
            'Open ${keys.origin}/first-admin and enter it. It replaces any '
            'earlier token.',
      );
    case InviteCommand(:final invitation):
      final result = await bounded<void>((tx, found) async {
        _accountsOnly(found);
        final guard = await tx.query(
          'SELECT generation FROM first_admin WHERE slot = 1 FOR UPDATE',
        );
        if (guard.isEmpty) throw const _Refused(_noKeyCheck);
        _open(await checkKeyGate(tx, keys), keys);
        if (!await _adminExists(tx)) {
          throw const _Refused(
            'No admin exists yet: the first admin comes from the token of '
            '`access first-admin-token`. Nothing changed.',
          );
        }
        final invited = await insertInvitation(
          tx,
          address: invitation.address,
          role: invitation.role,
          displayName: invitation.displayName,
          actor: commandActor,
        );
        if (invited == null) {
          throw const _Refused(
            'The address belongs to an invited or active person already. '
            'Nothing changed.',
          );
        }
      });
      return _outcome(
        result,
        _inviteUnknown,
        (_) =>
            'Invited ${invitation.address} as ${invitation.role.name}. They '
            'sign in at ${keys.origin}/sign-in with a code mailed to them.',
      );
  }
}

/// The actor that access events name for a server command.
const commandActor = 'command';

/// Refuses every database but an account-bearing one.
void _accountsOnly(DatabaseClass found) {
  switch (found) {
    case AccountDatabase():
      return;
    case PreAccountDatabase():
      throw const _Refused(
        'Refused: this is an older database, from before accounts; migrate '
        'it by starting this build first. Nothing changed.',
      );
    case ForeignDatabase(:final reason):
      throw _Refused(_foreign(reason));
  }
}

String _foreign(String reason) =>
    'Refused: this is a foreign or inconsistent database: $reason. Nothing '
    'changed.';

/// Runs a command's work in one transaction: first the database checks,
/// then the body with what they found.
typedef _Bounded =
    Future<TxResult<T>> Function<T>(
      Future<T> Function(SqlTx tx, DatabaseClass found) body,
    );

/// [inner] with the command's limits. The database checks run with the
/// least of what [admissionLeft] and [workLeft] give; each later statement
/// with what [workLeft] gives. A timer holds the same limits while a reply
/// is awaited: a limit that passes before `COMMIT` is sent answers a
/// rollback, and `COMMIT` is never sent after it; a commit that has not
/// answered by the work's limit leaves the outcome unknown.
_Bounded _bounded(
  Transact inner,
  List<String> known, {
  required Duration Function() workLeft,
  required Duration Function() admissionLeft,
  required Future<void> Function()? beforeCommit,
}) => <T>(Future<T> Function(SqlTx tx, DatabaseClass found) body) async {
  final committing = Completer<void>();
  final answer = Completer<TxResult<T>>();
  var checking = true;
  var expired = false;
  Duration checksLeft() {
    final admission = admissionLeft();
    final work = workLeft();
    return admission < work ? admission : work;
  }

  Timer? timer;
  void arm() {
    timer?.cancel();
    final left = checking ? checksLeft() : workLeft();
    timer = Timer(left.isNegative ? Duration.zero : left, () {
      if (answer.isCompleted) return;
      if (committing.isCompleted) {
        answer.complete(
          TxUnknown<T>(TimeoutException('the commit did not answer')),
        );
        return;
      }
      if ((checking ? checksLeft() : workLeft()) >
          const Duration(milliseconds: 1)) {
        arm();
        return;
      }
      expired = true;
      answer.complete(
        TxRolledBack<T>(
          _LimitPassed(admission: checking && admissionLeft() <= workLeft()),
        ),
      );
    });
  }

  arm();
  final run = inner<T>((tx) async {
    final found = await classifyDatabase(
      _LimitedTx(tx, checksLeft, admission: admissionLeft() < workLeft()),
      known,
    );
    checking = false;
    if (!expired) arm();
    final limited = _LimitedTx(tx, workLeft, admission: false);
    final value = await body(limited, found);
    await beforeCommit?.call();
    limited.check();
    if (expired) throw const _LimitPassed(admission: false);
    committing.complete();
    return value;
  });
  unawaited(
    run.then((result) {
      if (!answer.isCompleted) answer.complete(result);
    }),
  );
  try {
    return await answer.future;
  } finally {
    timer?.cancel();
    if (!committing.isCompleted) committing.complete();
  }
};

/// A transaction whose statements run with the time [_left] gives.
final class _LimitedTx implements SqlTx {
  _LimitedTx(this._tx, this._left, {required this.admission});

  final SqlTx _tx;
  final Duration Function() _left;

  /// Whether the admission limit is the one that runs out first.
  final bool admission;

  /// Throws once the limit has passed; returns the time left.
  Duration check() {
    final left = _left();
    if (left <= const Duration(milliseconds: 1)) {
      throw _LimitPassed(admission: admission);
    }
    return left;
  }

  @override
  Future<List<List<Object?>>> query(
    String sql, [
    Map<String, Object?> parameters = const {},
  ]) async {
    final left = check().inMilliseconds;
    await _tx.query(
      "SELECT set_config('statement_timeout', @statement, true), "
      "set_config('lock_timeout', @lock, true)",
      {'statement': '$left', 'lock': '${left - 1}'},
    );
    return _tx.query(sql, parameters);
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

const _unknownStart =
    'The commit was sent but its outcome is unknown: the change may or may '
    'not have been made, and someone may have changed the same state since.';

const _unknownEnd =
    'What you can observe now is the current state, not proof of what the '
    'lost commit did. Check the current state and decide again.';

const _inviteUnknown =
    '$_unknownStart A signed-in admin can read `people.list` to see whether '
    'the address is listed now, and with which role and status. '
    '$_unknownEnd';

const _tokenUnknown =
    '$_unknownStart Whether an admin exists now shows in this command\'s own '
    'refusal, which it gives while an admin exists. While no admin exists '
    'only the newest token works, so a token the lost commit may have '
    'written is void once another is made. $_unknownEnd';

String _resetUnknown(ResetFlags flags) => [
  _unknownStart,
  'Nothing reads back which reset ran, so the outcome cannot be read back. '
      'Ending every session that exists now is a new decision: it also ends '
      'sessions started since.',
  if (flags.newServiceSecret)
    "Recording the key now is a new decision too, and it replaces any later "
        "rotation. Each api process's `/startupz` stops naming `access_key` "
        'once its key matches the key check in force, which shows which key '
        'is recorded, not which command recorded it.',
  if (flags.newConsoleOrigin)
    "Each api process's `/startupz` check shows whether its origin matches "
        'the recorded one now, which shows which origin is recorded, not '
        'which command recorded it.',
  _unknownEnd,
].join(' ');

CommandOutcome _outcome<T>(
  TxResult<T> result,
  String unknown,
  String Function(T) done,
) => switch (result) {
  TxCommitted(:final value) => (exitCode: 0, message: done(value)),
  TxRolledBack(error: _Refused(:final message)) => (
    exitCode: ExitCodes.failure,
    message: message,
  ),
  TxRolledBack(error: _LimitPassed(admission: true)) => (
    exitCode: ExitCodes.failure,
    message:
        'The database checks took longer than '
        '${admissionLimit.inSeconds} seconds; the command rolled back and '
        'nothing changed.',
  ),
  TxRolledBack(error: _LimitPassed()) => (
    exitCode: ExitCodes.failure,
    message:
        'The command ran past its ${commandLimit.inSeconds}-second limit '
        'and rolled back; nothing changed.',
  ),
  TxRolledBack(:final error) => (
    exitCode: ExitCodes.failure,
    message:
        'The command failed (${_errorClass(error)}) and rolled back; '
        'nothing changed.',
  ),
  TxUnknown() => (exitCode: ExitCodes.failure, message: unknown),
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
    final admission = Stopwatch()..start();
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
    // With a data path, only the embedded cluster's checked socket is
    // used, never the configured host and port (D6).
    final embedded = switch (database.dataPath) {
      final path? when path.isNotEmpty => findEmbeddedSocket(
        path,
        serverDir: serverDir,
      ),
      _ => null,
    };
    if (embedded case EmbeddedRefused(:final reason)) {
      err.writeln('Refused: $reason. Nothing changed.');
      return ExitCodes.failure;
    }
    final pg.Connection connection;
    try {
      connection = await pg.Connection.open(
        switch (embedded) {
          EmbeddedSocket(:final socketFile, :final port) => pg.Endpoint(
            host: socketFile,
            port: port,
            database: database.name,
            username: database.user,
            password: database.password,
            isUnixSocket: true,
          ),
          _ => pg.Endpoint(
            host: database.host,
            port: database.port,
            database: database.name,
            username: database.user,
            password: database.password,
            isUnixSocket: database.isUnixSocket,
          ),
        },
        settings: pg.ConnectionSettings(
          sslMode: database.requireSsl
              ? pg.SslMode.require
              : pg.SslMode.disable,
          connectTimeout: admissionLimit - admission.elapsed,
          queryTimeout: commandLimit,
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
    // A reply still awaited when the command answers is dropped with the
    // connection: closing without force waits for it.
    var force = false;
    var open = 0;
    final transact = pgTransact(connection);
    try {
      if (embedded case EmbeddedSocket(:final dataDir)) {
        final refusal = await checkEmbeddedIdentity(
          () => connection.execute(
            "SELECT current_setting('data_directory'), "
            'inet_server_addr() IS NULL',
          ),
          dataDir,
          admissionLimit - admission.elapsed,
        );
        if (refusal != null) {
          force = true;
          err.writeln(refusal);
          return ExitCodes.failure;
        }
      }
      final outcome = await runAccessCommand(
        command,
        AccessKeys.fromSecret(config.serviceSecret!, origin),
        <T>(body) async {
          open++;
          try {
            return await transact<T>(body);
          } finally {
            open--;
          }
        },
        migrations: knownMigrations(serverDir),
        admitted: () => admission.elapsed,
      );
      (outcome.exitCode == 0 ? out : err).writeln(outcome.message);
      return outcome.exitCode;
    } finally {
      await connection.close(force: force || open > 0);
    }
  }
  return null;
}

/// Checks, by the rows [identity] reads, that the database behind the
/// embedded socket is the cluster at [dataDir], reached over the socket.
/// Gives up once [left] has passed, without waiting for the reply, and
/// refuses when the query fails. Returns null when it is, else the refusal
/// to print.
Future<String?> checkEmbeddedIdentity(
  Future<List<List<Object?>>> Function() identity,
  String dataDir,
  Duration left,
) async {
  const tooLong =
      'The database checks took longer than 5 seconds. Nothing changed.';
  if (left <= Duration.zero) return tooLong;
  final List<List<Object?>> rows;
  try {
    rows = await Future.sync(identity).timeout(left);
  } on TimeoutException {
    return tooLong;
  } on Object {
    // The cluster stopped or refused the query after the connection was
    // made: the same refusal as any other failed check, and no detail.
    return 'Refused: the database checks could not read the database '
        'behind the socket. Nothing changed.';
  }
  return switch (rows) {
    [[final directory, true]] when directory == dataDir => null,
    _ =>
      'Refused: the database behind the socket is not the cluster at '
          '$dataDir. Nothing changed.',
  };
}
