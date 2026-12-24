# Checklist for the recorded day

The company in this recording is invented. It runs a web shop. Its servers are in a data centre (names start with `dc-`) and its staff work in an office (names start with `office-`). Two monitoring systems watch everything. Icinga 2 checks the machines. Prometheus, through Alertmanager, watches the machines and the business applications.

Correlia received every alert of one day, from midnight to midnight, and grouped them with three rules:

- **host.** Two or more alerts on the same host are one incident. A single alert on a host is not.
- **application.** Every alert about the same business application belongs to one incident, from the first alert on.
- **site.** Three or more unreachable hosts at one site are one site incident.

If the same problem returns within 30 minutes after its incident resolved, the old incident opens again. After that, a new incident starts and links to the old one.

Open `http://127.0.0.1:18082/incidents`. If the console asks who you are, [sign in](../../../tool/evaluation/bundle/README.md#sign-in) first. The entries below are in the order of that list. Click a row to see its alerts. Tick an entry if the incident holds the alerts it should hold, and write a note if it does not.

The replay squeezed the day into 72 minutes, so each entry gives two times: when it began in the story, and the "Opened" time in the console.

The console shows each alert by its summary. Icinga alerts look like `dc-app-2!http OK` for a service and `dc-app-2 UP` for a host. They show the latest state, so a resolved incident lists them as `OK` or `UP`.

## Still firing at the end of the day

- [ ] **1. application = payments.** Began at 20:45, console 20:22. Card payments became slow in the evening and recovered at 21:30. At 21:10 the bank's daily settlement file was missing, and it is still missing.
  - Should be in it (2): Card payments are slow (cleared); The daily settlement file from the bank is missing (still firing).
  - Should not be in it: the payment alerts from the morning. Those are in entry 11, and this incident should link to it.
- [ ] **2. host = office-files-1.** Began at 19:30, console 20:18. The disk of the office file server fills up, and nobody fixes it.
  - Should be in it (2): The disk on office-files-1 is almost full (still firing); office-files-1!disk CRITICAL (still firing, first a warning and then critical).
  - Should not be in it: the alert from 12:05, when this server was unreachable with the rest of the office.

## Resolved

- [ ] **3. host = dc-app-2.** Began at 18:40, console 20:16. The application server died for the second time that day and was back after 16 minutes.
  - Should be in it (4): dc-app-2!http; dc-app-2!worker; dc-app-2 (the host itself); dc-app-2 does not answer ping.
  - Should not be in it: anything from the failure at 04:10. That is entry 15, and this incident should link to it.
- [ ] **4. host = dc-web-1.** Began at 17:43, console 20:13. The web server was overloaded and stopped answering.
  - Should be in it (2): dc-web-1 is overloaded; dc-web-1!http.
- [ ] **5. application = warehouse.** Began at 16:00, console 20:08. The warehouse scanners could not synchronise, and the pick lists became late.
  - Should be in it (2): Warehouse scanners cannot synchronise; Warehouse pick lists are late.
  - Should not be in it: the invoice alerts, which were still firing when this began.
- [ ] **6. application = billing.** Began at 15:30, console 20:06. Invoice jobs failed and invoices waited too long.
  - Should be in it (2): Invoice jobs fail; Invoices are waiting too long.
  - Should not be in it: the warehouse alerts.
- [ ] **7. host = dc-cache-1.** Began at 14:20, console 20:03. The cache server ran short of memory, first a warning and then critical, and dropped cached data.
  - Should be in it (2): dc-cache-1!memory; dc-cache-1 is dropping cached data.
- [ ] **8. application = helpdesk.** Began at 13:40, console 20:01. The helpdesk went down again, more than five hours after the morning's trouble.
  - Should be in it (1): The helpdesk does not respond.
  - Should not be in it: the morning's outage. That is entry 13, and this incident should link to it.
- [ ] **9. site = office.** Began at 12:05, console 19:56. The office network switch died, and six office machines behind it became unreachable.
  - Should be in it (7): office-sw-1 (the switch); office-cam-1 does not answer ping; office-door-1 does not answer ping; office-files-1 does not answer ping; office-print-1 does not answer ping; office-wifi-1 does not answer ping; office-wifi-2 does not answer ping.
  - Should not be in it: anything from the data centre. The list should also have no separate incident for any of these machines at that time.
- [ ] **10. host = dc-mail-1.** Began at 10:30, console 19:51. The mail server stopped accepting mail, and mail piled up.
  - Should be in it (3): dc-mail-1!smtp; dc-mail-1!queue; Mail is piling up on dc-mail-1.
  - Should not be in it: the payment alerts that began in the same minute.
- [ ] **11. application = payments.** Began at 10:30, console 19:51. Card payments and refunds failed.
  - Should be in it (2): Card payments fail; Refunds fail.
  - Should not be in it: the mail server's alerts.
- [ ] **12. application = shop.** Began at 08:50, console 19:46. The shop's database went down and took the shop with it.
  - Should be in it (7): The shop database on dc-db-1 is down; Customers cannot log in to the shop; Shopping carts fail in the shop; Checkout fails in the shop; Search fails in the shop; Pages in the shop are slow; Stock numbers in the shop are out of date.
  - Should not be in it: "The exchange rate feed is late", which fired at the same time and has nothing to do with the shop.
- [ ] **13. application = helpdesk.** Began at 07:30, console 19:42. The helpdesk went down, came back, and went down again 14 minutes later.
  - Should be in it (1): The helpdesk does not respond. One alert that joined twice, because it fired twice.
  - Should not be in it: the afternoon's outage. The second morning outage should also not have an incident of its own.
- [ ] **14. application = newsletter.** Began at 06:20, console 19:39. The newsletter queue stopped moving.
  - Should be in it (1): The newsletter queue is not moving.
- [ ] **15. host = dc-app-2.** Began at 04:10, console 19:32. The application server's services failed, and six minutes later the whole machine died.
  - Should be in it (4): dc-app-2!http; dc-app-2!worker; dc-app-2 (the host itself); dc-app-2 does not answer ping.
- [ ] **16. application = catalog.** Began at 02:30, console 19:27. A gateway broke, and 40 supplier imports failed within four minutes.
  - Should be in it (40): 40 alerts, "The import from supplier-01 failed" to "The import from supplier-40 failed". One incident, not 40.
- [ ] **17. host = dc-backup-1.** Began at 00:40, console 19:22. The backup server's disk filled up, and somebody cleaned it.
  - Should be in it (2): The disk on dc-backup-1 is almost full; dc-backup-1!disk.

## Should not be in the list

- [ ] `dc-web-2` had one load warning at 05:30. One alert on a host is not an incident.
- [ ] `office-print-1` ran low on toner from 16:30 to 18:30. That is also one alert.
- [ ] "The exchange rate feed is late" (09:00), "A certificate expires within 30 days" and "Always firing, to show that alerting works" (both all day) belong to no host and no application.
- [ ] `dc-db-2` had planned maintenance from 01:30 to 02:10. Icinga held the alert back, so Correlia never received it.

Below the list, the console counts the groups that stayed under their rule's threshold. The story has 12 of them. They are the single alerts on `dc-web-2` and `office-print-1`, the switch and each of the six office machines at 12:05 counted as hosts of their own, the database host in entry 12, and the data centre as a site in entries 3 and 15, when only one of its hosts was down.
