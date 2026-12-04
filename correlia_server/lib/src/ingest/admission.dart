import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';
import '../event/identity.dart' show transportKey;

import '../pipeline/storage_budget.dart';
import '../schema/ingest_records.dart';
import 'bootstrap.dart';

/// The committed result of a delivery admission.
enum AdmissionOutcome {
  accepted,
  duplicate,
  conflict,
  unauthorized,
  inboxPressure,
  storagePressure,
  outputPressure,
}

/// Compares fixed-length credential digests without an early mismatch exit.
bool constantTimeDigestEquals(String left, String right) {
  if (left.length != 64 || right.length != 64) return false;
  var difference = 0;
  for (var i = 0; i < 64; i++) {
    difference |= left.codeUnitAt(i) ^ right.codeUnitAt(i);
  }
  return difference == 0;
}

/// Atomically rechecks source authorization and reserves transport evidence.
final class IngestAdmission {
  /// Creates an admission repository for [session].
  const IngestAdmission(
    this.session, {
    this.window = const Duration(minutes: 10),
    this.afterReservationConflictForTest,
    this.beforeCapacityLockForTest,
    this.beforeRawInsertForTest,
    this.reservationElapsedForTest,
  });

  /// The session used for database operations.
  final Session session;

  /// The non-sliding transport deduplication window.
  final Duration window;

  /// Pauses after an existing transport reservation wins the insert.
  final Future<void> Function()? afterReservationConflictForTest;

  /// Lets a contention fixture identify the transaction before it waits.
  final Future<void> Function(Transaction)? beforeCapacityLockForTest;

  /// Observes accepted admission while its pending-count reservation is held.
  final Future<void> Function(Transaction)? beforeRawInsertForTest;

  /// Supplies elapsed reservation time in deterministic database tests.
  final Duration Function()? reservationElapsedForTest;

