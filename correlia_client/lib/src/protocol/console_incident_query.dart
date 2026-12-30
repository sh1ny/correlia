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
import 'console_incident_severity.dart' as _iscc2moz;
import 'console_incident_sort.dart' as _i332b0px;
import 'console_incident_status.dart' as _iejdwitu;

/// The matches and the order of an incident list.
@_isc.immutable
abstract class ConsoleIncidentQuery
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  const ConsoleIncidentQuery._({
    required this.status,
    required this.severity,
    required this.sort,
  });

  const factory ConsoleIncidentQuery({
    required _iejdwitu.ConsoleIncidentStatus status,
    required _iscc2moz.ConsoleIncidentSeverity severity,
    required _i332b0px.ConsoleIncidentSort sort,
  }) = _ConsoleIncidentQueryImpl;

  factory ConsoleIncidentQuery.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return ConsoleIncidentQuery(
      status: _iejdwitu.ConsoleIncidentStatus.fromJson(
        (jsonSerialization['status'] as String),
      ),
      severity: _iscc2moz.ConsoleIncidentSeverity.fromJson(
        (jsonSerialization['severity'] as String),
      ),
      sort: _i332b0px.ConsoleIncidentSort.fromJson(
        (jsonSerialization['sort'] as String),
      ),
    );
  }

  /// Which incidents match by status.
  final _iejdwitu.ConsoleIncidentStatus status;

  /// The lowest severity that matches.
  final _iscc2moz.ConsoleIncidentSeverity severity;

  /// The order of the open matches.
  final _i332b0px.ConsoleIncidentSort sort;

  /// Returns a shallow copy of this [ConsoleIncidentQuery]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleIncidentQuery copyWith({
    _iejdwitu.ConsoleIncidentStatus? status,
    _iscc2moz.ConsoleIncidentSeverity? severity,
    _i332b0px.ConsoleIncidentSort? sort,
  });
  @override
  bool operator ==(Object other) {
    return identical(
          other,
          this,
        ) ||
        other.runtimeType == runtimeType &&
            other is ConsoleIncidentQuery &&
            (identical(
                  other.status,
                  status,
                ) ||
                other.status == status) &&
            (identical(
                  other.severity,
                  severity,
                ) ||
                other.severity == severity) &&
            (identical(
                  other.sort,
                  sort,
                ) ||
                other.sort == sort);
  }

  @override
  int get hashCode {
    return Object.hash(
      runtimeType,
      status,
      severity,
      sort,
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleIncidentQuery',
      'status': status.toJson(),
      'severity': severity.toJson(),
      'sort': sort.toJson(),
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleIncidentQuery',
      'status': status.toJson(),
      'severity': severity.toJson(),
      'sort': sort.toJson(),
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _ConsoleIncidentQueryImpl extends ConsoleIncidentQuery {
  const _ConsoleIncidentQueryImpl({
    required _iejdwitu.ConsoleIncidentStatus status,
    required _iscc2moz.ConsoleIncidentSeverity severity,
    required _i332b0px.ConsoleIncidentSort sort,
  }) : super._(
         status: status,
         severity: severity,
         sort: sort,
       );

  /// Returns a shallow copy of this [ConsoleIncidentQuery]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleIncidentQuery copyWith({
    _iejdwitu.ConsoleIncidentStatus? status,
    _iscc2moz.ConsoleIncidentSeverity? severity,
    _i332b0px.ConsoleIncidentSort? sort,
  }) {
    return ConsoleIncidentQuery(
      status: status ?? this.status,
      severity: severity ?? this.severity,
      sort: sort ?? this.sort,
    );
  }
}
