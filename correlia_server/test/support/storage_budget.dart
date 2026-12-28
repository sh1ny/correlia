import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

/// The exact account, with an independent sum from the stored evidence.
Future<({int retained, int reserved})> reconcileStorage(Session session) async {
  final actual = (await session.db.unsafeQuery('''
    SELECT retained_bytes,reserved_bytes FROM pipeline_disk_sample
  ''')).single;
  final expected = (await session.db.unsafeQuery(
    '''
    SELECT coalesce((SELECT sum(octet_length(body)) FROM raw_inbox),0)
        + coalesce((SELECT sum(octet_length(payload)) FROM events),0)
        + coalesce((SELECT sum(octet_length(payload)) FROM outbox),0),
      (SELECT count(*) FROM raw_inbox WHERE status='pending')*@allowance::bigint
  ''',
    parameters: QueryParameters.named({'allowance': pipelineFanoutLimit}),
  )).single;
  expect(actual.toList(), expected.toList());
  final wrongChildren = await session.db.unsafeQuery('''
    WITH expected AS (
      SELECT tableoid AS child,sum(octet_length(body)) AS bytes,
        count(*) FILTER(WHERE status='pending')*@allowance::bigint AS reserved
      FROM raw_inbox GROUP BY tableoid
      UNION ALL SELECT tableoid,sum(octet_length(payload)),0 FROM events GROUP BY tableoid
      UNION ALL SELECT tableoid,sum(octet_length(payload)),0 FROM outbox GROUP BY tableoid
    )
    SELECT coalesce(e.child,c.child) FROM expected e FULL JOIN pipeline_storage_child c USING (child)
    WHERE (coalesce(e.bytes,0),coalesce(e.reserved,0)) IS DISTINCT FROM
      (coalesce(c.retained_bytes,0),coalesce(c.reserved_bytes,0))
  ''', parameters: QueryParameters.named({'allowance': pipelineFanoutLimit}));
  expect(wrongChildren, isEmpty);
  return (retained: actual[0]! as int, reserved: actual[1]! as int);
}

/// Installs a deterministic clock and size measurement in an ephemeral database.
Future<void> installStorageFixture(
  Session session,
  DateTime initial, {
  int bytes = 4096,
}) async {
  await session.db.unsafeSimpleExecute('''
    CREATE TABLE storage_fixture (instant timestamptz NOT NULL, bytes bigint NOT NULL);
    INSERT INTO storage_fixture VALUES ('${initial.toIso8601String()}', $bytes);
    CREATE OR REPLACE FUNCTION correlia_now() RETURNS timestamptz
      LANGUAGE sql VOLATILE AS 'SELECT instant FROM storage_fixture';
    CREATE OR REPLACE FUNCTION correlia_measure_database() RETURNS bigint
      LANGUAGE sql VOLATILE AS 'SELECT bytes FROM storage_fixture';
  ''');
  addTearDown(
    () => session.db.unsafeSimpleExecute('''
    CREATE OR REPLACE FUNCTION correlia_now() RETURNS timestamptz
      LANGUAGE sql VOLATILE RETURN pg_catalog.clock_timestamp();
    CREATE OR REPLACE FUNCTION correlia_measure_database() RETURNS bigint
      LANGUAGE sql VOLATILE RETURN pg_database_size(current_database());
    DROP TABLE storage_fixture;
  '''),
  );
}

/// Applies a fixture-only write using the same settlement fence as new admissions.
Future<void> storeFixturePayload(
  Session session,
  String sql, {
  QueryParameters? parameters,
}) => session.db.seedStorageExecute(sql, parameters: parameters);

const _fixtureProcessor = '''SELECT set_config('correlia.processor_version',
  (SELECT CASE WHEN max(version)>=29 THEN '3' WHEN max(version)>=26 THEN '2'
   ELSE '1' END FROM correlia_schema_versions),true)''';

