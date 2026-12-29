# Activation check

Run on 2026-12-28 on the owner's PC in WSL Ubuntu 24.04, with Docker 29.6.0 and Compose 5.1.4. The new image was built from commit `85aed6ac`, the old one from the tag `v0.1.0`. Each install had its own random Compose project name and made-up addresses and was removed afterwards. Browsers ran headless.

## Upgrade, registration and grant

One script ran this on one install, in this order. Its people were an installation admin and two viewers, Sam and Ann. Times are UTC.

| Time | Step | Result |
|---|---|---|
| 21:48:53 | 0.1.0 stores the firing alert `BeforeUpgrade` with the label `team=payments` | Stored, with an incident |
| 21:49:07 | Stop every process, then start the new version on the same data | Ready |
| 21:49:08 | Run the label query exactly as `docs/ingest-pipeline.md` shows it, with the replacement it gives for Compose | No row, as the guide warns |
| 21:49:11 | Send three new alerts, labelled `payments`, `Payments ` with a trailing space, and nothing. Run the query again | `"payments"\|8\|1\|1` and `"Payments "\|9\|1\|1`. The quotes show the space |
| 21:49:21 | Sam opens the Alerts page | All four alerts |
| 21:49:25 | The admin creates the team with `tool/team_session.py` | `200` with the key `payments` and its name |
| 21:49:51 | Sam's page stays open, without a reload | The new alert labelled `payments` disappears. The other three stay |
| 21:49:56 | The admin makes Sam a viewer of the team, then lists its members | `200 null`, then a page with Sam |
| 21:50:01 | Sam's page stays open | The alert is back. Ann, outside the team, still does not get it |
| 21:50:15 | Restart with a higher revision whose rule names a team that does not exist | Correlia does not start. The log says `correlation.rules[0].team: unknown_team`, and revision 1 stays active |
| 21:50:31 | Restart with a higher revision whose rule names `payments`, then send an alert | Revision 2 is active. The new incident and its alert reach Sam, not Ann |

The alert took 26 seconds to leave the open page and 5 seconds to come back. The console replaces its whole Alerts list on every third ten-second check, so leaving can take up to about 30 seconds. A change of a person's own roles shows at the next check.

After registration both viewers still saw four open incidents, because none of the older incidents had a team. After revision 2 Sam saw five and Ann four. `BeforeUpgrade` stayed visible to both: 0.1.0 stored no team label with it, and it had not been sent again.

The first two attempts of this script failed on the script itself. One used an image name that the setup script refuses, and one searched the page for a word that Flutter's hidden text also contains. No product file changed between the attempts.

## The HTTPS site, H15 and H16

`built console claims signs in reloads receives a live alert and signs out` in `tool/evaluation/test/https_access_test.dart` passed in 42 seconds against the new image, on its own fresh install behind nginx. It needed a Chromium from Playwright 1.66.1, because this machine has no Chrome. The first attempt stopped at that missing program.

- H15: with forwarding headers, an anonymous read got 401. The admin's listed calls got 200 and a call outside the list 404. A viewer could read incidents, and `deadLetter.status` answered `operator_access_denied`.
- H16: the server ended the viewer's open live stream after the sign-out. No later wake-up arrived, and the old session could neither read nor reconnect.

## Registry, roles and refusals

The end-to-end files `call_access`, `code_sign_in`, `people_rpc`, `team_access` and `incident_operator_delivery` passed together, 54 tests. The registry and team database tests passed in groups 2 to 4.

| Check | Compared | Result |
|---|---|---|
| Dispatch against the independent table (AC16) | 35 single calls and one stream | Equal. A dropped call and a call of the wrong kind each fail the test |
| Persona runs (AC16, AC13) | 32 protected calls for each listed role, four public calls anonymously and as one viewer | Every result as listed, with a positive control for each |
| Team calls (AC15) | Five calls with valid and invalid input, including an admin demoted during the same session | Only current admins get in. Refused writes change nothing |
| Calls that read or change incidents and alerts (AC17, TR6, TA3) | 15 calls with a rule that refuses everyone | No row, detail, note, count, flag or change gets through. The same calls succeed under the real rule |
| Activation through the API (TA6) | Stored alerts, both feeds, both snapshots and stored simulation, through a second API process | Hidden after registration, visible after a grant, hidden again after its withdrawal |

`mise run check` passed on the finished code. It includes the generated-code check, 994 fast server tests, 130 and 43 tool tests, and 347 widget tests. The widget tests contain the existing cases for masked links and a hidden merge, for lists that reset when rights change (LV10 to LV13), and for delayed and partial reads. This change adds no Flutter code.

## SEC-7

SEC-7 holds for the calls that exist today: both exact comparisons and the refused, missing and permitted controls pass in the ordinary database and end-to-end tiers. A new call reopens it.

These stay outside the proof:

- Later M4 work: the incident page, the rules screens, history and deliveries. Each needs its own proof.
- Installation operators see installation-wide counts in `icinga2Stream.status` and can use active mappings in `mappingPreview`.
- People who can read an incident see the email addresses of those who acted on it, and which alerts belong to it.
- Admins, database and server operators, people who publish rules, and wrong team labels from a source or an enrichment.
- NATS, webhooks and mail. Configured outputs still receive everything routed to them.
- Traffic timing, gaps in cursors, version changes that can be inferred, and data delivered before a restriction.
