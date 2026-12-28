import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import 'people.dart';

/// The registered teams and pages of their members, for installation admins.
///
/// Every call checks the caller's role before it looks at any input, so nobody
/// else learns whether a key, a person or a value is valid. Then it runs one
/// statement. Nothing here may lock a team `FOR UPDATE`: opening an incident
/// would wait for it (ADR 0060).
abstract final class Teams {
  /// The most teams or members in one reply.
  static const _page = 50;

  /// Registers [key], which never changes and can never be deleted.
  ///
  /// It applies at the next read to every alert that already has the key as
  /// its `team` label. The caller does not join the team.
  static Future<TeamInfo> create(
    Session session,
    String key,
    String name,
  ) async {
    await People.requireAdmin(session);
    final rows = await _query(
      session,
      'INSERT INTO team (key,name) VALUES (@key,@name) '
      'ON CONFLICT (key) DO NOTHING RETURNING key,name',
      {'key': checkedKey(key), 'name': _checkedName(name)},
    );
    return rows.isEmpty
        ? throw TeamException(reason: TeamRefusal.keyTaken)
        : _team(rows.single);
  }

  /// Changes the display name of the team with [key], and nothing else.
  static Future<TeamInfo> rename(
    Session session,
    String key,
    String name,
  ) async {
    await People.requireAdmin(session);
    final rows = await _query(
      session,
      'UPDATE team SET name=@name WHERE key=@key RETURNING key,name',
      {'key': checkedKey(key), 'name': _checkedName(name)},
    );
    return rows.isEmpty ? throw unknown : _team(rows.single);
  }

  /// The first 50 teams whose name starts with [prefix], whatever the case.
  ///
  /// Every character of [prefix] stands for itself. An empty one matches all.
  static Future<List<TeamInfo>> search(Session session, String prefix) async {
    await People.requireAdmin(session);
    if (!_isText(prefix)) {
      throw TeamException(reason: TeamRefusal.invalidPrefix);
    }
    final rows = await _query(
      session,
      '''
SELECT key,name FROM team
WHERE lower(name) COLLATE "C" LIKE lower(@prefix::text)||'%' ESCAPE '!'
ORDER BY lower(name) COLLATE "C",key COLLATE "C" LIMIT $_page''',
      {
        'prefix': prefix.replaceAllMapped(
          RegExp('[!%_]'),
          (match) => '!${match[0]}',
        ),
      },
    );
    return [for (final row in rows) _team(row)];
  }

  /// The next 50 people with a role in the team with [key], by person ID.
  ///
  /// [after] is the `next` of the page before, or null to start. That person
  /// need not be a member any more.
  static Future<TeamMemberPage> listMembers(
    Session session,
    String key,
    String? after,
  ) async {
    await People.requireAdmin(session);
    checkedKey(key);
    if (after != null && !_personId.hasMatch(after)) {
      throw TeamException(reason: TeamRefusal.invalidCursor);
    }
    // A team without members gives one row without a person.
    final rows = await _query(
      session,
      '''
SELECT t.key,t.name,m.id::text,m.email,m.role FROM team t LEFT JOIN LATERAL (
  SELECT p.id,p.email,g.role FROM team_member g JOIN person p ON p.id=g.person_id
  WHERE g.team_id=t.key AND g.person_id>@after::uuid
  ORDER BY g.person_id LIMIT ${_page + 1}
) m ON true WHERE t.key=@key ORDER BY m.id''',
      {'key': key, 'after': after ?? '00000000-0000-0000-0000-000000000000'},
    );
    if (rows.isEmpty) throw unknown;
    final members = [
      for (final row in rows.take(_page))
        if (row[2] case final String id)
          TeamMemberInfo(
            personId: id,
            email: row[3] as String,
            role: row[4] as String,
          ),
    ];
    return TeamMemberPage(
      team: _team(rows.first),
      members: members,
      next: rows.length > _page ? members.last.personId : null,
    );
  }

  /// The refusal of a well-formed key that no team has.
  static final unknown = TeamException(reason: TeamRefusal.unknownTeam);

  /// Returns [key] unchanged, or throws when no team can have it.
  static String checkedKey(String key) => _isFilled(key)
      ? key
      : throw TeamException(reason: TeamRefusal.invalidKey);

  static String _checkedName(String name) => _isFilled(name)
      ? name
      : throw TeamException(reason: TeamRefusal.invalidName);

  static final _personId = RegExp(
    r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  );

  static bool _isFilled(String text) => _isText(text) && text.trim() != '';

  /// Whether [text] is up to 128 whole characters without controls.
  static bool _isText(String text) =>
      text.runes.length <= 128 &&
      !text.runes.any(
        (rune) =>
            rune < 0x20 ||
            (rune >= 0x7f && rune < 0xa0) ||
            // Half of a character. PostgreSQL cannot store it.
            (rune >= 0xd800 && rune < 0xe000),
      );

  static Future<DatabaseResult> _query(
    Session session,
    String sql,
    Map<String, Object?> values,
  ) => session.db.unsafeQuery(sql, parameters: QueryParameters.named(values));

  static TeamInfo _team(DatabaseResultRow row) =>
      TeamInfo(key: row[0] as String, name: row[1] as String);
}
