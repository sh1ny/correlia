import 'dart:io';

import 'package:serverpod/serverpod.dart';

import '../ingest/matcher_content_digest.dart';
import '../secrets/reuse_backfill.dart';

/// A forward-only, independently committed schema step.
final class SchemaStep {
  /// Creates a step from its version and SQL statements.
  const SchemaStep(this.version, this.sql);

  /// The monotonically increasing step version.
  final int version;

  /// The complete PostgreSQL script.
  final String sql;
}

/// The sanitized class of a schema initialization failure.
enum SchemaFailureClass {
  /// A lock was not granted within the step's `lock_timeout` (SQLSTATE 55P03).
  lockTimeout('lock_timeout'),

  /// Any other failure; the cause is not reported.
  failed('failed');

  const SchemaFailureClass(this.label);

  /// The name printed at startup.
  final String label;
}

/// How long a schema transaction waits for any lock in production.
const defaultSchemaLockTimeout = Duration(seconds: 30);

/// Maximum client wait for each stopped-writer schema step unless overridden.
const defaultPartitionCutoverTimeoutSeconds = 3600;

const _partitionCutoverVersion = 18;
const _retainedStorageVersion = 22;
const _incidentOperatorVersion = 25;
const _incidentConsoleVersion = 26;
const _teamReadsVersion = 28;

/// A sanitized schema initialization failure.
final class SchemaStepException implements Exception {
  /// Creates a failure identifying only its step and failure class.
  const SchemaStepException(
    this.version, [
    this.failureClass = SchemaFailureClass.failed,
  ]);

  /// The failed step number, or zero for version-table initialization.
  final int version;

  /// The sanitized failure class.
  final SchemaFailureClass failureClass;

  @override
  String toString() => 'Schema step $version failed: ${failureClass.label}';
}

SchemaFailureClass _classify(Object error) =>
    error is DatabaseQueryException && error.code == '55P03'
    ? SchemaFailureClass.lockTimeout
    : SchemaFailureClass.failed;

/// Bounds every lock wait of the transaction, advisory locks included.
///
/// It must be the first statement, before the advisory lock is requested.
Future<void> _setLockTimeout(
  Session session,
  Transaction transaction,
  Duration lockTimeout,
) => session.db.unsafeSimpleExecute(
  "SET LOCAL lock_timeout = '${lockTimeout.inMilliseconds}ms'",
  transaction: transaction,
);

/// The ordered schema scripts shipped with the server package.
List<SchemaStep> get schemaSteps => [
  SchemaStep(1, File('schema/0001_ingest.sql').readAsStringSync()),
  SchemaStep(2, File('schema/0002_activity.sql').readAsStringSync()),
  SchemaStep(3, File('schema/0003_plugin_outputs.sql').readAsStringSync()),
  SchemaStep(4, File('schema/0004_icinga2.sql').readAsStringSync()),
  _secretReuseCutover,
  SchemaStep(6, File('schema/0006_icinga2_raw_origin.sql').readAsStringSync()),
  SchemaStep(7, File('schema/0007_icinga2_reconcile.sql').readAsStringSync()),
  SchemaStep(
    8,
    File('schema/0008_icinga2_retained_work.sql').readAsStringSync(),
  ),
  SchemaStep(
    9,
    File('schema/0009_icinga2_sync_finalization.sql').readAsStringSync(),
  ),
  _publisherVersion2,
  SchemaStep(11, File('schema/0011_event_subject_text.sql').readAsStringSync()),
  SchemaStep(12, File('schema/0012_matcher_data.sql').readAsStringSync()),
  SchemaStep(13, File('schema/0013_matcher_pins.sql').readAsStringSync()),
  SchemaStep(14, File('schema/0014_matcher_failures.sql').readAsStringSync()),
  SchemaStep(
    15,
    File('schema/0015_matcher_content_digest.sql').readAsStringSync(),
  ),
  SchemaStep(
    16,
    File('schema/0016_matcher_digest_watermark.sql').readAsStringSync(),
  ),
  SchemaStep(
    17,
    File('schema/0017_matcher_digest_snapshot_fk.sql').readAsStringSync(),
  ),
  SchemaStep(
    _partitionCutoverVersion,
    File('schema/0018_pipeline_partitions.sql').readAsStringSync(),
  ),
  SchemaStep(19, File('schema/0019_query_matcher.sql').readAsStringSync()),
  SchemaStep(
    20,
    File('schema/0020_correlation_publisher.sql').readAsStringSync(),
  ),
  SchemaStep(21, File('schema/0021_pipeline_clock.sql').readAsStringSync()),
  SchemaStep(
    _retainedStorageVersion,
    File('schema/0022_retained_storage.sql').readAsStringSync(),
  ),
  SchemaStep(23, File('schema/0023_incidents.sql').readAsStringSync()),
  SchemaStep(24, File('schema/0024_incident_pipeline.sql').readAsStringSync()),
  SchemaStep(
    _incidentOperatorVersion,
    File('schema/0025_incident_operator.sql').readAsStringSync(),
  ),
  SchemaStep(
    _incidentConsoleVersion,
    File('schema/0026_incident_console_history.sql').readAsStringSync(),
  ),
  SchemaStep(27, File('schema/0027_team_access.sql').readAsStringSync()),
  SchemaStep(
    _teamReadsVersion,
    File('schema/0028_team_reads.sql').readAsStringSync(),
  ),
  SchemaStep(29, File('schema/0029_team_assignment.sql').readAsStringSync()),
  SchemaStep(30, File('schema/0030_source_names.sql').readAsStringSync()),
  SchemaStep(31, File('schema/0031_incident_view.sql').readAsStringSync()),
];

