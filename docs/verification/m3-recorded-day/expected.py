"""Writes expected.json from the hand-made table below. Run: python3 expected.py

The table was written from the plan of the day and the rules, before the first replay.
Times are day times. `opens` is when the first fault begins and `resolves` when the last one ends;
the monitoring systems need a few minutes to notice, so compare.py allows TOLERANCE minutes after each.
"""

import json
from pathlib import Path

TOLERANCE = 10


def row(name, rule, group, opens, resolves, peak, members, *, shown=True, firing=(), after=None,
        reopens=0, now=None):
    return {'name': name, 'rule': rule, 'group': group, 'shown': shown, 'opens': opens,
            'resolves': resolves, 'status': 'open' if resolves is None else 'resolved',
            'reopens': reopens, 'peak_severity': peak, 'current_severity': now,
            'members': sorted(members), 'firing_at_end': sorted(firing), 'follows': after}


OFFICE = ['office-cam-1', 'office-door-1', 'office-files-1', 'office-print-1', 'office-wifi-1',
          'office-wifi-2']

INCIDENTS = [
    # Shown in the console.
    row('backup-disk', 'host', 'dc-backup-1', '00:40', '01:20', 'critical',
        ['DiskAlmostFull dc-backup-1', 'Icinga dc-backup-1/disk']),
    row('catalog-imports', 'application', 'catalog', '02:30', '03:04', 'warning',
        [f'SupplierImportFailed catalog supplier-{n:02d}' for n in range(1, 41)]),
    row('app2-first', 'host', 'dc-app-2', '04:10', '04:46', 'critical',
        ['Icinga dc-app-2/http', 'Icinga dc-app-2/worker', 'Icinga dc-app-2',
         'HostUnreachable dc-app-2']),
    row('newsletter', 'application', 'newsletter', '06:20', '07:05', 'warning',
        ['NewsletterQueueStuck newsletter']),
    row('helpdesk-morning', 'application', 'helpdesk', '07:30', '08:20', 'critical',
        ['HelpdeskDown helpdesk'], reopens=1),
    row('shop-database', 'application', 'shop', '08:50', '09:40', 'critical',
        ['DatabaseDown dc-db-1 shop', 'LoginErrors shop', 'CartErrors shop', 'CheckoutErrors shop',
         'SearchErrors shop', 'SlowPages shop', 'StockSyncLate shop']),
    row('payments-morning', 'application', 'payments', '10:30', '11:10', 'critical',
        ['CardPaymentsFailing payments', 'RefundsFailing payments']),
    row('mail', 'host', 'dc-mail-1', '10:30', '11:40', 'critical',
        ['Icinga dc-mail-1/smtp', 'Icinga dc-mail-1/queue', 'MailQueueGrowing dc-mail-1']),
    row('office-switch', 'site', 'office', '12:05', '12:50', 'critical',
        ['Icinga office-sw-1', *(f'HostUnreachable {host}' for host in OFFICE)]),
    row('helpdesk-afternoon', 'application', 'helpdesk', '13:40', '14:15', 'critical',
        ['HelpdeskDown helpdesk'], after='helpdesk-morning'),
    row('cache', 'host', 'dc-cache-1', '14:20', '15:10', 'critical',
        ['Icinga dc-cache-1/memory', 'CacheEvictions dc-cache-1']),
    row('billing', 'application', 'billing', '15:30', '16:20', 'critical',
        ['InvoiceJobsFailing billing', 'InvoiceQueueOld billing']),
    row('warehouse', 'application', 'warehouse', '16:00', '17:10', 'critical',
        ['ScannerSyncFailing warehouse', 'PickListsLate warehouse']),
    row('web1', 'host', 'dc-web-1', '17:43', '18:15', 'critical',
        ['Icinga dc-web-1/http', 'HighLoad dc-web-1']),
    row('app2-second', 'host', 'dc-app-2', '18:40', '18:56', 'critical',
        ['Icinga dc-app-2/http', 'Icinga dc-app-2/worker', 'Icinga dc-app-2',
         'HostUnreachable dc-app-2'], after='app2-first'),
    row('office-files-disk', 'host', 'office-files-1', '19:30', None, 'critical',
        ['DiskAlmostFull office-files-1', 'Icinga office-files-1/disk'],
        firing=['DiskAlmostFull office-files-1', 'Icinga office-files-1/disk'], now='critical',
        after='hidden-office-files-1'),
    row('payments-evening', 'application', 'payments', '20:45', None, 'critical',
        ['CardPaymentsSlow payments', 'SettlementFileMissing payments'],
        firing=['SettlementFileMissing payments'], now='critical', after='payments-morning'),

    # Stored, but never shown as an incident: the group stays below its rule's threshold.
    row('hidden-site-dc-first', 'site', 'dc', '04:16', '04:40', 'critical',
        ['Icinga dc-app-2', 'HostUnreachable dc-app-2'], shown=False),
    row('hidden-web2-load', 'host', 'dc-web-2', '05:30', '06:10', 'warning',
        ['Icinga dc-web-2/load'], shown=False),
    row('hidden-db1', 'host', 'dc-db-1', '08:50', '09:20', 'critical',
        ['DatabaseDown dc-db-1 shop'], shown=False),
    row('hidden-office-sw-1', 'host', 'office-sw-1', '12:05', '12:50', 'critical',
        ['Icinga office-sw-1'], shown=False),
    *[row(f'hidden-{host}', 'host', host, '12:05', '12:50', 'critical',
          [f'HostUnreachable {host}'], shown=False) for host in OFFICE],
    row('hidden-print-toner', 'host', 'office-print-1', '16:30', '18:30', 'warning',
        ['Icinga office-print-1/toner'], shown=False, after='hidden-office-print-1'),
    row('hidden-site-dc-second', 'site', 'dc', '18:40', '18:56', 'critical',
        ['Icinga dc-app-2', 'HostUnreachable dc-app-2'], shown=False,
        after='hidden-site-dc-first'),
]

# Alerts that must be stored and must be in no incident at all.
UNGROUPED = ['Watchdog', 'CertificateExpiresSoon', 'ExchangeRateFeedLate']

if __name__ == '__main__':
    Path(__file__).with_name('expected.json').write_text(json.dumps(
        {'tolerance_minutes': TOLERANCE, 'incidents': INCIDENTS, 'ungrouped': sorted(UNGROUPED)},
        indent=1) + '\n')
    print(len(INCIDENTS), 'incidents,', sum(item['shown'] for item in INCIDENTS), 'shown')
