import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';

/// The last migration before this change; the migrated schema starts here.
const _baseMigration = '20261123201822967-icinga2-stream-admission';

/// The tables this change adds.
const _accessTables = [
  'access_budget',
  'access_event',
  'access_key_check',
  'first_admin',
  'person',
  'person_session',
  'sign_in_code',
];

/// Every index the access tables need, as `table(columns) unique?`.
const _expectedIndexes = {
  'access_budget(name) unique',
  'access_event(subjectPersonId,occurredAt)',
  'access_key_check(slot) unique',
  'first_admin(slot) unique',
  'person(emailKey) unique',
  'person(emailSort,id)',
  'person(nameSort,id)',
  'person(role,state)',
  'person(state,id)',
  'person_session(endedAt)',
  'person_session(endedAt,createdAt)',
  'person_session(endedAt,lastUsedAt)',
  'person_session(handle) unique',
  'person_session(personId,endedAt)',
  'person_session(tokenDigest) unique',
  'sign_in_code(expiresAt)',
  'sign_in_code(personId) unique',
};

/// The columns of [tables] in [schema], as `table.column type nullable?`.
Future<List<String>> _columns(Session session, String schema) async {
  final rows = await session.db.unsafeQuery(
    '''
    SELECT table_name, column_name, data_type, is_nullable
    FROM information_schema.columns
    WHERE table_schema = @schema AND table_name = ANY(@tables)
    ORDER BY table_name, column_name
    ''',
    parameters: QueryParameters.named({
      'schema': schema,
      'tables': _accessTables,
    }),
  );
  return [
    for (final r in rows)
      '${r[0]}.${r[1]} ${r[2]}${r[3] == 'YES' ? ' nullable' : ''}',
  ];
}

/// The non-primary indexes of the access tables in [schema].
Future<Set<String>> _indexes(Session session, String schema) async {
  final rows = await session.db.unsafeQuery(
    '''
    SELECT t.relname,
      (SELECT string_agg(a.attname, ',' ORDER BY k.ord)
         FROM unnest(ix.indkey) WITH ORDINALITY AS k(attnum, ord)
         JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = k.attnum),
      ix.indisunique
    FROM pg_index ix
    JOIN pg_class t ON t.oid = ix.indrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    WHERE n.nspname = @schema AND t.relname = ANY(@tables)
      AND NOT ix.indisprimary
    ''',
    parameters: QueryParameters.named({
      'schema': schema,
      'tables': _accessTables,
    }),
  );
  return {
    for (final r in rows) '${r[0]}(${r[1]})${r[2] == true ? ' unique' : ''}',
  };
}

/// The migration folders after [_baseMigration], in registry order.
List<String> _laterMigrations() {
  final registry = File(p.join('migrations', 'migration_registry.txt'))
      .readAsLinesSync()
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty && !line.startsWith('#'))
      .toList();
  return registry.sublist(registry.indexOf(_baseMigration) + 1);
}

String _sql(String migration, String file) =>
    File(p.join('migrations', migration, file)).readAsStringSync();

