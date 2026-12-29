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
import 'team_info.dart' as _iwao2i6v;
import 'team_member_info.dart' as _ig6ud1nu;

/// One page of the people with a role in a team, by person ID.
abstract class TeamMemberPage
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  TeamMemberPage._({
    required this.team,
    required this.members,
    this.next,
  });

  factory TeamMemberPage({
    required _iwao2i6v.TeamInfo team,
    required List<_ig6ud1nu.TeamMemberInfo> members,
    String? next,
  }) = _TeamMemberPageImpl;

  factory TeamMemberPage.fromJson(Map<String, dynamic> jsonSerialization) {
    return TeamMemberPage(
      team: _iowdjkrj.Protocol().deserialize<_iwao2i6v.TeamInfo>(
        jsonSerialization['team'],
      ),
      members: _iowdjkrj.Protocol().deserialize<List<_ig6ud1nu.TeamMemberInfo>>(
        jsonSerialization['members'],
      ),
      next: jsonSerialization['next'] as String?,
    );
  }

  _iwao2i6v.TeamInfo team;

  /// Installation admins are not listed unless they have a role in the team.
  List<_ig6ud1nu.TeamMemberInfo> members;

  /// Where the next page starts, or null on the last one.
  String? next;

  /// Returns a shallow copy of this [TeamMemberPage]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  TeamMemberPage copyWith({
    _iwao2i6v.TeamInfo? team,
    List<_ig6ud1nu.TeamMemberInfo>? members,
    String? next,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'TeamMemberPage',
      'team': team.toJson(),
      'members': members.toJson(valueToJson: (v) => v.toJson()),
      if (next != null) 'next': next,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'TeamMemberPage',
      'team': team.toJsonForProtocol(),
      'members': members.toJson(valueToJson: (v) => v.toJsonForProtocol()),
      if (next != null) 'next': next,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _TeamMemberPageImpl extends TeamMemberPage {
  _TeamMemberPageImpl({
    required _iwao2i6v.TeamInfo team,
    required List<_ig6ud1nu.TeamMemberInfo> members,
    String? next,
  }) : super._(
         team: team,
         members: members,
         next: next,
       );

  /// Returns a shallow copy of this [TeamMemberPage]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  TeamMemberPage copyWith({
    _iwao2i6v.TeamInfo? team,
    List<_ig6ud1nu.TeamMemberInfo>? members,
    Object? next = _Undefined,
  }) {
    return TeamMemberPage(
      team: team ?? this.team.copyWith(),
      members: members ?? this.members.map((e0) => e0.copyWith()).toList(),
      next: next is String? ? next : this.next,
    );
  }
}
