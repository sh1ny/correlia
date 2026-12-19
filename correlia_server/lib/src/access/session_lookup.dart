/// The database session lookup (D3, D10).
library;

import 'dart:typed_data';

import 'package:serverpod/serverpod.dart';

import 'access_pipeline.dart';
import 'session_secret.dart';

/// How long a session lives after its last recorded use.
const sessionIdleLimit = Duration(hours: 12);

/// How long a session lives after sign-in, whatever its use.
const sessionAbsoluteLimit = Duration(days: 7);

/// The least time between two recorded uses of one session.
const sessionTouchInterval = Duration(minutes: 1);

/// Reads the cookie's session and its person from the database, on the
/// database clock.
final class DatabaseSessionLookup implements SessionLookup {
  /// A lookup on [session]'s database.
  DatabaseSessionLookup(this.session);

  /// The call's Serverpod session.
  final Session session;

  /// What the lookup read, for the test hook: `none`, `session` or
  /// `session+person`.
  String read = 'none';

  @override
  Future<SessionLookupResult> find(String cookieSecret) async {
    final bytes = parseSessionSecret(cookieSecret);
    if (bytes == null) return const NoSession('malformed');
    read = 'session';
    final rows = await session.db.unsafeQuery(
      '''
      SELECT s.id, s."personId", s.handle, s."endedAt" IS NOT NULL,
        s."lastUsedAt" <= correlia_now() - make_interval(secs => @idle)
          OR s."createdAt" <= correlia_now() - make_interval(secs => @absolute),
        s."lastUsedAt" <= correlia_now() - make_interval(secs => @touch),
        p."role", p."state"
      FROM person_session s JOIN person p ON p.id = s."personId"
      WHERE s."tokenDigest" = @digest
      ''',
      parameters: QueryParameters.named({
        'digest': sessionDigest(bytes),
        'idle': sessionIdleLimit.inSeconds,
        'absolute': sessionAbsoluteLimit.inSeconds,
        'touch': sessionTouchInterval.inSeconds,
      }),
    );
    if (rows.isEmpty) return const NoSession('unknown');
    read = 'session+person';
    final row = rows.single;
    final sessionId = row[0]! as int;
    if (row[3]! as bool) return const NoSession('signed_out');
    if (row[7] != 'active') return const NoSession('signed_out');
    if (row[4]! as bool) {
      // Upkeep, not the call's change: the found expiry is recorded.
      await session.db.unsafeExecute(
        '''
        UPDATE person_session SET "endedAt" = correlia_now(), "endReason" = 'expired'
        WHERE id = @id AND "endedAt" IS NULL
        ''',
        parameters: QueryParameters.named({'id': sessionId}),
      );
      return const NoSession('expired');
    }
    final handle = row[2]! as Uint8List;
    return FoundSession(
      personId: row[1]! as int,
      sessionId: sessionId,
      handle: base64UrlNoPad(handle),
      storedRole: row[6]! as String,
      touchDue: row[5]! as bool,
    );
  }

  @override
  Future<void> touch(FoundSession found) => session.db.unsafeExecute(
    '''
    UPDATE person_session SET "lastUsedAt" = correlia_now()
    WHERE id = @id AND "endedAt" IS NULL
      AND "lastUsedAt" <= correlia_now() - make_interval(secs => @touch)
    ''',
    parameters: QueryParameters.named({
      'id': found.sessionId,
      'touch': sessionTouchInterval.inSeconds,
    }),
  );
}
