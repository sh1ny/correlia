import 'dart:convert';
import 'dart:typed_data';

import 'package:correlia_server/event.dart';

/// The four independently configured webhook sources in the demo.
enum DemoSource {
  alertmanager('a0000000-0000-4000-8000-000000000001', 'alertmanager'),
  thanos('b0000000-0000-4000-8000-000000000001', 'alertmanager'),
  icinga2('c0000000-0000-4000-8000-000000000001', 'icinga2'),
  generic('d0000000-0000-4000-8000-000000000001', 'generic');

  const DemoSource(this.id, this.kind);

  /// Source UUID, also the alert namespace.
  final String id;

  /// Kind of normalizer the HTTP route invokes.
  final String kind;

  /// The independent v1 fingerprints of the four stable source identities.
  String get fingerprint => switch (this) {
    alertmanager =>
      '185383d8983a8c0797875505078c8d90edb64468ee67a21ce15fbdc47dd271e1',
    thanos =>
      '6e89988e3d2a2e20176b65a7ea492f34ccca4f008d8fd17fd3cd7beda7839c15',
    icinga2 =>
      '0634bcb7923cacf3f956b3e55fd65a87da275eb6c6c1688a2e4359f5a9a6d042',
    generic =>
      '1dcd6aa11afc71920c0b9915907ded931ed843ac0171a234914c63e18cf33f68',
  };
}

/// One wire body and the source evidence needed for its independent projection.
final class DemoObservation {
  DemoObservation(this.source, this.started, {this.ended})
    : body = utf8.encode(jsonEncode(_payload(source, started, ended)));

  /// The source webhook instance.
  final DemoSource source;

  /// Original sender time, also supplied with Alertmanager recoveries.
  final DateTime started;

  /// The sender time for a recovery, absent for firing.
  final DateTime? ended;

  /// Exact immutable bytes sent again on admission retry.
  final Uint8List body;

  /// Whether this delivery is a recovery rather than a firing notification.
  bool get resolved => ended != null;

  /// The wire status shared by the independent table and transport key.
  String get status => resolved ? 'resolved' : 'firing';

  /// A concise diagnostic name, never a body or credential.
  String get name => '${source.name} $status';

  /// The stable transport key supplied in the authenticated request.
  String get transportId => 'demo-${source.name}-$status';

  /// Source time expected after decoding.
  EventTimestamp get sourceTime => _canonicalTime(ended ?? started);

  /// Computes the expected ID without reading the received event or decoder.
  String get eventId => observationId(
    source: SourceContext(sourceInstance: source.id, sourceKind: source.kind),
    fingerprint: source.fingerprint,
    key: switch (source) {
      DemoSource.alertmanager ||
      DemoSource.thanos => ObservationKey.alertmanager(
        status: status,
        startsAt: started.toIso8601String(),
        endsAt: ended?.toIso8601String(),
      ),
      DemoSource.icinga2 => ObservationKey.native(
        jsonEncode([
          'icinga2.notify.v1',
          resolved ? 'OK' : 'CRITICAL',
          'HARD',
          '${(ended ?? started).microsecondsSinceEpoch}',
        ]),
      ),
      DemoSource.generic => ObservationKey.native(
        resolved ? 'cert-resolved' : 'cert-firing',
      ),
    },
  );
}

Map<String, Object?> _payload(
  DemoSource source,
  DateTime start,
  DateTime? stop,
) {
  final resolved = stop != null;
  final time = stop ?? start;
  final status = resolved ? 'resolved' : 'firing';
  switch (source) {
    case DemoSource.alertmanager || DemoSource.thanos:
      final ruler = source == DemoSource.thanos;
      return {
        'version': '4',
        'status': status,
        'receiver': 'correlia-demo',
        'alerts': [
          {
            'status': status,
            'labels': {
              'alertname': ruler ? 'DemoRulerCapacity' : 'DemoCheckoutLatency',
              'instance': ruler ? 'demo-ruler:9090' : 'checkout:9100',
              'severity': 'warning',
              if (ruler) 'replica': 'a',
            },
            'annotations': {
              'summary': ruler
                  ? 'Demo Ruler capacity'
                  : 'Demo checkout latency',
              if (!ruler && !resolved) 'description': 'x' * 1025,
            },
            'startsAt': start.toIso8601String(),
            if (resolved) 'endsAt': stop.toIso8601String(),
          },
        ],
      };
    case DemoSource.icinga2:
      final epoch = time.microsecondsSinceEpoch;
      final wireTime =
          '${epoch ~/ 1000000}.${(epoch % 1000000).toString().padLeft(6, '0')}';
      return {
        'format': 'correlia.icinga2.v1',
        'object_type': 'service',
        'host': 'demo-icinga',
        'service': 'disk',
        'state': resolved ? 'OK' : 'CRITICAL',
        'state_type': 'HARD',
        'last_state_change': wireTime,
        'notification_time': wireTime,
        'output': resolved ? 'disk available' : 'disk full',
        'notification_type': resolved ? 'RECOVERY' : 'PROBLEM',
      };
    case DemoSource.generic:
      return {
        'host': 'demo-certificate',
        'check': 'expiry',
        'region': 'lab',
        'state': resolved ? 'OK' : 'PROBLEM',
        'time': time.toIso8601String(),
        'id': resolved ? 'cert-resolved' : 'cert-firing',
        'summary': 'Demo certificate expiry',
      };
  }
}

EventTimestamp _canonicalTime(DateTime time) =>
    EventTimestamp.parse(time.toIso8601String());
