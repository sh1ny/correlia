import 'package:serverpod/serverpod.dart';

/// Measures the database before staging payload writes and without its account lock.
const storageSampleSql = 'SELECT correlia_storage_measure()';

/// Checks and settles the staged charge while fencing concurrent admission.
const storageAdmissionSql =
    "SELECT correlia_storage_settle('accept',@ticket::jsonb)";

/// Publishes a sample that was taken before a refused candidate's savepoint.
const storageRefusalSql =
    "SELECT correlia_storage_settle('reclaim',@ticket::jsonb)";

/// Checks the candidate's final charge and settles it if it fits.
Future<bool> settleStorageAdmission(
  Session session,
  Transaction tx,
  String? ticket,
) async =>
    (await session.db.unsafeQuery(
          storageAdmissionSql,
          parameters: QueryParameters.named({'ticket': ticket}),
          transaction: tx,
          timeoutInSeconds: 5,
        )).single[0]!
        as bool;

/// Keeps the measurement after rolling back a refused candidate.
Future<void> publishStorageSample(
  Session session,
  Transaction tx,
  String? ticket,
) async {
  if (ticket == null) return;
  await session.db.unsafeQuery(
    storageRefusalSql,
    parameters: QueryParameters.named({'ticket': ticket}),
    transaction: tx,
    timeoutInSeconds: 5,
  );
}
