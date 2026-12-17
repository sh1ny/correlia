"""Compares what an evaluation install stored with expected.json and lists every difference.

    python3 compare.py <run folder> [--out <file.json>]

It only reads the database. Exit status 0 means no difference.
"""

import argparse
import json
import subprocess
import sys
from pathlib import Path

import day_time
from send import SECOND, load

HERE = Path(__file__).resolve().parent

INCIDENTS = '''
SELECT coalesce(json_agg(row_to_json(x)),'[]') FROM (
  SELECT i.id, i.rule_id AS rule, i.display_parts AS parts, i.status, i.admission_open,
    i.crossed_version IS NOT NULL AS shown, i.opened_seconds, i.resolved_seconds,
    i.reopen_seconds, i.current_severity, i.peak_severity, i.active_members, i.observation_count,
    (SELECT count(*) FROM activity a WHERE a.entity_kind='incident' AND a.entity_id=i.id
       AND a.change_kind='reopened') AS reopens,
    (SELECT json_agg(json_build_object('alert',m.alert_id,'active',m.active))
       FROM incident_alerts m WHERE m.incident_id=i.id) AS members,
    (SELECT coalesce(json_agg(json_build_object('id',l.predecessor_id,'reason',l.reason)),'[]')
       FROM incident_links l WHERE l.successor_id=i.id) AS follows
  FROM incidents i ORDER BY i.id) x'''

ALERTS = '''
SELECT coalesce(json_agg(row_to_json(x)),'[]') FROM (
  SELECT DISTINCT ON (a.id) a.id, a.status,
    convert_from(e.payload,'UTF8')::jsonb->'data'->'labels' AS labels,
    convert_from(e.payload,'UTF8')::jsonb->'data'->'identity_fields' AS identity
  FROM alerts a JOIN events e ON correlia_event_subject(e.payload)=a.fingerprint
  WHERE convert_from(e.payload,'UTF8')::jsonb->'data'->>'kind'='EVENT_KIND_ALERT'
  ORDER BY a.id, e.observed_at DESC) x'''

HEALTH = '''
SELECT json_build_object(
  'raw', (SELECT json_object_agg(status,n) FROM (SELECT status,count(*) n FROM raw_inbox GROUP BY 1) r),
  'raw_retries', (SELECT coalesce(sum(attempt_count),0) FROM raw_inbox),
  'events', (SELECT json_object_agg(k,n) FROM (
     SELECT disposition||'/'||coalesce(state_outcome,'no state') k,count(*) n FROM events GROUP BY 1) r),
  'deliveries', (SELECT json_object_agg(status,n) FROM (
     SELECT status,count(*) n FROM outbox GROUP BY 1) r),
  'pipeline_failures', (SELECT count(*) FROM pipeline_failures))'''


def query(install, sql):
    return json.loads(subprocess.run(
        ['docker', 'compose', 'exec', '-T', '--user', 'postgres', 'postgres', 'psql', '-X', '-v',
         'ON_ERROR_STOP=1', '-At', '-U', 'postgres', '-d', 'correlia', '-c', sql],
        cwd=install, check=True, capture_output=True, text=True).stdout)


