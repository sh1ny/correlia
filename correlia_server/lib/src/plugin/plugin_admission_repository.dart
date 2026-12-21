import 'dart:convert';

import 'package:serverpod/serverpod.dart';

import 'slot_scheduler.dart';

typedef PluginAdmission = ({PluginKey key, String name, String? version});

/// Queries due plugin definitions without retaining waiting state in memory.
final class PluginAdmissionRepository {
  const PluginAdmissionRepository(this.session, this.hostInstanceId);
  final Session session;
  final String hostInstanceId;

  /// Finds the next due, runnable definition, wrapping the key order once.
  ///
  /// When [respectOutputLimit] is false, this identifies waiting demand even
  /// when its output has exhausted its own slots.
  /// Project the earliest queued row's identity in this query: a later lookup
  /// may fail or find the row already delivered after a slot was taken. Use
  /// correlia_queue_snapshot, not a direct jsonb cast, so a NUL in opaque
  /// config cannot block every sweep. Launch still reads the original text.
  Future<PluginAdmission?> next({
    required PluginKey? cursor,
    required Iterable<PluginKey> running,
    bool respectOutputLimit = true,
    int outputLimit = 4,
  }) async {
    final active = running.toList(growable: false);
    final counts = <String, int>{};
    for (final key in active) {
      counts.update(key.outputId, (count) => count + 1, ifAbsent: () => 1);
    }
    final runningJson = jsonEncode({
      for (final key in active) '${key.outputId}/${key.digest}': true,
    });
    Future<PluginAdmission?> query(bool wrap) async {
      final rows = await session.db.unsafeQuery(
        '''
        WITH candidate AS (
        SELECT o.output_id, o.definition_digest
        FROM outbox o
        LEFT JOIN plugin_definition_health h
          ON h."hostInstanceId"=@host AND h."outputId"=o.output_id::text
          AND h."definitionDigest"=o.definition_digest
        WHERE o.output_kind='plugin' AND o.status='queued'
          AND (o.next_attempt_at IS NULL OR o.next_attempt_at<=clock_timestamp())
          AND (h."nextStartAt" IS NULL OR h."nextStartAt"<=clock_timestamp())
          AND NOT (CAST(@running AS jsonb) ? (o.output_id::text || '/' || o.definition_digest))
          AND (NOT @respect OR COALESCE((CAST(@counts AS jsonb)->>o.output_id::text)::int,0)<@limit)
          AND (CAST(@cursorOutput AS text) IS NULL OR
            (o.output_id::text,o.definition_digest) ${wrap ? '<=' : '>'} (CAST(@cursorOutput AS text),CAST(@cursorDigest AS text)))
        GROUP BY o.output_id, o.definition_digest
        ORDER BY o.output_id::text, o.definition_digest LIMIT 1)
        SELECT c.output_id::text, c.definition_digest, def->>'plugin', def->>'version'
        FROM candidate c
        CROSS JOIN LATERAL (
          SELECT o.config_snapshot_id FROM outbox o
          WHERE o.output_id=c.output_id AND o.definition_digest=c.definition_digest
            AND o.output_kind='plugin' AND o.status='queued'
          ORDER BY o.created_at,o.delivery_id LIMIT 1
        ) pin
        JOIN ingest_config_snapshot s ON s."snapshotId"=pin.config_snapshot_id
        CROSS JOIN LATERAL jsonb_array_elements(correlia_queue_snapshot(s."publicJson")->'outputs') def
        WHERE def->>'id'=c.output_id::text AND def->>'kind'='plugin' LIMIT 1''',
        parameters: QueryParameters.named({
          'host': hostInstanceId,
          'running': runningJson,
          'respect': respectOutputLimit,
          'counts': jsonEncode(counts),
          'limit': outputLimit,
          'cursorOutput': cursor?.outputId,
          'cursorDigest': cursor?.digest,
        }),
        timeoutInSeconds: 5,
      );
      return rows.isEmpty
          ? null
          : (
              key: PluginKey(
                rows.single[0] as String,
                rows.single[1] as String,
              ),
              name: rows.single[2] as String,
              version: rows.single[3] as String?,
            );
    }

    return await query(false) ?? (cursor == null ? null : await query(true));
  }
}
