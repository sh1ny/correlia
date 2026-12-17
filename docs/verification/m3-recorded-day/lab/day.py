"""The simulated day: what breaks, when, and how each monitoring system notices.

Times are day times, 00:00 to 24:00. `python3 day.py` rewrites alert-rules.yml and
icinga2-objects.conf from the tables below.
"""

import json
from pathlib import Path

SPEED = 20  # The lab runs this many times faster than the day it simulates.

OFFICE = ['office-files-1', 'office-print-1', 'office-wifi-1', 'office-wifi-2',
          'office-cam-1', 'office-door-1']
HOSTS = ['dc-web-1', 'dc-web-2', 'dc-app-1', 'dc-app-2', 'dc-db-1', 'dc-db-2',
         'dc-cache-1', 'dc-mail-1', 'dc-backup-1', 'office-sw-1', *OFFICE]
SERVICES = [('dc-web-1', 'http'), ('dc-web-2', 'load'), ('dc-app-1', 'http'),
            ('dc-app-2', 'http'), ('dc-app-2', 'worker'), ('dc-db-2', 'postgres'),
            ('dc-cache-1', 'memory'), ('dc-mail-1', 'smtp'), ('dc-mail-1', 'queue'),
            ('dc-backup-1', 'disk'), ('office-files-1', 'disk'), ('office-print-1', 'toner')]

# Prometheus alert: metric, threshold, severity, summary. A value above the threshold is a fault.
ALERTS = {
    'HostUnreachable': ('probe_lost_percent', 90, 'critical', '{{ $labels.host }} does not answer ping'),
    'DiskAlmostFull': ('disk_used_percent', 90, 'warning', 'The disk on {{ $labels.host }} is almost full'),
    'HighLoad': ('load_per_core', 4, 'warning', '{{ $labels.host }} is overloaded'),
    'CacheEvictions': ('cache_evictions_per_second', 100, 'warning', '{{ $labels.host }} is dropping cached data'),
    'MailQueueGrowing': ('mail_queue_messages', 500, 'warning', 'Mail is piling up on {{ $labels.host }}'),
    'DatabaseDown': ('database_down', 0, 'critical', 'The {{ $labels.application }} database on {{ $labels.host }} is down'),
    'LoginErrors': ('login_error_percent', 5, 'critical', 'Customers cannot log in to the {{ $labels.application }}'),
    'CartErrors': ('cart_error_percent', 5, 'critical', 'Shopping carts fail in the {{ $labels.application }}'),
    'CheckoutErrors': ('checkout_error_percent', 5, 'critical', 'Checkout fails in the {{ $labels.application }}'),
    'SearchErrors': ('search_error_percent', 5, 'warning', 'Search fails in the {{ $labels.application }}'),
    'SlowPages': ('page_seconds', 3, 'warning', 'Pages in the {{ $labels.application }} are slow'),
    'StockSyncLate': ('stock_sync_age_minutes', 10, 'warning', 'Stock numbers in the {{ $labels.application }} are out of date'),
    'SupplierImportFailed': ('supplier_import_failed', 0, 'warning', 'The import from {{ $labels.supplier }} failed'),
    'NewsletterQueueStuck': ('newsletter_queue_age_minutes', 30, 'warning', 'The newsletter queue is not moving'),
    'HelpdeskDown': ('helpdesk_down', 0, 'critical', 'The helpdesk does not respond'),
    'CardPaymentsFailing': ('card_payment_error_percent', 5, 'critical', 'Card payments fail'),
    'RefundsFailing': ('refund_error_percent', 5, 'warning', 'Refunds fail'),
    'CardPaymentsSlow': ('card_payment_seconds', 5, 'warning', 'Card payments are slow'),
    'SettlementFileMissing': ('settlement_file_missing', 0, 'critical', 'The daily settlement file from the bank is missing'),
    'InvoiceJobsFailing': ('invoice_job_error_percent', 5, 'warning', 'Invoice jobs fail'),
    'InvoiceQueueOld': ('invoice_queue_age_minutes', 30, 'critical', 'Invoices are waiting too long'),
    'ScannerSyncFailing': ('scanner_sync_error_percent', 5, 'critical', 'Warehouse scanners cannot synchronise'),
    'PickListsLate': ('pick_list_age_minutes', 15, 'warning', 'Warehouse pick lists are late'),
    'ExchangeRateFeedLate': ('exchange_rate_age_minutes', 60, 'warning', 'The exchange rate feed is late'),
    'CertificateExpiresSoon': ('certificate_renewal_due', 0, 'info', 'A certificate expires within 30 days'),
    'Watchdog': ('watchdog', 0, 'info', 'Always firing, to show that alerting works'),
}

