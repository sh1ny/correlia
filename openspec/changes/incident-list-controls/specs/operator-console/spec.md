## MODIFIED Requirements

### Requirement: Navigate between live read-only console lists

For a confirmed person the console SHALL open Incidents at `/` and `/incidents` and Alerts at `/alerts`. With a valid address both lists SHALL stay live while either list is hidden. Incidents SHALL expand in place and expose no incident mutation, notes, text search or settings.

#### Scenario: UI1 switch tabs and return to the same place
- **WHEN** a reader opens an incident, pages its alerts, scrolls, uses Alerts and returns by navigation or browser history
- **THEN** the browser title and path identify the selected list, the original scroll and member pages remain, and keyboard focus stays on the selected navigation item or the closed menu button until the reader returns to the list
- **AND** both lists have continued to receive changes; any structural incident change that would disturb the reader waits as if they were still there

#### Scenario: UI2 direct navigation and the existing alert list
- **WHEN** a reader opens or reloads `/`, `/incidents` or `/alerts`, or enters a summary, source or severity value in the existing Alerts filter
- **THEN** the first two paths open Incidents and the third opens Alerts. The Alerts filter sits above the status line after the first successful read. Alerts keeps its filtered live rows, partial count, time fields, selection and source link. Neither list adds an incident action
- **AND** with a filter, the Alerts bar reports loaded matches, for example “1 of 2 loaded alerts matches the filter.” A partial list also gives the full firing total, separate from the loaded match count. Without a filter the bar keeps its firing-alert count.

### Requirement: Show the honest incident window and full counts

Incidents SHALL display the bounded crossed list in the selected sections with full matching totals and exact omitted counts. Its rows SHALL show current and peak severity, status, number, opening rule and shared values, ownership, firing and total member count, opened time and last visible change.

#### Scenario: UI3 first snapshot is pending or empty
- **WHEN** the incident snapshot is pending, then completes without crossed incidents with or without active rules
- **THEN** the connection reads “Connecting” with a hollow circle and the list reads “Loading incidents” with 14 unfocusable skeleton rows; only a tab that has received its first list shows a count
- **AND** the empty result distinguishes “No incidents yet” from “No correlation rules are configured”, shows the last update, and has no list tab stop

#### Scenario: UI4 complete list and no open incident
- **WHEN** a live list has open and ended rows, then the last open incident ends or a severity choice leaves just one section with matches
- **THEN** section totals and Last update are current. Without filters the empty Open section says "No incident is open." With filters an included empty section says "No open incident matches the filters." or "No resolved or closed incident matches the filters." Tab reaches the first available row
- **AND** an excluded section has no heading or empty message. An included section with matches beyond the window is not empty

#### Scenario: UI5 the 500 limit distinguishes omitted open and ended incidents
- **WHEN** the current query has exactly 500 matches, then more, with open only, ended only or both sections
- **THEN** exactly 500 has no limit notice. Above 500 the limit notice gives shown and total matches and names every omitted category with its exact count. Ended only never discusses open incidents. When open is included but only ended rows are missing it confirms all matching open rows fit
- **AND** the final line follows the last included section, even for Open only. It names only missing categories, using singular for one. End selects the last loaded row
- **AND** with or without filters, yellow means at least one open omission. For one alone say "1 open incident is missing." For one open and twelve ended say "1 open and 12 resolved and closed incidents are missing." Prefix the latter with "500 of 513 matching incidents shown." under a filter or "500 of 513 incidents shown." otherwise. Without filters a lone ended omission ends the list with "1 older resolved or closed incident is not shown."

### Requirement: Show hidden groups without changing list navigation

Without a status or severity restriction the console SHALL show separate, noninteractive lines for open and resolved groups that never crossed their thresholds. A group closed by hand or merged before reaching its threshold SHALL appear in neither count. The console SHALL place the lines in the matching sections, or below an empty list in open-then-resolved order. Hide both lines under either restriction, including in speech. Sort alone is not a restriction.

#### Scenario: UI21 hidden counts have their own placement and grammar
- **WHEN** either hidden count is zero, one or several, including no listed open rows, no listed ended rows, an empty list with or without rules, and a partial ended list
- **THEN** zero hides the line, singular and plural read correctly, “more” appears only when that section has shown rows, the older-incidents line precedes the resolved hidden line, and neither line takes focus or responds to navigation

#### Scenario: UI22 an uncrossed group becomes listed
- **WHEN** one of several or the last open hidden groups crosses while the reader is busy
- **THEN** displayed counts and existing line text update, a zero line says “No more groups are below their rule's threshold.” while held, and the new incident joins at its sorted position with “New” when changes are applied
- **AND** the changed line is highlighted without taking focus

