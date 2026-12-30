# Browser checks

Run on 2026-12-29 with Playwright 1.66.1, headless, against a production image built from this branch. Every fixture used its own random project, made-up people and made-up secrets. The sign-in flow ran on an image built from `aa2222cf`. The commit after it, `a3d2fc80`, changes two font weights and one row height.

## Sign-in flow

`tool/evaluation/test/console_sign_in.mjs` passed in all three browsers.

| Browser | Version | Result |
|---|---|---|
| Chromium | 161.0.8219.4 | passed |
| Firefox | 162.0.1 | passed |
| WebKit | 27.2 | passed |

In each browser the flow checked:

- Every list address showed the sign-in form to a signed-out visitor and read no list.
- The first admin signed up and invited a reader. The reader signed in, and a reload showed the changed role.
- After a server restart both lists reconnected and showed a new alert.
- An interrupted sign-out was reported and not repeated. A confirmed one ended the session.
- A refused cookie was not shown as success. An expired cookie signed the person out without a warning.
- Removing the person cleared the open list and stopped it. A new invitation let the person back in.
- No body or stream message held a session, and the page contacted only its own server.

## HTTPS flow

`tool/evaluation/test/https_access_test.dart` passed 8 of 9 tests, on an image from before `aa2222cf`. That commit changed only placeholders, column widths, phone margins and one Tab stop. `remote_https_only` could not run here, because it creates a network namespace with `sudo` and this computer asks for a password. It is not proven locally. The CI job runs it.

## Addresses and history

`/` and `/incidents` open Incidents. `/alerts` opens Alerts, and so does an unknown address, as on `main`. Back and Forward move between the two lists. Reload keeps the list. The navigation links carry real addresses, and changing the list does not reload the page. After opening `/` or an unknown address, the first Back stays on the same page, as on `main`.

## Names in the accessibility tree

- The navigation is "Main". Its links are "Incidents, 25 open incidents" and "Alerts, 80 firing alerts". Without a loaded total, the names have no count.
- The account reads "Signed in as mira.holt@example.test, operator", followed by the button "Sign out".
- The page title is a level 1 heading and each group is a level 2 heading. The browser title is "Incidents · Correlia" or "Alerts · Correlia".
- Each row is one button with the number, status, severity, count, rule, owner and times, and it says whether it is open.
- An open row is the region "Incident 1042 details" with the table "Alerts in incident 1042".
- The phone menu opens the same navigation with the button "Close navigation".

## Keyboard

Tab goes through Correlia, Incidents, Alerts, Sign out and then the list. The rows are one Tab stop, and the arrow keys move between them. Enter opens and closes a row. In an open row Tab reaches the related link, "Show full" and the source links. The Alerts list has two Tab stops without a visible ring. `main` has the same two.

I read the tree and the focus order from Chrome.

## Screen reader walk

On 2026-12-30 I walked through the preview page with Orca 46.1, a real screen reader for Linux, in Chromium 161.0.8219.4. Both ran in an unprivileged container with a virtual display. Real key presses drove the page, and I read what Orca said from its log. The page has made-up data and needs no credentials. The build held the fixes of the first pre-ship review. NVDA, JAWS and VoiceOver were not tested.

At 1440 px Orca said:

- On arrival, the live summary: "25 open incidents, highest critical", then the groups below their threshold.
- Tab: "navigation Main", "Correlia", "Incidents, 25 open incidents", "Alerts, 80 firing alerts", "Sign out push button", then "leaving navigation".
- The first row: "Incident 1041, Open. Severity critical. 6 of 9 firing. Rule service-latency", its values, its owner, its times and "collapsed push button". The down arrow read the next row.
- Enter on a row: "expanded", and "collapsed" after a second Enter.
- Tab into an open row: "region Incident 1042 details", "incident 1038 link", then "Alerts in incident 1042. table with 15 rows 6 columns" and the button "Show full source IDs".
- Jumping by heading: "Watch heading level 2" in the navigation, "Incidents heading level 1", "Open 25 heading level 2".
- Enter on "Alerts" opened the list. Orca did not announce the new page by itself. Tab then reached "Sign out" and the entry "Filter by summary, source or severity".
- The browser's Back moved the focus to "Incidents, 25 open incidents", and Orca read it.

In a 500 px window Orca said "Open navigation collapsed push button". Enter opened the menu and moved to "Incidents, 25 open incidents". Tab stayed inside the menu. Escape closed it and went back to "Open navigation".