END = '24:00'


def prom(at, until, alert, **labels):
    return {'at': at, 'until': until, 'alert': alert, 'labels': labels}


def check(at, until, host, service, status, output):
    return {'at': at, 'until': until, 'host': host, 'service': service,
            'status': status, 'output': output}


def down(at, until, host):
    return check(at, until, host, None, 2, 'PING CRITICAL - Packet loss = 100%')


def clock(minutes):
    return f'{int(minutes) // 60:02d}:{int(minutes) % 60:02d}:{round(minutes % 1 * 60):02d}'


FAULTS = [
    # Always there, about nothing in particular.
    prom('00:00', END, 'Watchdog'),
    prom('00:00', END, 'CertificateExpiresSoon', domain='shop.example'),

    # The backup server's disk fills and is cleaned up.
    prom('00:40', '01:20', 'DiskAlmostFull', host='dc-backup-1'),
    check('00:45', '01:20', 'dc-backup-1', 'disk', 2, 'DISK CRITICAL - /backup 97% used'),

    # Planned maintenance on the standby database, inside a downtime (see ACTIONS).
    check('01:35', '02:00', 'dc-db-2', 'postgres', 2, 'POSTGRES CRITICAL - no connection'),

    # A supplier gateway breaks: 40 imports fail within four minutes.
    *[prom(clock(150 + n * 0.1), clock(180 + n * 0.1), 'SupplierImportFailed',
           application='catalog', supplier=f'supplier-{n + 1:02d}') for n in range(40)],

    # dc-app-2 hangs, then dies, then is rebooted.
    check('04:10', '04:44', 'dc-app-2', 'http', 2, 'HTTP CRITICAL - connection refused'),
    check('04:10', '04:46', 'dc-app-2', 'worker', 2, 'PROCS CRITICAL - 0 workers'),
    down('04:16', '04:40', 'dc-app-2'),
    prom('04:16', '04:40', 'HostUnreachable', host='dc-app-2'),

    # A single warning on one host.
    check('05:30', '06:10', 'dc-web-2', 'load', 1, 'LOAD WARNING - 5.1 per core'),

    prom('06:20', '07:05', 'NewsletterQueueStuck', application='newsletter'),

    # The helpdesk fails, recovers, and fails again 14 minutes later.
    prom('07:30', '07:40', 'HelpdeskDown', application='helpdesk'),
    prom('07:54', '08:20', 'HelpdeskDown', application='helpdesk'),

    # The shop database goes down and takes the shop with it.
    prom('08:50', '09:20', 'DatabaseDown', host='dc-db-1', application='shop'),
    prom('08:51', '09:24', 'LoginErrors', application='shop'),
    prom('08:51', '09:24', 'CartErrors', application='shop'),
    prom('08:52', '09:26', 'CheckoutErrors', application='shop'),
    prom('08:53', '09:26', 'SearchErrors', application='shop'),
    prom('08:54', '09:30', 'SlowPages', application='shop'),
    prom('09:02', '09:40', 'StockSyncLate', application='shop'),
    # Unrelated, in the middle of it.
    prom('09:00', '09:25', 'ExchangeRateFeedLate', feed='daily-rates'),

    # Two unrelated failures in the same minute.
    prom('10:30', '11:05', 'CardPaymentsFailing', application='payments'),
    prom('10:32', '11:10', 'RefundsFailing', application='payments'),
    check('10:30', '11:35', 'dc-mail-1', 'smtp', 2, 'SMTP CRITICAL - connection timed out'),
    check('10:36', '11:40', 'dc-mail-1', 'queue', 1, 'MAILQ WARNING - 812 messages'),
    prom('10:34', '11:38', 'MailQueueGrowing', host='dc-mail-1'),

    # The office switch dies. Everything behind it disappears.
    down('12:05', '12:50', 'office-sw-1'),
    *[fault for host in OFFICE for fault in (
        down('12:05', '12:50', host),
        prom('12:05', '12:50', 'HostUnreachable', host=host))],

    # The helpdesk again, more than five hours later.
    prom('13:40', '14:15', 'HelpdeskDown', application='helpdesk'),

    # The cache server gets worse before it gets better.
    check('14:20', '14:35', 'dc-cache-1', 'memory', 1, 'MEMORY WARNING - 88% used'),
    check('14:35', '15:10', 'dc-cache-1', 'memory', 2, 'MEMORY CRITICAL - 97% used'),
    prom('14:28', '15:05', 'CacheEvictions', host='dc-cache-1'),

    # Billing and the warehouse, overlapping but unrelated.
    prom('15:30', '16:15', 'InvoiceJobsFailing', application='billing'),
    prom('15:45', '16:20', 'InvoiceQueueOld', application='billing'),
    prom('16:00', '17:00', 'ScannerSyncFailing', application='warehouse'),
    prom('16:10', '17:10', 'PickListsLate', application='warehouse'),

    # A single warning on one host.
    check('16:30', '18:30', 'office-print-1', 'toner', 1, 'TONER WARNING - 4% left'),

    check('17:45', '18:15', 'dc-web-1', 'http', 2, 'HTTP CRITICAL - 503 Service Unavailable'),
    prom('17:43', '18:12', 'HighLoad', host='dc-web-1'),

    # dc-app-2 dies again, at once this time, 14 hours after the first failure.
    down('18:40', '18:56', 'dc-app-2'),
    check('18:40', '18:55', 'dc-app-2', 'http', 2, 'HTTP CRITICAL - connection refused'),
    check('18:40', '18:55', 'dc-app-2', 'worker', 2, 'PROCS CRITICAL - 0 workers'),
    prom('18:40', '18:56', 'HostUnreachable', host='dc-app-2'),

    # The office file server fills up and nobody fixes it.
    prom('19:30', END, 'DiskAlmostFull', host='office-files-1'),
    check('19:40', '20:30', 'office-files-1', 'disk', 1, 'DISK WARNING - /share 91% used'),
    check('20:30', END, 'office-files-1', 'disk', 2, 'DISK CRITICAL - /share 98% used'),

    # Payments again. One alert clears, the other is still firing at the end of the day.
    prom('20:45', '21:30', 'CardPaymentsSlow', application='payments'),
    prom('21:10', END, 'SettlementFileMissing', application='payments'),
]

