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
import 'console_incident_change.dart' as _ig74vgso;
import 'console_incident_snapshot.dart' as _i5x8vg67;
import 'console_incident_view.dart' as _iot3u54s;

abstract class ConsoleIncidentFeed
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  ConsoleIncidentFeed._({
    required this.window,
    required this.entries,
    required this.updates,
    required this.more,
    required this.heldBack,
  });

  factory ConsoleIncidentFeed({
    required _i5x8vg67.ConsoleIncidentSnapshot window,
    required List<_ig74vgso.ConsoleIncidentChange> entries,
    required List<_iot3u54s.ConsoleIncidentView> updates,
    required bool more,
    required bool heldBack,
  }) = _ConsoleIncidentFeedImpl;

  factory ConsoleIncidentFeed.fromJson(Map<String, dynamic> jsonSerialization) {
    return ConsoleIncidentFeed(
      window: _iowdjkrj.Protocol()
          .deserialize<_i5x8vg67.ConsoleIncidentSnapshot>(
            jsonSerialization['window'],
          ),
      entries: _iowdjkrj.Protocol()
          .deserialize<List<_ig74vgso.ConsoleIncidentChange>>(
            jsonSerialization['entries'],
          ),
      updates: _iowdjkrj.Protocol()
          .deserialize<List<_iot3u54s.ConsoleIncidentView>>(
            jsonSerialization['updates'],
          ),
      more: _isc.BoolJsonExtension.fromJson(jsonSerialization['more']),
      heldBack: _isc.BoolJsonExtension.fromJson(jsonSerialization['heldBack']),
    );
  }

  _i5x8vg67.ConsoleIncidentSnapshot window;

  List<_ig74vgso.ConsoleIncidentChange> entries;

  List<_iot3u54s.ConsoleIncidentView> updates;

  bool more;

  bool heldBack;

  /// Returns a shallow copy of this [ConsoleIncidentFeed]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleIncidentFeed copyWith({
    _i5x8vg67.ConsoleIncidentSnapshot? window,
    List<_ig74vgso.ConsoleIncidentChange>? entries,
    List<_iot3u54s.ConsoleIncidentView>? updates,
    bool? more,
    bool? heldBack,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleIncidentFeed',
      'window': window.toJson(),
      'entries': entries.toJson(valueToJson: (v) => v.toJson()),
      'updates': updates.toJson(valueToJson: (v) => v.toJson()),
      'more': more,
      'heldBack': heldBack,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleIncidentFeed',
      'window': window.toJsonForProtocol(),
      'entries': entries.toJson(valueToJson: (v) => v.toJsonForProtocol()),
      'updates': updates.toJson(valueToJson: (v) => v.toJsonForProtocol()),
      'more': more,
      'heldBack': heldBack,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _ConsoleIncidentFeedImpl extends ConsoleIncidentFeed {
  _ConsoleIncidentFeedImpl({
    required _i5x8vg67.ConsoleIncidentSnapshot window,
    required List<_ig74vgso.ConsoleIncidentChange> entries,
    required List<_iot3u54s.ConsoleIncidentView> updates,
    required bool more,
    required bool heldBack,
  }) : super._(
         window: window,
         entries: entries,
         updates: updates,
         more: more,
         heldBack: heldBack,
       );

  /// Returns a shallow copy of this [ConsoleIncidentFeed]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleIncidentFeed copyWith({
    _i5x8vg67.ConsoleIncidentSnapshot? window,
    List<_ig74vgso.ConsoleIncidentChange>? entries,
    List<_iot3u54s.ConsoleIncidentView>? updates,
    bool? more,
    bool? heldBack,
  }) {
    return ConsoleIncidentFeed(
      window: window ?? this.window.copyWith(),
      entries: entries ?? this.entries.map((e0) => e0.copyWith()).toList(),
      updates: updates ?? this.updates.map((e0) => e0.copyWith()).toList(),
      more: more ?? this.more,
      heldBack: heldBack ?? this.heldBack,
    );
  }
}
