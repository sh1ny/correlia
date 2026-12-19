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
import 'package:correlia_client/src/protocol/protocol.dart' as _iowdjkrj;
import 'package:serverpod_client/serverpod_client.dart' as _isc;
import 'person_summary.dart' as _icw7xtub;

/// One page of the people list.
abstract class PersonPage
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  PersonPage._({
    required this.people,
    this.next,
  });

  factory PersonPage({
    required List<_icw7xtub.PersonSummary> people,
    String? next,
  }) = _PersonPageImpl;

  factory PersonPage.fromJson(Map<String, dynamic> jsonSerialization) {
    return PersonPage(
      people: _iowdjkrj.Protocol().deserialize<List<_icw7xtub.PersonSummary>>(
        jsonSerialization['people'],
      ),
      next: jsonSerialization['next'] as String?,
    );
  }

  List<_icw7xtub.PersonSummary> people;

  /// Where the next page starts, or null on the last page.
  String? next;

  /// Returns a shallow copy of this [PersonPage]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  PersonPage copyWith({
    List<_icw7xtub.PersonSummary>? people,
    String? next,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'PersonPage',
      'people': people.toJson(valueToJson: (v) => v.toJson()),
      if (next != null) 'next': next,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'PersonPage',
      'people': people.toJson(valueToJson: (v) => v.toJsonForProtocol()),
      if (next != null) 'next': next,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _PersonPageImpl extends PersonPage {
  _PersonPageImpl({
    required List<_icw7xtub.PersonSummary> people,
    String? next,
  }) : super._(
         people: people,
         next: next,
       );

  /// Returns a shallow copy of this [PersonPage]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  PersonPage copyWith({
    List<_icw7xtub.PersonSummary>? people,
    Object? next = _Undefined,
  }) {
    return PersonPage(
      people: people ?? this.people.map((e0) => e0.copyWith()).toList(),
      next: next is String? ? next : this.next,
    );
  }
}
