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

/// The lowest severity that an incident list shows.
///
/// It applies to the current severity while an incident is open, and to the
/// peak severity after that.
enum ConsoleIncidentSeverity implements _isc.SerializableModel {
  /// Every severity, and none.
  any,

  /// Critical only.
  critical,

  /// Error and critical.
  error,

  /// Warning, error and critical.
  warning;

  static ConsoleIncidentSeverity fromJson(String name) {
    switch (name) {
      case 'any':
        return ConsoleIncidentSeverity.any;
      case 'critical':
        return ConsoleIncidentSeverity.critical;
      case 'error':
        return ConsoleIncidentSeverity.error;
      case 'warning':
        return ConsoleIncidentSeverity.warning;
      default:
        throw ArgumentError(
          'Value "$name" cannot be converted to "ConsoleIncidentSeverity"',
        );
    }
  }

  @override
  String toJson() => name;

  @override
  String toString() => name;
}
