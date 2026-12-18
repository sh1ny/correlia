import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';

Future<List<String>> _columns(Session session, String table) async => [
  for (final r in await session.db.unsafeQuery(
    '''
    SELECT column_name, data_type, is_nullable
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = @table
    ORDER BY column_name
    ''',
    parameters: QueryParameters.named({'table': table}),
  ))
    '${r[0]} ${r[1]}${r[2] == 'YES' ? ' nullable' : ''}',
];

void main() {
  withServerpod(
    'key-check and first-admin tables',
    (builder, _) {
      test('the key-check row holds its rotation counter, console origin '
          'and installation id, and only one row fits', () async {
        final session = builder.build();
        expect(
          await _columns(session, 'access_key_check'),
          [
            'checkHmac bytea',
            'consoleOrigin text',
            'id bigint',
            'installationId text',
            'rotation bigint',
            'slot bigint',
          ],
        );
        const row = '''
          INSERT INTO access_key_check ("slot", "checkHmac", "rotation",
            "consoleOrigin", "installationId")
          VALUES (1, '\\x00'::bytea, 0, 'http://localhost:8082',
            '0123456789abcdef0123456789abcdef')''';
        await session.db.unsafeExecute(row);
        await expectLater(
          session.db.unsafeExecute(row),
          throwsA(isA<DatabaseQueryException>()),
        );
      });

      test('the first-admin row holds its token generation, rotation and '
          'writer id, and only one row fits', () async {
        final session = builder.build();
        expect(
          await _columns(session, 'first_admin'),
          containsAll([
            'generation bigint',
            'slot bigint',
            'tokenDigest bytea nullable',
            'tokenRotation bigint',
            'tokenWriterId bytea nullable',
            'claimId bigint nullable',
            'claimChallenge bigint',
            'claimEmail text nullable',
            'claimHmac bytea nullable',
            'claimExpiresAt timestamp without time zone nullable',
            'claimWrongTries bigint',
            'claimLastAt timestamp without time zone nullable',
            'claimHourCount bigint',
            'claimHourStart timestamp without time zone nullable',
          ]),
        );
        const row = '''
          INSERT INTO first_admin ("slot", "generation", "tokenRotation",
            "claimChallenge", "claimWrongTries", "claimHourCount")
          VALUES (1, 0, 0, 0, 0, 0)''';
        await session.db.unsafeExecute(row);
        await expectLater(
          session.db.unsafeExecute(row),
          throwsA(isA<DatabaseQueryException>()),
        );
      });
    },
    testGroupTagsOverride: ['db'],
  );
}
