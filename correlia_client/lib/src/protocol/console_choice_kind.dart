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

/// What a name in an incident filter menu stands for.
enum ConsoleChoiceKind implements _isc.SerializableModel {
  /// The team that the incident belongs to.
  team,

  /// The person who acknowledged the incident.
  owner,

  /// The rule that opened the incident.
  rule,

  /// The monitor of a current or past alert of the incident.
  source;

  static ConsoleChoiceKind fromJson(String name) {
    switch (name) {
      case 'team':
        return ConsoleChoiceKind.team;
      case 'owner':
        return ConsoleChoiceKind.owner;
      case 'rule':
        return ConsoleChoiceKind.rule;
      case 'source':
        return ConsoleChoiceKind.source;
      default:
        throw ArgumentError(
          'Value "$name" cannot be converted to "ConsoleChoiceKind"',
        );
    }
  }

  @override
  String toJson() => name;

  @override
  String toString() => name;
}
