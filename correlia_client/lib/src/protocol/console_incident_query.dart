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
    this.q,
    this.from,
    this.until,
  });

  const factory ConsoleIncidentQuery({
    required _iejdwitu.ConsoleIncidentStatus status,
    required _iscc2moz.ConsoleIncidentSeverity severity,
    required _i332b0px.ConsoleIncidentSort sort,
    String? q,
    String? from,
    String? until,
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
      q: jsonSerialization['q'] as String?,
      from: jsonSerialization['from'] as String?,
      until: jsonSerialization['until'] as String?,
    );
  }

  /// Which incidents match by status.
  final _iejdwitu.ConsoleIncidentStatus status;

  /// The lowest severity that matches.
  final _iscc2moz.ConsoleIncidentSeverity severity;

  /// The order of the open matches.
  final _i332b0px.ConsoleIncidentSort sort;

  /// Literal text that a match contains. Null for no restriction.
  final String? q;

  /// The first opening instant that matches, with an offset or Z.
  final String? from;

  /// The instant before which a match opened, with an offset or Z.
  final String? until;

  /// Returns a shallow copy of this [ConsoleIncidentQuery]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleIncidentQuery copyWith({
    _iejdwitu.ConsoleIncidentStatus? status,
    _iscc2moz.ConsoleIncidentSeverity? severity,
    _i332b0px.ConsoleIncidentSort? sort,
    String? q,
    String? from,
    String? until,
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
                other.sort == sort) &&
            (identical(
                  other.q,
                  q,
                ) ||
                other.q == q) &&
            (identical(
                  other.from,
                  from,
                ) ||
                other.from == from) &&
            (identical(
                  other.until,
                  until,
                ) ||
                other.until == until);
  }

  @override
  int get hashCode {
    return Object.hash(
      runtimeType,
      status,
      severity,
      sort,
      q,
      from,
      until,
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleIncidentQuery',
      'status': status.toJson(),
      'severity': severity.toJson(),
      'sort': sort.toJson(),
      if (q != null) 'q': q,
      if (from != null) 'from': from,
      if (until != null) 'until': until,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleIncidentQuery',
      'status': status.toJson(),
      'severity': severity.toJson(),
      'sort': sort.toJson(),
      if (q != null) 'q': q,
      if (from != null) 'from': from,
      if (until != null) 'until': until,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _ConsoleIncidentQueryImpl extends ConsoleIncidentQuery {
  const _ConsoleIncidentQueryImpl({
    required _iejdwitu.ConsoleIncidentStatus status,
    required _iscc2moz.ConsoleIncidentSeverity severity,
    required _i332b0px.ConsoleIncidentSort sort,
    String? q,
    String? from,
    String? until,
  }) : super._(
         status: status,
         severity: severity,
         sort: sort,
         q: q,
         from: from,
         until: until,
       );

  /// Returns a shallow copy of this [ConsoleIncidentQuery]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleIncidentQuery copyWith({
    _iejdwitu.ConsoleIncidentStatus? status,
    _iscc2moz.ConsoleIncidentSeverity? severity,
    _i332b0px.ConsoleIncidentSort? sort,
    Object? q = _Undefined,
    Object? from = _Undefined,
    Object? until = _Undefined,
  }) {
    return ConsoleIncidentQuery(
      status: status ?? this.status,
      severity: severity ?? this.severity,
      sort: sort ?? this.sort,
      q: q is String? ? q : this.q,
      from: from is String? ? from : this.from,
      until: until is String? ? until : this.until,
    );
  }
}