  /// Stores a delivery or returns its existing reservation's outcome.
  Future<AdmissionOutcome> admit({
    required String sourceId,
    required String kind,
    required SourceCredential credential,
    required bool pathToken,
    required Uint8List body,
    required String contentType,
    required DateTime observedAt,
    String? idempotencyKey,
  }) async {
    final bodyDigest = sha256.convert(body);
    final digest = bodyDigest.toString();
    final key = transportKey(
      sourceInstance: sourceId,
      idempotencyKey: idempotencyKey,
      bodySha256: idempotencyKey == null
          ? Uint8List.fromList(bodyDigest.bytes)
          : null,
    );
    final rawId = const Uuid().v4();
    return session.db.transaction((tx) async {
      await session.db.unsafeSimpleExecute(
        "SET LOCAL statement_timeout = '5s'",
        transaction: tx,
      );
      await session.db.unsafeSimpleExecute(
        "SET LOCAL lock_timeout = '5s'",
        transaction: tx,
      );
      final sources = await session.db.unsafeQuery(
        '''SELECT enabled, "allowPathToken", kind FROM ingest_source
        WHERE "sourceId"=CAST(@source AS uuid) AND mode='webhook' FOR SHARE''',
        parameters: QueryParameters.named({'source': sourceId}),
        transaction: tx,
        timeoutInSeconds: 5,
      );
      if (sources.isEmpty ||
          sources.single[0] != true ||
          sources.single[2] != kind ||
          (pathToken && sources.single[1] != true)) {
        return AdmissionOutcome.unauthorized;
      }
      final credentials = await session.db.unsafeQuery(
        '''SELECT digest,type,"notBefore","notAfter" FROM ingest_source_credential
        WHERE "sourceId"=CAST(@source AS uuid) AND reference=@reference''',
        parameters: QueryParameters.named({
          'source': sourceId,
          'reference': credential.reference,
        }),
        transaction: tx,
        timeoutInSeconds: 5,
      );
      if (credentials.singleOrNull case final row?) {
        if (row[1] != credential.type.name ||
            (row[2] as DateTime?)?.toUtc() != credential.notBefore ||
            (row[3] as DateTime?)?.toUtc() != credential.notAfter ||
            !credential.validAt(observedAt) ||
            !constantTimeDigestEquals(row[0]! as String, credential.digest)) {
          return AdmissionOutcome.unauthorized;
        }
      } else {
        return AdmissionOutcome.unauthorized;
      }
      final params = QueryParameters.named({
        'source': sourceId,
        'key': key,
        'digest': digest,
        'now': observedAt,
        'expires': observedAt.add(window),
        'raw': rawId,
      });
      final ticket =
          (await session.db.unsafeQuery(
                '''SELECT CASE WHEN p.disk_budget_bytes IS NOT NULL AND NOT EXISTS (
          SELECT 1 FROM transport_keys WHERE "sourceId"=@source::uuid
            AND "key"=@key AND "expiresAt">@now
        ) THEN correlia_storage_measure() END FROM pipeline_queue_policy p''',
                parameters: QueryParameters.named({
                  'source': sourceId,
                  'key': key,
                  'now': observedAt,
                }),
                transaction: tx,
                timeoutInSeconds: 5,
              )).single[0]
              as String?;
      final candidate = await tx.createSavepoint();
      Future<void> refuse() async {
        await session.db.unsafeQuery(
          'SELECT correlia_check_refused_raw_receipt(@receipt)',
          parameters: QueryParameters.named({'receipt': observedAt}),
          transaction: tx,
          timeoutInSeconds: 5,
        );
        await candidate.rollback();
        await publishStorageSample(session, tx, ticket);
      }

      final stopwatch = reservationElapsedForTest == null
          ? (Stopwatch()..start())
          : null;
      Duration remainingReservationTime() {
        final elapsed = reservationElapsedForTest?.call() ?? stopwatch!.elapsed;
        final remaining = const Duration(seconds: 5) - elapsed;
        if (remaining <= Duration.zero) {
          throw StateError('Transport reservation deadline exceeded');
        }
        return remaining;
      }

      var narrowedTimeout = false;
      Future<void> limitReservationWait() async {
        final left = remainingReservationTime().inMilliseconds.clamp(1, 5000);
        await session.db.unsafeSimpleExecute(
          "SET LOCAL statement_timeout='${left}ms'; SET LOCAL lock_timeout='${left}ms'",
          transaction: tx,
          timeoutInSeconds: 5,
        );
        narrowedTimeout = true;
        remainingReservationTime();
      }

      // The transaction already sets a five-second limit for the first insert.
      // The locked read and every retry share what remains of that allowance.
      bool inserted;
      while (true) {
        if (narrowedTimeout) await limitReservationWait();
        inserted = (await session.db.unsafeQuery(
          '''INSERT INTO transport_keys
("sourceId", "key", "bodySha256", "firstSeenAt", "expiresAt", "rawObservedAt", "rawId")
VALUES (CAST(@source AS uuid), @key, @digest, @now, @expires, @now, CAST(@raw AS uuid))
ON CONFLICT ("sourceId", "key") DO NOTHING RETURNING "key"''',
          parameters: params,
          transaction: tx,
          timeoutInSeconds: 5,
        )).isNotEmpty;
        remainingReservationTime();
        if (inserted) break;
        await afterReservationConflictForTest?.call();
        await limitReservationWait();
        final existing = await session.db.unsafeQuery(
          '''SELECT "bodySha256", "expiresAt" FROM transport_keys
WHERE "sourceId"=CAST(@source AS uuid) AND "key"=@key FOR UPDATE''',
          parameters: QueryParameters.named({'source': sourceId, 'key': key}),
          transaction: tx,
          timeoutInSeconds: 5,
        );
        remainingReservationTime();
        if (existing.singleOrNull case final row?) {
          if ((row[1] as DateTime).isAfter(observedAt)) {
            return row[0] == digest
                ? AdmissionOutcome.duplicate
                : AdmissionOutcome.conflict;
          }
          break;
        }
        // Maintenance may delete the expired winner after the insert lost.
      }
      if (narrowedTimeout) {
        await session.db.unsafeSimpleExecute(
          "SET LOCAL statement_timeout='5s'; SET LOCAL lock_timeout='5s'",
          transaction: tx,
          timeoutInSeconds: 5,
        );
      }
      final beforeCapacityLock = beforeCapacityLockForTest;
      if (beforeCapacityLock != null) await beforeCapacityLock(tx);
      final pressure = (await session.db.unsafeQuery(
        'SELECT correlia_reserve_raw(1)',
        transaction: tx,
        timeoutInSeconds: beforeCapacityLock == null ? 5 : 300,
      )).single[0];
      if (pressure != null) {
        await refuse();
        return switch (pressure) {
          'inbox' => AdmissionOutcome.inboxPressure,
          'storage' => AdmissionOutcome.storagePressure,
          'output' => AdmissionOutcome.outputPressure,
          _ => throw StateError('Unknown pressure code'),
        };
      }
      if (!inserted) {
        await session.db.unsafeExecute(
          '''UPDATE transport_keys SET "bodySha256"=@digest,
"firstSeenAt"=@now, "expiresAt"=@expires, "rawObservedAt"=@now, "rawId"=CAST(@raw AS uuid)
WHERE "sourceId"=CAST(@source AS uuid) AND "key"=@key''',
          parameters: params,
          transaction: tx,
          timeoutInSeconds: 5,
        );
      }
      await beforeRawInsertForTest?.call(tx);
      await IngestRecords(session).insertRaw(
        RawInboxRecord(
          identity: RawIdentity(observedAt, rawId),
          sourceId: sourceId,
          body: body,
          bodySha256: digest,
          contentType: contentType,
        ),
        transaction: tx,
      );
      if (!await settleStorageAdmission(session, tx, ticket)) {
        await refuse();
        return AdmissionOutcome.storagePressure;
      }
      await candidate.release();
      return AdmissionOutcome.accepted;
    });
  }
}
