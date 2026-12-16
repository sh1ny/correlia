import 'package:correlia_server/src/console/incident_member_reader.dart';
import 'package:test/test.dart';

void main() {
  test('cf17_absent_alert_record_keeps_its_membership_row', () {
    final member = projectIncidentMember({
      'alert_id': 44,
      'active': false,
      'severity': 'critical',
      'first_joined_seconds': 100,
      'first_joined_nanos': 25000000,
      'last_joined_seconds': 101,
      'last_joined_nanos': 0,
      'left_seconds': 103,
      'left_nanos': 0,
      'left_after_close': true,
      'summary': null,
      'source_instance': null,
      'generator_url': null,
    }, const []);
    expect(
      (member.alertId, member.active, member.severity),
      ('44', false, 'critical'),
    );
    expect(
      member.firstJoined,
      DateTime.fromMillisecondsSinceEpoch(100025, isUtc: true),
    );
    expect(
      member.leftAt,
      DateTime.fromMillisecondsSinceEpoch(103000, isUtc: true),
    );
    expect(
      (member.summary, member.source, member.sourceUrl),
      (null, null, null),
    );
    expect(member.departure, 'cleared');
  });
}