/// Installs the publisher-version trigger and backfill boundaries in one
/// transaction holding the publication lock, acquired after the schema lock.
SchemaStep get _secretReuseCutover =>
    SchemaStep(5, File('schema/0005_secret_reuse.sql').readAsStringSync());

/// Fences new publication by older binaries under the publication lock.
///
/// The gate does not prove that older processes have stopped.
SchemaStep get _publisherVersion2 => SchemaStep(
  10,
  File('schema/0010_publisher_version_2.sql').readAsStringSync(),
);

/// Applies each missing step under the shared transaction advisory lock.
///
/// Every transaction first sets `lock_timeout` to [lockTimeout], so waiting
/// behind another starter or for a lock on a table fails with
/// [SchemaFailureClass.lockTimeout] and records nothing.
/// [partitionCutoverTimeoutSeconds] applies to the partition cutover, the retained
/// storage seed, the incident steps and the firing-alert index.
///
/// The caller must provide a session not already bound to a transaction.
Future<void> applySchemaSteps(
  Session session,
  List<SchemaStep> steps, {
  Duration lockTimeout = defaultSchemaLockTimeout,
  int partitionCutoverTimeoutSeconds = defaultPartitionCutoverTimeoutSeconds,
  Future<void> Function(Transaction, SchemaStep)? beforeStepForTest,
  int? stepTimeoutInSecondsForTest,
}) async {
  try {
    await session.db.transaction((transaction) async {
      await _setLockTimeout(session, transaction, lockTimeout);
      await session.db.unsafeQuery(
        'SELECT pg_advisory_xact_lock(1129271885)',
        transaction: transaction,
      );
      await session.db.unsafeSimpleExecute(
        'CREATE TABLE IF NOT EXISTS correlia_schema_versions (version integer PRIMARY KEY)',
        transaction: transaction,
      );
    });
  } catch (error) {
    throw SchemaStepException(0, _classify(error));
  }
  var previous = 0;
  for (final step in steps) {
    if (step.version <= previous) {
      throw ArgumentError('Schema steps must be ordered');
    }
    previous = step.version;
    try {
      await session.db.transaction((transaction) async {
        await _setLockTimeout(session, transaction, lockTimeout);
        await session.db.unsafeQuery(
          'SELECT pg_advisory_xact_lock(1129271885)',
          transaction: transaction,
        );
        final existing = await session.db.unsafeQuery(
          'SELECT version FROM correlia_schema_versions WHERE version = @version',
          parameters: QueryParameters.named({'version': step.version}),
          transaction: transaction,
        );
        if (existing.isNotEmpty) return;
        await beforeStepForTest?.call(transaction, step);
        await session.db.unsafeSimpleExecute(
          step.sql,
          transaction: transaction,
          timeoutInSeconds:
              stepTimeoutInSecondsForTest ??
              (step.version == _partitionCutoverVersion ||
                      step.version == _retainedStorageVersion ||
                      step.version == _incidentOperatorVersion ||
                      step.version == _incidentConsoleVersion ||
                      step.version == _teamReadsVersion
                  ? partitionCutoverTimeoutSeconds
                  : null),
        );
        await session.db.unsafeExecute(
          'INSERT INTO correlia_schema_versions (version) VALUES (@version)',
          parameters: QueryParameters.named({'version': step.version}),
          transaction: transaction,
        );
      });
    } catch (error) {
      throw SchemaStepException(step.version, _classify(error));
    }
  }
}

/// The schema step that created the matcher content digest tables.
const matcherDigestStepVersion = 15;

/// Initializes the installed SQL-owned schema.
///
/// Right after the steps and the secret backfill, and before any configuration
/// file is read, it fills the matcher content digests of snapshots stored
/// before they existed. The fill waits [fillLockTimeout] for the publication
/// lock and fails with [SchemaFailureClass.lockTimeout] past it; the next start
/// retries. A snapshot whose text is not JSON is skipped, and
/// [onUnreadableSnapshot] receives its ID (by default it goes to standard
/// error).
///
/// The fixture hooks observe the real startup backfill and its contested writes.
Future<void> initializeSchema(
  Session session, {
  Duration lockTimeout = defaultSchemaLockTimeout,
  Duration fillLockTimeout = defaultMatcherFillLockTimeout,
  void Function(String snapshotId)? onUnreadableSnapshot,
  void Function(int rows)? onFillPageForTest,
  Future<void> Function(int inserted)? afterFillInsertForTest,
  Future<void> Function()? beforeFillCompletionForTest,
  int partitionCutoverTimeoutSeconds = defaultPartitionCutoverTimeoutSeconds,
  Future<void> Function(Transaction, bool)? beforeBackfillWriteForTest,
  int? backfillWriteTimeoutInSecondsForTest,
}) async {
  final List<SchemaStep> steps;
  try {
    steps = schemaSteps;
  } catch (_) {
    throw const SchemaStepException(1);
  }
  await applySchemaSteps(
    session,
    steps,
    lockTimeout: lockTimeout,
    partitionCutoverTimeoutSeconds: partitionCutoverTimeoutSeconds,
  );
  await backfillSecretReuse(
    session,
    beforeWriteForTest: beforeBackfillWriteForTest,
    writeTimeoutInSecondsForTest: backfillWriteTimeoutInSecondsForTest,
  );
  try {
    await runMatcherDigestFill(
      session,
      lockTimeout: fillLockTimeout,
      onUnreadable: onUnreadableSnapshot,
      onPageForTest: onFillPageForTest,
      afterInsertForTest: afterFillInsertForTest,
      beforeCompletionForTest: beforeFillCompletionForTest,
    );
  } catch (error) {
    throw SchemaStepException(matcherDigestStepVersion, _classify(error));
  }
}
