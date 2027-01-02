import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/incident_query.dart';
import 'package:flutter_test/flutter_test.dart';

const _person = '5c0c1a52-7c0e-4a5d-9a55-0d2c8f3b6a10';
const _source = '0b9a4a34-6f0e-5b8e-8f43-3d1f5a1f9c21';

void main() {
  test('PV5 All applied choices', () {
    final full = ConsoleIncidentQuery(
      status: .open,
      severity: .error,
      sort: .newest,
      q: 'Disk 100% & full+more',
      from: '2026-12-30T13:05:00.000000001Z',
      until: '2026-12-30T13:11:00Z',
      group: .team,
      team: 'key:storage',
      owner: _person,
      rule: 'disk-pressure',
      source: _source,
    );
    final saved = incidentAddress(full).toString();
    expect(readSavedView(saved), full);
    // No choice is lost, whichever one a view leaves out.
    final reduced = {
      for (final MapEntry(:key) in full.toJson().entries)
        if (key != '__className__')
          ConsoleIncidentQuery.fromJson({
            ...defaultIncidentQuery.toJson(),
            ...full.toJson()..remove(key),
            key: ?defaultIncidentQuery.toJson()[key],
          }),
    };
    expect(reduced, hasLength(11));
    for (final query in [...reduced, ...builtInQueries]) {
      expect(readSavedView(incidentAddress(query).toString()), query);
      expect(query, isNot(full));
    }

    for (final (one, same) in [
      ('/incidents', '/incidents?st=all&sort=sev&group=none'),
      ('/incidents?q=a+b&st=open', '/incidents?st=open&q=a%20b'),
      (
        '/incidents?from=2026-12-30T13:05:00Z',
        '/incidents?from=2026-12-30T14:05:00.000%2B01:00',
      ),
    ]) {
      expect(readSavedView(one), isNotNull);
      expect(readSavedView(same), readSavedView(one));
    }
    expect(
      readSavedView('/incidents?q=Disk'),
      isNot(readSavedView('/incidents?q=disk')),
    );
    expect(
      readSavedView('/incidents?q=disk&st=open'),
      defaultIncidentQuery.copyWith(q: 'disk', status: .open),
    );
  });

  test('PV6 No partial opening', () {
    for (final saved in [
      '',
      'night shift',
      '/alerts?st=open',
      '/incidents/?st=open',
      'incidents?st=open',
      'https://correlia.example/incidents?st=open',
      '//correlia.example/incidents?st=open',
      '/incidents?st=open#top',
      '/incidents?st=open&st=ended',
      '/incidents?st=open&view=2',
      '/incidents?st=closed',
      '/incidents?st=open&q=%FF',
      '/incidents?st=open&from=yesterday',
      '/incidents?st=open&from=2026-12-30T13:05:00Z&until=2026-12-30T13:05:00Z',
      '/incidents?st=open&team=storage',
      '/incidents?st=open&owner=sam@example.test',
      ':::',
    ]) {
      expect(readSavedView(saved), isNull, reason: saved);
    }
    final query = readSavedView('/incidents?q=a%20b&st=open&sort=sev')!;
    expect(incidentAddress(query).toString(), '/incidents?st=open&q=a+b');
  });
}