def alert_name(alert):
    labels = alert['labels'] or {}
    if 'alertname' in labels:
        return ' '.join(labels[key] for key in ('alertname', 'host', 'application', 'supplier')
                        if key in labels)
    identity = {key: value['raw'] for key, value in alert['identity'].items()}
    service = f'/{identity["service"]}' if 'service' in identity else ''
    return f'Icinga {identity["host"]}{service}'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('folder', type=Path)
    parser.add_argument('--out', type=Path)
    options = parser.parse_args()
    plan = json.loads((options.folder / 'run.json').read_text())
    speed = load()[0]['speed'] / plan['stretch']

    def minutes(seconds):
        return (seconds - plan['start_ns'] / SECOND) / 60 * speed

    expected = json.loads((HERE / 'expected.json').read_text())
    alerts = {row['id']: row for row in query(plan['install'], ALERTS)}
    names = {id: alert_name(row) for id, row in alerts.items()}
    stored = query(plan['install'], INCIDENTS)
    differences = []

    # Pair by rule and group, in the order the incidents opened.
    groups = {}
    for incident in stored:
        group = ' '.join(part['value'] for part in incident['parts'])
        groups.setdefault((incident['rule'], group), ([], []))[1].append(incident)
    for item in expected['incidents']:
        groups.setdefault((item['rule'], item['group']), ([], []))[0].append(item)
    pairs, name_of = [], {}
    for (rule, group), (wanted, found) in groups.items():
        wanted.sort(key=lambda item: item['opens'])
        found.sort(key=lambda item: item['id'])
        for item, incident in zip(wanted, found):
            pairs.append((item, incident))
            name_of[incident['id']] = item['name']
        for item in wanted[len(found):]:
            differences.append(f'{item["name"]}: expected, but Correlia has no such incident')
        for incident in found[len(wanted):]:
            name_of[incident['id']] = f'unexpected #{incident["id"]}'
            differences.append(f'incident {incident["id"]} ({rule} {group}): not expected')

    result = []
    for item, incident in sorted(pairs, key=lambda pair: pair[1]['id']):
        members = {names.get(m['alert'], f'alert {m["alert"]}'): m['active']
                   for m in incident['members']}
        actual = {
            'shown': incident['shown'], 'status': incident['status'],
            'reopens': incident['reopens'], 'peak_severity': incident['peak_severity'],
            'current_severity': incident['current_severity'], 'members': sorted(members),
            'firing_at_end': sorted(name for name, active in members.items() if active),
            'follows': [[name_of[link['id']], link['reason']] for link in incident['follows']]}
        wanted = {key: item[key] for key in actual} | {
            'follows': [[item['follows'], 'resolved']] if item['follows'] else []}
        for key in actual:
            if actual[key] != wanted[key]:
                differences.append(
                    f'{item["name"]}: {key} is {actual[key]}, expected {wanted[key]}')
        times = {}
        for mine, theirs in (('opens', 'opened_seconds'), ('resolves', 'resolved_seconds')):
            if item[mine] is None or incident[theirs] is None:
                continue  # A wrong status is already reported above.
            at = minutes(incident[theirs])
            times[mine] = day_time.clock(at)
            late = at - day_time.minutes(item[mine])
            if not 0 <= late <= expected['tolerance_minutes']:
                differences.append(f'{item["name"]}: {mine} at {day_time.clock(at)}, expected '
                                   f'{item[mine]} to {expected["tolerance_minutes"]} minutes later')
        result.append({'id': incident['id'], 'name': item['name'], 'rule': item['rule'],
                       'group': item['group'], **times, **actual})

    grouped = {m['alert'] for incident in stored for m in incident['members']}
    ungrouped = sorted(names[id] for id in alerts if id not in grouped)
    if ungrouped != expected['ungrouped']:
        differences.append(f'alerts in no incident: {ungrouped}, expected {expected["ungrouped"]}')

    health = query(plan['install'], HEALTH)
    for incident in result:
        print(f'{incident["id"]:>3} {incident["name"]:<24} {incident["rule"]:<12}'
              f'{"shown " if incident["shown"] else "hidden"} {incident["status"]:<9}'
              f'{incident.get("opens", "")} - {incident.get("resolves", "")}'
              f'  {len(incident["members"])} alerts')
    print('\nalerts in no incident:', ', '.join(ungrouped))
    print('pipeline:', json.dumps(health))
    print(f'\n{len(stored)} incidents stored, {len(expected["incidents"])} expected,',
          f'{len(alerts)} alerts, {len(differences)} differences')
    for line in differences:
        print(' -', line)
    if options.out:
        options.out.write_text(json.dumps({
            'stretch': plan['stretch'], 'differences': differences, 'incidents': result,
            'ungrouped': ungrouped, 'pipeline': health}, indent=1) + '\n')
    sys.exit(bool(differences))


main()
