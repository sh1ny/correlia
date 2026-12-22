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

/// The reasons a change to people can be refused.
enum PeopleRefusal implements _isc.SerializableModel {
  /// The caller is not a current admin.
  notAdmin,

  /// The text is not a single email address.
  invalidEmail,

  /// The address already belongs to an active person.
  alreadyInvited,

  /// No active person has the address.
  notFound,

  /// The change would leave no active admin.
  lastAdmin;

  static PeopleRefusal fromJson(String name) {
    switch (name) {
      case 'notAdmin':
        return PeopleRefusal.notAdmin;
      case 'invalidEmail':
        return PeopleRefusal.invalidEmail;
      case 'alreadyInvited':
        return PeopleRefusal.alreadyInvited;
      case 'notFound':
        return PeopleRefusal.notFound;
      case 'lastAdmin':
        return PeopleRefusal.lastAdmin;
      default:
        throw ArgumentError(
          'Value "$name" cannot be converted to "PeopleRefusal"',
        );
    }
  }

  @override
  String toJson() => name;

  @override
  String toString() => name;
}
