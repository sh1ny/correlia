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

/// Reads who the committed replays are recorded for, oldest first.
Future<List<String>> replayActors(
  DemoRun run,
  DemoServerSession server,
) => _readPrivate(run, server, 'replays', (tx) async {
  final rows = await tx.execute(
    "SELECT actor_kind || ' ' || actor_ref FROM activity WHERE change_kind='dead_letter_replayed' ORDER BY id LIMIT 3",
  );
  return [for (final row in rows) row[0]! as String];
});

/// The ID of the saved code request for [address], or null when there is none.
Future<String?> codeRequest(DemoServerSession server, String address) =>
    _readPrivate(server.run, server, 'sign-in code', (tx) async {
      final rows = await tx.execute(
        Sql.named(
          'SELECT id::text FROM '
          'serverpod_auth_idp_email_account_otp_login_request '
          'WHERE email = @address',
        ),
        parameters: {'address': address},
      );
      return rows.firstOrNull?.first as String?;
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
      // PostgreSQL works from its data directory. Going through that keeps the
      // path within Linux sun_path, however deep the checkout is.
      host: '/proc/${lines[0]}/cwd/${lines[4]}/.s.PGSQL.$port',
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