# What an operator does in Icinga 2 during the day.
ACTIONS = [
    {'at': '01:28', 'action': 'schedule-downtime', 'host': 'dc-db-2', 'service': 'postgres',
     'data': {'start': '01:30', 'end': '02:10', 'fixed': True, 'author': 'operator',
              'comment': 'Planned upgrade of the standby database'}},
    {'at': '10:45', 'action': 'acknowledge-problem', 'host': 'dc-mail-1', 'service': 'smtp',
     'data': {'notify': True, 'author': 'operator', 'comment': 'Looking at the mail server'}},
]


def minutes(text):
    parts = [int(part) for part in text.split(':')]
    return parts[0] * 60 + parts[1] + (parts[2] / 60 if len(parts) > 2 else 0)


def main():
    here = Path(__file__).parent
    rules = ['# Generated by day.py. `for: 6s` is two minutes of the simulated day.',
             'groups:', '  - name: day', '    rules:']
    for name, (metric, limit, severity, summary) in ALERTS.items():
        rules += [f'      - alert: {name}',
                  f'        expr: max without (instance, job) ({metric}) > {limit}',
                  '        for: 6s',
                  f'        labels: {{severity: {severity}}}',
                  f'        annotations: {{summary: {json.dumps(summary)}}}']
    (here / 'alert-rules.yml').write_text('\n'.join(rules) + '\n')

    objects = ['// Generated by day.py.']
    for host in HOSTS:
        kind = 'lab-switch' if host == 'office-sw-1' else 'lab-host'
        objects.append(f'object Host "{host}" {{ import "{kind}" }}')
    for host, service in SERVICES:
        objects.append(f'object Service "{service}" {{ import "lab-service"; host_name = "{host}" }}')
    for host in OFFICE:
        objects += [f'object Dependency "switch-{host}" {{', '  parent_host_name = "office-sw-1"',
                    f'  child_host_name = "{host}"', '  states = [ Up ]',
                    '  disable_notifications = true', '}']
    (here / 'icinga2-objects.conf').write_text('\n'.join(objects) + '\n')


if __name__ == '__main__':
    main()
