/// How the `access` commands classify the database they reach (D6): by
/// Serverpod's migration table and its `correlia` row, together with the
/// account tables themselves.
library;

import 'dart:io';

import 'key_check.dart' show SqlTx;

/// The migration that adds the account tables.
const accountMigration = '20261218195856379-accounts-and-sign-in';

/// The tables the account migration adds.
const accountTables = [
  'access_budget',
  'access_event',
  'access_key_check',
  'first_admin',
  'person',
  'person_session',
  'sign_in_code',
];

/// What a command found in the database.
sealed class DatabaseClass {
  const DatabaseClass();
}

/// A database from before the account migration, with no account table.
final class PreAccountDatabase extends DatabaseClass {
  /// The pre-account class.
  const PreAccountDatabase();
}

/// A database migrated through the account migration, with every account
/// table.
final class AccountDatabase extends DatabaseClass {
  /// The account-bearing class.
  const AccountDatabase();
}

/// Any other database: foreign, or inconsistent with its migration row.
final class ForeignDatabase extends DatabaseClass {
  /// A foreign or inconsistent database, for [reason].
  const ForeignDatabase(this.reason);

  /// What made it foreign or inconsistent, in words.
  final String reason;
}

/// Reads the migrations this build knows from [serverDir]'s
/// `migrations/migration_registry.txt`, the list the server applies; null
/// when the file cannot be read.
List<String>? knownMigrations(String serverDir) {
  try {
    return [
      for (final line in File(
        '$serverDir/migrations/migration_registry.txt',
      ).readAsLinesSync())
        if (line.trim() case final name when name.isNotEmpty)
          if (!name.startsWith('#')) name,
    ];
  } on FileSystemException {
    return null;
  }
}

/// Classifies the database of [tx] against the migrations this build knows,
/// [known], in their order.
Future<DatabaseClass> classifyDatabase(SqlTx tx, List<String> known) async {
  final present = (await tx.query('''
    SELECT ${[for (final table in accountTables) "to_regclass('public.$table') IS NOT NULL"].join(', ')},
      to_regclass('public.serverpod_migrations') IS NOT NULL
    ''')).single.cast<bool>();
  final tables = {
    for (final (i, table) in accountTables.indexed)
      if (present[i]) table,
  };
  if (!present.last) {
    return const ForeignDatabase('it has no migration table');
  }
  final rows = await tx.query(
    "SELECT version FROM serverpod_migrations WHERE module = 'correlia'",
  );
  if (rows.isEmpty) {
    return const ForeignDatabase('it has no correlia migration row');
  }
  final version = rows.single[0]! as String;
  final index = known.indexOf(version);
  final accountIndex = known.indexOf(accountMigration);
  if (index < 0 || accountIndex < 0) {
    return const ForeignDatabase(
      'its correlia migration is not one this build knows',
    );
  }
  if (index < accountIndex) {
    return tables.isEmpty
        ? const PreAccountDatabase()
        : const ForeignDatabase(
            'its migration row predates accounts but it has account tables',
          );
  }
  final missing = [
    for (final table in accountTables)
      if (!tables.contains(table)) table,
  ];
  return missing.isEmpty
      ? const AccountDatabase()
      : ForeignDatabase(
          'its migration row includes accounts but it lacks '
          '${missing.join(', ')}',
        );
}
