import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/event.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:postgres/postgres.dart';

import 'evidence.dart';
import 'observations.dart';
import 'private_server.dart';
import 'run_directory.dart';

const _proofLimit = Duration(seconds: 2);

/// The exact raw receipt independently obtained after admitting the Thanos input.
Future<({String id, DateTime time})> thanosReceipt(
  DemoRun run,
  DemoServerSession server,
  DemoObservation observation,
) => _readPrivate(run, server, 'Thanos receipt', (tx) async {
  final rows = await tx.execute(
    Sql.named('''
SELECT r.raw_id::text, r.observed_at
FROM transport_keys k
JOIN raw_inbox r ON (r.observed_at, r.raw_id) = (k."rawObservedAt", k."rawId")
WHERE k."sourceId" = CAST(@source AS uuid) AND k."key" = @transport
  AND k."bodySha256" = @sha AND r.source_id = CAST(@source AS uuid)
'''),
    parameters: {
      'source': observation.source.id,
      'transport': transportKey(
        sourceInstance: observation.source.id,
        idempotencyKey: observation.transportId,
      ),
      'sha': sha256.convert(observation.body).toString(),
    },
  );
  requireDemo(rows.length, 1, 'Thanos receipt', 'exact raw rows');
  return (id: rows.single[0]! as String, time: rows.single[1]! as DateTime);
});

/// Reads the fingerprint behind each public console row ID. No RPC change.
Future<Map<int, ({String fingerprint, int version})>> consoleFingerprints(
  DemoRun run,
  DemoServerSession server,
) => _readPrivate(run, server, 'console snapshot', (tx) async {
  final rows = await tx.execute(
    "SELECT id, fingerprint, version FROM alerts WHERE tenant='default' AND status='firing' ORDER BY id LIMIT 5",
  );
  return {
    for (final row in rows)
      row[0]! as int: (fingerprint: row[1]! as String, version: row[2]! as int),
  };
});

/// The console origin and rotation the key-check row records, and the
/// number of live sessions, read from the run's own database.
Future<({String origin, int rotation, int live})> demoAccessState(
  DemoRun run,
  DemoServerSession server,
) => _readPrivate(run, server, 'access state', (tx) async {
  final key = await tx.execute(
    'SELECT "consoleOrigin", rotation FROM access_key_check WHERE slot = 1',
  );
  final live = await tx.execute(
    'SELECT count(*)::int FROM person_session WHERE "endedAt" IS NULL',
  );
  return (
    origin: key.single[0]! as String,
    rotation: key.single[1]! as int,
    live: live.single[0]! as int,
  );
});

/// The public handles of [address]'s live sessions, as the browser
/// carries them (base64url without padding).
Future<List<String>> demoSessionHandles(
  DemoRun run,
  DemoServerSession server,
  String address,
) => _readPrivate(run, server, 'session handles', (tx) async {
  final rows = await tx.execute(
    Sql.named(
      'SELECT s.handle FROM person_session s JOIN person p '
      'ON p.id = s."personId" WHERE p.email = @address '
      'AND s."endedAt" IS NULL',
    ),
    parameters: {'address': address},
  );
  return [
    for (final row in rows)
      base64Url.encode(row[0]! as List<int>).replaceAll('=', ''),
  ];
});

Future<T> _readPrivate<T>(
  DemoRun run,
  DemoServerSession server,
  String scenario,
  Future<T> Function(TxSession) select,
) async {
  requireDemo(server.owner.isCurrent, true, scenario, 'live server');
  final clock = Stopwatch()..start();
  final root = run.directory.resolveSymbolicLinksSync();
  final pg = p.join(root, 'pgdata');
  final lines = File(p.join(pg, 'postmaster.pid')).readAsLinesSync();
  requireDemo(
    lines.length >= 5 &&
        lines[1] == pg &&
        p.normalize(p.join(pg, lines[4])) == p.join(root, 'run'),
    true,
    scenario,
    'private database path',
  );
  final port = int.parse(lines[3]);
  final db = await Connection.open(
    Endpoint(
      // The demo runs from correlia_server. Avoid exceeding Linux sun_path
      // with the absolute path of a deep worktree.
      host: p.relative(p.join(root, 'run', '.s.PGSQL.$port')),
      port: port,
      database: 'correlia',
      username: 'postgres',
      isUnixSocket: true,
    ),
    settings: const ConnectionSettings(
      sslMode: SslMode.disable,
      connectTimeout: _proofLimit,
      queryTimeout: _proofLimit,
    ),
  );
  try {
    return await db
        .runTx((tx) async {
          await tx.execute('SET TRANSACTION READ ONLY');
          final details = await tx.execute(
            "SELECT current_setting('data_directory'), inet_server_addr()::text",
          );
          requireDemo(
            details.single[0] == pg && details.single[1] == null,
            true,
            scenario,
            'owned Unix database',
          );
          return select(tx);
        })
        .timeout(_proofLimit - clock.elapsed);
  } finally {
    await db.close(force: true);
  }
}
