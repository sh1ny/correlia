/* AUTOMATICALLY GENERATED CODE DO NOT MODIFY */
/*   To generate run: "serverpod generate"    */

// ignore_for_file: implementation_imports
// ignore_for_file: library_private_types_in_public_api
// ignore_for_file: non_constant_identifier_names
// ignore_for_file: public_member_api_docs
// ignore_for_file: type_literal_in_constant_pattern
// ignore_for_file: use_super_parameters
// ignore_for_file: invalid_use_of_internal_member

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'package:serverpod_client/serverpod_client.dart' as _isc;

/// The reasons a call about teams can be refused.
enum TeamRefusal implements _isc.SerializableModel {
  /// The key is blank, too long or contains a control.
  invalidKey,

  /// The name is blank, too long or contains a control.
  invalidName,

  /// The start of the name is too long or contains a control.
  invalidPrefix,

  /// The position is not one that a page returned.
  invalidCursor,

  /// The role is not one a team has.
  invalidRole,

  /// A team already has the key.
  keyTaken,

  /// No team has the key.
  unknownTeam;

  static TeamRefusal fromJson(String name) {
    switch (name) {
      case 'invalidKey':
        return TeamRefusal.invalidKey;
      case 'invalidName':
        return TeamRefusal.invalidName;
      case 'invalidPrefix':
        return TeamRefusal.invalidPrefix;
      case 'invalidCursor':
        return TeamRefusal.invalidCursor;
      case 'invalidRole':
        return TeamRefusal.invalidRole;
      case 'keyTaken':
        return TeamRefusal.keyTaken;
      case 'unknownTeam':
        return TeamRefusal.unknownTeam;
      default:
        throw ArgumentError(
          'Value "$name" cannot be converted to "TeamRefusal"',
        );
    }
  }

  @override
  String toJson() => name;

  @override
  String toString() => name;
}
