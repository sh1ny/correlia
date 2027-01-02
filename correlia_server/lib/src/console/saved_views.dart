import 'dart:convert';

import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';

import '../event/validation.dart';
import '../generated/protocol.dart';
import '../people/people.dart';
import '../people/team_access.dart';
import 'incident_read_budget.dart';
import 'incident_search.dart';

/// The saved incident views of one person, whom nobody else can name.
///
/// No refusal repeats a name, an address or an ID.
abstract final class SavedViews {
  static const _limit = 10;
  static const _maxName = 64;
  static const _maxBytes = 4096;

  /// The lists that the console always offers.
  static const _builtIn = {
    'all incidents',
    'waiting for my teams',
    'acknowledged by me',
  };

  static String _fold(String name) => name.toLowerCase();

  /// Adds a view for the caller, unless the trimmed [name] is taken or there
  /// are ten.
  ///
  /// Throws an [IncidentConsoleException] for the first thing that is wrong.
  static Future<void> save(
    Session session,
    String name,
    String description,
  ) async {
    // Trimming would hide a line break at either end.
    final label = _checked(
      'invalid_view_name',
      () => IncidentSearch.plain(
        IncidentSearch.plain(name, max: name.length).trim(),
        min: 1,
        max: _maxName,
      ),
    );
    _checked('invalid_view_description', () {
      IncidentSearch.plain(description, min: 1, max: _maxBytes);
      if (utf8.encode(description).length > _maxBytes) {
        throw const EventFieldError('description', 'too_long');
      }
    });
    await _asCaller(session, (query, person) async {
      final taken = {
        for (final row in await query(
          'SELECT name FROM incident_view WHERE person_id=@person::uuid',
          {'person': person},
        ))
          _fold(row[0] as String),
      };
      if (_builtIn.contains(_fold(label)) || taken.contains(_fold(label))) {
        throw IncidentConsoleException(code: 'duplicate_view_name');
      }
      if (taken.length >= _limit) {
        throw IncidentConsoleException(code: 'view_limit');
      }
      await query(
        'INSERT INTO incident_view (person_id,name,description) '
        'VALUES (@person::uuid,@name,@description)',
        {'person': person, 'name': label, 'description': description},
      );
    });
  }

  /// Removes the caller's view [id], if they have it.
  static Future<void> remove(Session session, String id) => _asCaller(
    session,
    (query, person) async {
      // PostgreSQL has no text with this character, so no view has the ID.
      if (id.contains('\u0000')) return;
      await query(
        // An ID is compared as text, so a wrong one is no error.
        'DELETE FROM incident_view '
        'WHERE person_id=@person::uuid AND id::text=@id',
        {'person': person, 'id': id},
      );
    },
  );

  /// The views of the person that [scope] is for, in the order of their names.
  static Future<List<ConsoleSavedView>> read(
    IncidentReadSql sql,
    ReadScope scope,
  ) async =>
      [
        for (final row in await sql.query(
          'SELECT id::text,name,description FROM incident_view '
          'WHERE person_id=@callerId::uuid',
          {'callerId': scope.parameters['callerId']},
        ))
          ConsoleSavedView(
            id: row[0] as String,
            name: row[1] as String,
            description: row[2] as String,
          ),
      ]..sort(
        (a, b) => switch (_fold(a.name).compareTo(_fold(b.name))) {
          0 => a.id.compareTo(b.id),
          final order => order,
        },
      );

  static T _checked<T>(String code, T Function() check) {
    try {
      return check();
    } on EventValidationError {
      throw IncidentConsoleException(code: code);
    }
  }

  /// Runs [change] while the caller stays active and no other change of their
  /// views runs.
  static Future<void> _asCaller(
    Session session,
    Future<void> Function(
      Future<DatabaseResult> Function(String, Map<String, Object?>) query,
      String person,
    )
    change,
  ) => session.db.transaction((tx) async {
    Future<DatabaseResult> query(String sql, Map<String, Object?> values) =>
        session.db.unsafeQuery(
          sql,
          parameters: QueryParameters.named(values),
          transaction: tx,
        );
    final found = await query(
      'SELECT id::text FROM person '
      'WHERE "authUserId"=@caller::uuid AND active FOR UPDATE',
      {'caller': session.authenticated!.authUserId.uuid},
    );
    if (found.isEmpty) throw People.notSignedIn;
    await change(query, found.single[0] as String);
  });
}
