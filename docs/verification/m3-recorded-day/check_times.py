"""Checks that send.py changes only the listed time fields, and by the stated formula.

    python3 check_times.py <stretch>
"""

import re
import sys
from datetime import datetime
from decimal import Decimal

from send import SECOND, Clock, load

FIELDS = re.compile(r'"(startsAt|endsAt|last_state_change|notification_time)":"([^"]*)"')


def seconds(text):
    if 'T' not in text:
        return Decimal(text)
    moment = datetime.fromisoformat(text.replace('Z', '+00:00'))
    return Decimal(int(moment.timestamp())) + Decimal(moment.microsecond) / 10**6


stretch = int(sys.argv[1])
meta, requests, _ = load()
origin = meta['origin_ns'] // SECOND
start = origin + 123456
clock = Clock(meta['origin_ns'], start * SECOND, stretch)
moved = kept = 0
for request in requests:
    before, after = request['body'], clock.body(request['body'])
    assert FIELDS.sub('T', before) == FIELDS.sub('T', after), 'another byte changed'
    for (name, old), (_, new) in zip(FIELDS.findall(before), FIELDS.findall(after), strict=True):
        if old.startswith('0001-'):
            assert new == old
            kept += 1
        else:
            assert seconds(new) == start + (seconds(old) - origin) * stretch, (name, old, new)
            assert seconds(new) * SECOND <= clock.move(request['received_ns']), 'later than its sending'
            moved += 1
print(f'{len(requests)} requests, {moved} times moved, {kept} empty times kept, nothing else changed')