#### Scenario: UI23 first appearance and last removal respect the reader
- **WHEN** the first open hidden line would appear while busy or a displayed hidden line falls to zero without another move
- **THEN** the debut of the open line offers “Show changes,” but a held removal alone shows no banner and waits until idle; a new resolved hidden line can appear immediately at the end

#### Scenario: UI24 resolve and reopen transfer both numbers together
- **WHEN** a hidden group resolves or reopens while the reader is busy, including a transfer from one to zero on either side
- **THEN** both new counts appear in one update, no listed count changes, a retained zero line loses its number without moving the reader, and “Show changes” only appears if another structural change requires it

### Requirement: Request and enter a code

The console SHALL take an email address and then a six-digit code at `/sign-in`. It SHALL give the same response for every ordinary acknowledgement without revealing invitation status or promising delivery. On either page, "Use another address" SHALL return to the previous step with the address filled in and the old code cleared. Sending again requires a new user action. On confirmation as the requested person, open the received incident address if present, otherwise `/incidents`.

#### Scenario: CS4 Invited reader
- **WHEN** an invited reader submits their address and enters the matching code, including a paste with a space between groups of digits
- **THEN** the code step names the address and ten-minute lifetime, and the console opens Incidents showing the server's email and role

#### Scenario: CS5 No mail
- **WHEN** the address is unknown, the server is busy, the limit is reached, delivery fails or the request sends mail, and the server gives its normal reply
- **THEN** the same code step appears for the supplied address in every case, with no delivery claim, countdown or membership hint
- **AND** going back sends nothing, and submitting the unchanged address requests another code

#### Scenario: CS6 Invalid or refused entry
- **WHEN** someone submits an incomplete address, a code other than six digits, or a six-digit code the server refuses on either page
- **THEN** local errors name the field without submitting it, and every refused code gets the same actionable message without guessing the cause or signing anyone in

### Requirement: Sign out this browser once

On either list, signing out SHALL clear the person's console state and request an end to this browser's session once. Only a confirmed sign-out or confirmation that this session has already ended SHALL count as signed out. The console SHALL NOT remember an attempt for retry. A later reload uses the actual cookie, not an earlier sign-out intention.

#### Scenario: CS13 Confirmed sign-out
- **WHEN** a reader signs out after filtering Alerts and expanding an incident, then revisits both lists by history or reload
- **THEN** the old session no longer returns a person, both list links show sign-in, and no identity, selection, Alerts filter or expansion returns. Only incident choices in the visited address survive for the next confirmed person, who sees only their own results

#### Scenario: CS14 Lost sign-out reply
- **WHEN** the connection fails during sign-out and then returns
- **THEN** personal state clears, the reader sees that server sign-out was not confirmed and the session may still be active, and no automatic sign-out follows reconnect, reload or another sign-in
- **AND** reloading can restore the old person only if the server still accepts the cookie

#### Scenario: CS17 Already signed out
- **WHEN** the server confirms the session is no longer valid during sign-out
- **THEN** the browser shows sign-in with the signed-out notice, no warning about a possibly active session and no personal state

## ADDED Requirements

### Requirement: Operate the incident controls at every width

The console SHALL put status, severity and open order on their own line above the list. Show them directly from 680 effective list pixels and behind Filters below that. Keep keyboard, touch and speech access in both themes through 200 percent text. Navigation counts all readable crossed open incidents. Included sections count all matches, even beyond the window.

#### Scenario: IQ11 Choices and clear
- **WHEN** a reader chooses Open only, Error and above and Newest first with four readable open incidents, two of which match, then clears both restrictions
- **THEN** navigation says four open and the summary says "Filtered: 2 of 4 open". No ended section or threshold lines appear. Clear filters restores four and both applicable threshold lines without changing order. Selecting the default order restores the bare address
- **AND** the Severity menu explains current versus peak and says "Unknown counts as below warning." A severity restriction adds "matched by peak severity" to the ended heading, including when a critical match now says None
- **AND** `st=ended&severity=critical&sort=new` has no open section or order button. It explains the fixed latest-change order and keeps newest for when open incidents return

#### Scenario: IQ12 No match or too many
- **WHEN** Critical only leaves neither status with a match, or Ended only and Critical only leave no ended match
- **THEN** "No incident matches the filters" appears with both unfiltered readable totals and Clear filters. The heading is announced without moving focus from the choice
- **AND** with 501 open and 12 ended matches the warning replaces the filtered summary and gives 500 of 513, one open and 12 ended missing. The final line says "1 open and 12 resolved and closed incidents that match are not shown." With 499 open and two ended it says "1 older resolved or closed incident that matches is not shown." With 501 open only it says "1 open incident that matches is not shown."