/// Makes metered SQL fixture data explicit without disabling the commit guard.
extension StorageFixtureWrites on Database {
  /// Runs a current processor's fixture mutation with a transaction-local fence.
  Future<int> processFixtureRow(
    String sql, {
    QueryParameters? parameters,
    Transaction? transaction,
  }) {
    Future<int> update(Transaction tx) async {
      await unsafeSimpleExecute(
        _fixtureProcessor,
        transaction: tx,
      );
      return unsafeExecute(sql, parameters: parameters, transaction: tx);
    }

    return transaction == null ? this.transaction(update) : update(transaction);
  }

  /// Clears a fixture table, reclaiming any metered payload in the same commit.
  Future<void> deleteFixtureRows(String table) => transaction((tx) async {
    await processFixtureRow('DELETE FROM "$table"', transaction: tx);
    await unsafeSimpleExecute(
      "SELECT correlia_storage_settle('reclaim')",
      transaction: tx,
    );
  });

  Future<T> _seedStorage<T>(
    Transaction? transaction,
    Future<T> Function(Transaction) write,
  ) {
    Future<T> apply(Transaction tx) async {
      // Upgrade fixtures also seed the predecessor schema before the account
      // exists. Those writes are charged by the seed, not this helper.
      final metered =
          (await unsafeQuery(
                "SELECT to_regprocedure('correlia_storage_measure()') IS NOT NULL",
                transaction: tx,
              )).single[0]!
              as bool;
      final ticket = metered
          ? (await unsafeQuery(
                  'SELECT correlia_storage_measure()',
                  transaction: tx,
                )).single[0]
                as String?
          : null;
      if (metered) {
        await unsafeSimpleExecute(
          _fixtureProcessor,
          transaction: tx,
        );
      }
      final result = await write(tx);
      if (metered) {
        expect(
          (await unsafeQuery(
            "SELECT correlia_storage_settle('accept',@ticket::jsonb)",
            parameters: QueryParameters.named({'ticket': ticket}),
            transaction: tx,
          )).single[0],
          isTrue,
          reason: 'fixture write exceeds the storage budget',
        );
      }
      return result;
    }

    return transaction == null ? this.transaction(apply) : apply(transaction);
  }

  /// Seeds fixture rows and returns their affected row count.
  Future<int> seedStorageExecute(
    String sql, {
    Transaction? transaction,
    QueryParameters? parameters,
    int? timeoutInSeconds,
  }) => _seedStorage(
    transaction,
    (tx) => unsafeExecute(
      sql,
      transaction: tx,
      parameters: parameters,
      timeoutInSeconds: timeoutInSeconds,
    ),
  );

  /// Seeds fixture rows with a multi-statement script.
  Future<int> seedStorageSimpleExecute(
    String sql, {
    Transaction? transaction,
    int? timeoutInSeconds,
  }) => _seedStorage(
    transaction,
    (tx) => unsafeSimpleExecute(
      sql,
      transaction: tx,
      timeoutInSeconds: timeoutInSeconds,
    ),
  );

  /// Seeds fixture rows and returns their `RETURNING` projection.
  Future<DatabaseResult> seedStorageQuery(
    String sql, {
    Transaction? transaction,
    QueryParameters? parameters,
    int? timeoutInSeconds,
  }) => _seedStorage(
    transaction,
    (tx) => unsafeQuery(
      sql,
      transaction: tx,
      parameters: parameters,
      timeoutInSeconds: timeoutInSeconds,
    ),
  );

  /// Seeds fixture rows and returns the last result of a multi-statement script.
  Future<DatabaseResult> seedStorageSimpleQuery(
    String sql, {
    Transaction? transaction,
    int? timeoutInSeconds,
  }) => _seedStorage(
    transaction,
    (tx) => unsafeSimpleQuery(
      sql,
      transaction: tx,
      timeoutInSeconds: timeoutInSeconds,
    ),
  );
}
