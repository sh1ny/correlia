import 'dart:convert';

import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:serverpod/serverpod.dart';

/// The ID of made-up source [n], with letters so that its case shows.
String namedSource(int n) => 'abcdef${n}0-0000-4000-8000-00000000000$n';

/// Makes a configuration with only [sources] active, by ID, as a publisher
/// stores it. A null name leaves the field out.
Future<void> publishSourceNames(
  Session session,
  Map<String, String?> sources, {
  bool enabled = true,
}) => session.db.transaction((tx) async {
  await session.db.unsafeSimpleExecute(
    "SET LOCAL correlia.publisher_version = '$configurationPublisherVersion'",
    transaction: tx,
  );
  await session.db.unsafeExecute(
    '''
WITH added AS (INSERT INTO ingest_config_snapshot ("snapshotId",revision,"publicJson")
  SELECT gen_random_uuid()::text,coalesce(max(revision),0)+1,@json
  FROM ingest_config_snapshot RETURNING "snapshotId")
INSERT INTO ingest_active_config (singleton,"snapshotId") SELECT 1,"snapshotId" FROM added
ON CONFLICT (singleton) DO UPDATE SET "snapshotId"=excluded."snapshotId"''',
    parameters: QueryParameters.named({
      'json': jsonEncode({
        'sources': [
          for (final MapEntry(key: id, value: name) in sources.entries)
            {'id': id, 'name': ?name, 'enabled': enabled},
        ],
      }),
    }),
    transaction: tx,
  );
});