void main() {
  withServerpod(
    'people tables',
    (builder, _) {
      test('a fresh and a migrated database have the same access tables '
          'and indexes', () async {
        final session = builder.build();
        const migrated = 'people_migrated';
        await session.db.unsafeSimpleExecute(
          'DROP SCHEMA IF EXISTS $migrated CASCADE; CREATE SCHEMA $migrated',
        );
        try {
          final later = _laterMigrations();
          expect(later, isNotEmpty, reason: 'this change adds a migration');
          await session.db.unsafeSimpleExecute(
            'SET search_path TO $migrated;\n'
            '${_sql(_baseMigration, 'definition.sql')}',
          );
          for (final migration in later) {
            await session.db.unsafeSimpleExecute(
              'SET search_path TO $migrated;\n'
              '${_sql(migration, 'migration.sql')}',
            );
          }
          await session.db.unsafeSimpleExecute('SET search_path TO public');

          final fresh = await _indexes(session, 'public');
          expect(fresh, _expectedIndexes);
          expect(await _indexes(session, migrated), fresh);
          final freshColumns = await _columns(session, 'public');
          expect(freshColumns, isNotEmpty);
          expect(await _columns(session, migrated), freshColumns);
          expect(
            freshColumns,
            containsAll([
              'person_session.handle bytea',
              'person_session.tokenDigest bytea',
              'access_event.subjectSessionId bigint nullable',
              'access_event.subjectPersonId bigint nullable',
              'person.emailKey text nullable',
              'person.emailSort bytea',
              'person.nameSort bytea',
            ]),
          );
        } finally {
          await session.db.unsafeSimpleExecute(
            'SET search_path TO public; DROP SCHEMA IF EXISTS $migrated CASCADE',
          );
        }
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );

  withServerpod(
    'people lookups',
    (builder, _) {
      test('lookups use an index at 20,000 people', () async {
        final session = builder.build();
        await session.db.unsafeSimpleExecute('''
          INSERT INTO person ("email", "emailKey", "emailSort", "displayName",
            "nameSort", "role", "state", "invitedAt", "codeChallenge",
            "codeHourCount")
          SELECT 'p' || g || '@example.test', 'p' || g || '@example.test',
            convert_to('p' || g || '@example.test', 'UTF8'), 'Person ' || g,
            convert_to('person ' || g, 'UTF8'), 'viewer',
            CASE WHEN g % 10 = 0 THEN 'removed' ELSE 'active' END,
            '2026-12-18 00:00:00', 0, 0
          FROM generate_series(1, 20000) g;
          INSERT INTO person_session ("personId", "tokenDigest", "handle",
            "createdAt", "lastUsedAt", "endedAt", "browser")
          SELECT id, sha256(convert_to('t' || id, 'UTF8')),
            sha256(convert_to('h' || id, 'UTF8')), '2026-12-18 00:00:00',
            '2026-12-18 00:00:00',
            CASE WHEN id % 2 = 0 THEN TIMESTAMP '2026-12-18 01:00:00' END,
            'test'
          FROM person;
          INSERT INTO sign_in_code ("personId", "challenge", "codeHmac",
            "expiresAt", "wrongTries")
          SELECT id, 1, sha256(convert_to('c' || id, 'UTF8')),
            '2026-12-18 00:10:00', 0
          FROM person WHERE id % 4 = 0;
          INSERT INTO access_event ("occurredAt", "kind", "actorRef",
            "subjectPersonId", "eventCount")
          SELECT '2026-12-18 00:00:00', 'signedIn', 'person:' || id, id, 1
          FROM person;
          ANALYZE person; ANALYZE person_session; ANALYZE sign_in_code;
          ANALYZE access_event;
        ''');
        const lookups = {
          'by address': '''SELECT id FROM person
            WHERE "emailKey" = 'p777@example.test' ''',
          'by address prefix':
              '''SELECT id FROM person WHERE "emailSort" >= convert_to('p77', 'UTF8')
            AND "emailSort" < convert_to('p78', 'UTF8')
            ORDER BY "emailSort", id LIMIT 101''',
          'by name prefix':
              '''SELECT id FROM person WHERE "nameSort" >= convert_to('person 77', 'UTF8')
            AND "nameSort" < convert_to('person 78', 'UTF8')
            ORDER BY "nameSort", id LIMIT 101''',
          'by secret digest': '''SELECT id FROM person_session
            WHERE "tokenDigest" = sha256(convert_to('t777', 'UTF8'))''',
          'by handle': '''SELECT id FROM person_session
            WHERE "handle" = sha256(convert_to('h777', 'UTF8'))''',
          'by person': '''SELECT id FROM person_session
            WHERE "personId" = 777 AND "endedAt" IS NULL''',
          'by idle expiry': '''SELECT id FROM person_session
            WHERE "endedAt" IS NULL AND "lastUsedAt" < '2026-12-17 00:00:00' ''',
          'by absolute expiry': '''SELECT id FROM person_session
            WHERE "endedAt" IS NULL AND "createdAt" < '2026-12-17 00:00:00' ''',
          'by code expiry': '''SELECT id FROM sign_in_code
            WHERE "expiresAt" < '2026-12-17 00:00:00' ''',
          'events by person': '''SELECT id FROM access_event
            WHERE "subjectPersonId" = 777 ORDER BY "occurredAt" DESC LIMIT 20''',
        };
        for (final MapEntry(key: name, value: sql) in lookups.entries) {
          final plan = (await session.db.unsafeQuery(
            'EXPLAIN $sql',
          )).map((r) => r[0]! as String).join('\n');
          expect(plan, contains('Index'), reason: '$name:\n$plan');
          expect(plan, isNot(contains('Seq Scan')), reason: '$name:\n$plan');
        }
      });
    },
    testGroupTagsOverride: ['db'],
  );
}