#### Scenario: IQ13 Fold and use a menu
- **WHEN** a reader at 1440, 1400, 1217, 901, 760, 390 and 320 px operates each choice in light and dark with normal and doubled text
- **THEN** 679 effective list pixels shows Filters and 680 shows direct controls. At 901 normal window pixels the 685-pixel list has direct controls and phone rows. Rows alone change at 760 list pixels. At doubled text only 1440 and 1400 among these windows show direct controls. No text clips or needs sideways scrolling
- **AND** the disclosure names choices and counts restrictions, not order. It stays open after a choice. Crossing the fold closes a menu and focuses its matching button or the closed disclosure. Clear returns focus to Status or the closed Filters button
- **AND** Tab reaches Filters and order before the list. Enter, Space or Down opens at the selection. Arrows, Home and End move. Enter or Space commits once. Escape returns focus and Tab moves on. Escape also closes Filters. Speech gives the menu note, value, selection and expanded state. Row keys stay local

### Requirement: Restore the address without reusing another answer

The console SHALL keep the incident choices in browser history. A changed query SHALL start a fresh incident view without displaying old data as its answer. An invalid query SHALL show an error instead of loading incidents. No obsolete response, retry or queued announcement may alter the current view. Sign-in and access checks take precedence over all results.

#### Scenario: IQ14 Shared address and history
- **WHEN** someone opens a filtered link signed out, confirms their identity, changes a choice, visits Alerts, returns, uses Back and Forward and reloads
- **THEN** the form precedes any list calls. Confirmation opens the linked choices for that person. Each real choice adds one history step, not a menu visit, re-selection or live update. History restores criteria, including errors, with menus closed. Returning from Alerts to unchanged choices preserves reading position and panels
- **AND** a bad link stays bad after sign-in. Direct sign-in without an incident destination still opens the default list. Replacing the list pair while on Alerts does not lose the delegate's return link. IQ6 governs undecodable links

#### Scenario: IQ15 Late answer and loss of access
- **WHEN** an edit replaces an expanded list, a newer snapshot succeeds and an older reply, error, panel refresh or retry arrives
- **THEN** the choice immediately closes incident details, returns to the top and keeps focus on the control. While loading, show the new choices without old rows, match totals or last update. Only the latest accepted answer supplies them and announces the result once
- **AND** keep the last accepted navigation count, even zero, while a valid edit loads or if the read fails without losing access. Never show it before the first answer, on an invalid link or after losing rights. Late work cannot change either list, badge, cursor, announcement or focus
- **AND** loading after an edit preserves Live, Offline, Reconnecting or Catching up. Error and Delayed return to Live pending the new result. A failed choice shows Error. Connecting is for the first answer of a fresh pair, including after rights change. The first valid choice after a bad link uses the incident list's own state, so it can say Connecting or Catching up until that read settles
- **AND** a current stamp change clears both lists and all retained details before reloading under the same address. Current policy refusal clears both and retains the address for Try again. Sign-out or expiry removes identity and data, leaving the form at the current address. History cannot restore data without confirmation

### Requirement: Hold changes within the same query

While the query stays the same, the console SHALL apply its normal busy, anchor and focus rules to matching rows. Full match totals update with the current window. An expanded row outside that window SHALL freeze with its last read time and an explanation that covers either displacement or a lost match. Only current rows are incident link targets. Losing access overrides retention.

#### Scenario: IQ16 A row leaves and another arrives
- **WHEN** a busy reader has an open-only expansion that resolves, a collapsed row stops matching, another starts matching and a severity change reverses two retained rows
- **THEN** current totals update without reordering and may be lower than the number of rows under a heading. The waiting notice replaces the normal summary or limit notice. Count arrivals, departures and moves separately. A lone collapsed exit says "1 incident would leave the list." Show changes or idle applies the latest order with the surviving anchor
- **AND** when a readable feed update changes a departing collapsed row from error to warning, show warning in place without restoring membership or a link target. With all three kinds pending, say "1 new incident, highest critical. 1 other would move. 1 would leave the list."
- **AND** a frozen expansion counts as neither a match nor a pending departure. With or without filters its visible notice and speech say it is no longer in this list, not that 500 displaced it. Keep the last read time. Even at zero matches it stays under the zero heading until collapse or re-entry, never as a link target. Collapse restores nearby focus or the controls. Re-entry refreshes it. The address never changes

#### Scenario: IQ17 Offline with a filter
- **WHEN** transport fails and recovers, once with unchanged choices and once after an offline edit
- **THEN** unchanged choices retain stale rows with last success until access is checked and a fresh snapshot refreshes open panels. An edit changes the address and clears the previous result immediately except for the last authorized open count. Recovery requests only the latest criteria. Neither case replays missed incident pages or resets Alerts without cause
