# operator-console Specification

## Purpose

Show operators, in the Flutter web console, live lists of alerts and incidents that follow the change feed without a reload, and open those lists only for a signed-in person.

## Requirements

### Requirement: Live alert list

The console SHALL show the firing alerts with:
- severity;
- summary;
- source instance;
- time since firing began;
- last observed time.

It loads a snapshot and then follows the change feed on every wake-up and at least every 10 seconds without one. A firing alert SHALL appear without a reload, and a resolved one SHALL leave the list.

#### Scenario: New alert appears live
- **WHEN** the console is open and a webhook makes a new alert fire
- **THEN** the alert appears in the list without a page reload

#### Scenario: Resolved alert leaves the list
- **WHEN** a listed alert is resolved by a newer observation
- **THEN** it is removed from the list without a page reload

#### Scenario: Wake-up stream silent
- **WHEN** an alert fires while the console's wake-up stream delivers nothing but stays connected
- **THEN** the alert appears within one 10 second safety pull

### Requirement: Responses applied in order by version

The console SHALL apply snapshot and feed responses in request order, one feed read at a time. It SHALL remember the last version of each alert it removed. No alert's version SHALL move backwards, and no older response SHALL restore a resolved alert.

#### Scenario: Older version arrives after a newer one
- **WHEN** the console holds an alert at version 3 and receives that alert at version 2
- **THEN** it keeps version 3's status, severity and summary

#### Scenario: Delayed older response after a resolution
- **WHEN** a feed response carrying alert X firing at version 2 arrives after the console has already removed X on its resolution at version 3
- **THEN** X stays out of the list

### Requirement: Bounded partial snapshot

The snapshot SHALL hold at most its limit of firing alerts, ordered by severity and then newest firing, with the count of firing alerts it omits. While the console's list is partial, or once feed additions take the held alerts above the limit, the console SHALL take a new snapshot at the next safety pull and use its omitted count from then on.

#### Scenario: Snapshot bound exceeded
- **WHEN** more firing alerts exist than the snapshot limit
- **THEN** the list shows the limit's worth, ordered by severity and then newest firing, marked partial with a visible count of the alerts not shown

#### Scenario: Complete list grows past the limit
- **WHEN** the snapshot had an omitted count of 0 and feed additions then take the held firing alerts above the limit
- **THEN** by the next safety pull the console takes a new snapshot, holds at most the limit's worth of alerts, and shows the list as partial with the omitted count

#### Scenario: Partial list refills after a resolution
- **WHEN** the list is partial and a displayed alert resolves while an omitted alert is still firing
- **THEN** within one safety pull the console takes a new snapshot that shows the omitted alert and an updated count

### Requirement: Connection loss is visible and recovered

When the wake-up stream drops or transport for an Alerts feed read fails, the console SHALL show a visible disconnected state. It SHALL retry with bounded backoff and resume Alerts from its last cursor. The alerts it already shows SHALL stay on screen, marked as possibly out of date. A cursor the server rejects SHALL make the console take a new snapshot. Access denial and server errors SHALL follow the separate console error behavior, not transport recovery.

#### Scenario: Server restart
- **WHEN** the server stops while the console is open and starts again
- **THEN** the console shows disconnected while it is down, then reconnects, resumes from its cursor and shows changes committed while it was down

#### Scenario: Rejected cursor
- **WHEN** the server answers a feed read with an invalid-cursor error
- **THEN** the console takes a new snapshot and replaces its list with it

### Requirement: Console usability baseline

As ADR 0003 requires from day one, the alert list SHALL:
- let text be selected and copied;
- expose accessibility semantics for each row (severity, summary, source);
- offer an in-app text filter over summary, source instance and severity, since browser search cannot see canvas text;
- render an alert's generator link as a link that can open in a new tab.

#### Scenario: Filter narrows the list
- **WHEN** the list shows alerts with summaries "disk full" and "cpu high" and the operator types "disk" in the filter
- **THEN** only the "disk full" alert is shown, and a live change to a hidden alert keeps it hidden while it does not match

#### Scenario: Filter matches nothing
- **WHEN** the filter text matches no displayed alert
- **THEN** the list shows a "no alerts match" message instead of rows

#### Scenario: Generator link and selectable text
- **WHEN** an alert has a generator link and another has none
- **THEN** the first row shows a link to that URL, the second shows no link, and the row text can be selected and exposes its severity, summary and source through semantics

### Requirement: Navigate between live read-only console lists

For a confirmed person the console SHALL open Incidents at `/` and `/incidents` and Alerts at `/alerts`. With a valid address both lists SHALL stay live while either list is hidden. Incidents SHALL expand in place and expose no incident mutation, notes or settings.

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

### Requirement: Hold structural changes while the reader is busy

The console SHALL update row values and totals from one current read without moving rows while the reader is busy. Insertions, removals and reordering SHALL wait for “Show changes” or an idle reader. Changes SHALL preserve the scroll anchor and expanded incidents and move focus only as required by the reader's action or the disappearance of a focused row.

#### Scenario: UI6 values update but rows wait
- **WHEN** the reader has scrolled, expanded a row, focused a row, selected text or moved the pointer over the list in the last five seconds, and a batch adds or moves rows
- **THEN** statuses and counts update, row positions stay, and “Show changes” describes how many new incidents and other moves are waiting; a count-only update does not report a move

#### Scenario: UI7 show changes preserves the reader's place
- **WHEN** the reader presses “Show changes” or the same changes arrive when the reader is idle
- **THEN** the new order appears without changing the anchored top row or expansion state where those rows remain; explicit apply focuses the first new row or the last used row, while an automatic apply does not steal focus
- **AND** a new row has “New” before its last-change time until both the next applied change batch and 60 seconds have passed

#### Scenario: UI8 an expanded row falls outside the current window
- **WHEN** an expanded incident leaves the 500
- **THEN** its row and already read details freeze with their last update time, do not count as a current row, and disappear when collapsed; focus moves to the next surviving row or the nearest surviving row if it was last
- **AND** the frozen row is not a relation navigation target; references to it remain plain text

### Requirement: Explain an incident without changing it

An expansion SHALL explain why the opening rule grouped its alerts or, for a split-off incident, which incident's grouping it keeps. It SHALL retain the stored grouping values and markers and distinguish lifecycle, ownership and current versus peak severity. It SHALL state only verified move, link and time facts and distinguish a current edited or removed opening rule without changing how incidents are grouped.

#### Scenario: UI9 ownership and severity are separate from status
- **WHEN** open, resolved and closed incidents include owned and unowned rows and severity that has dropped, is unknown, or has no firing members
- **THEN** acknowledgement does not change status, unowned open rows stand out, a different peak value is bold in table layouts, and unknown uses a question mark and neutral wording
- **AND** when no member is firing, outlined bars up to the peak sit beside “None” in Severity now; phones put the peak text after “None”, and ended rows use regular weight for the rule ID

#### Scenario: UI10 resolved is conditional on observed time and rule state
- **WHEN** a resolved incident's rule is unchanged, edited or removed, and the wall clock passes the observed-time limit
- **THEN** its status still states the observed-time cutoff; for an edit it also says the matching alert must still be grouped by the same values, and for removal it says the alert must already have been in processing when the rule was removed
- **AND** if the incident cannot reopen because of its stored policy, split provenance or a newer ordinary incident, “It does not reopen.” takes precedence over any rule condition

#### Scenario: UI11 close and merge explain different histories
- **WHEN** one incident was manually closed with firing members, one with none, and a third was merged
- **THEN** their rows say “Closed by hand” or “Merged into” as applicable, the close explains how many were firing at close, and the merge names the destination, verified actor and time and uses a number only when the moved count is known
- **AND** Status links a displayed merge destination in the sentence without repeating it under Related

#### Scenario: UI12 split, successor and manual relationships are distinct
- **WHEN** an incident is split, receives a merge, reaches its age limit, or has a manual or automatic predecessor link
- **THEN** the expansion names the recorded kind, time and other incident; it does not read a manual link as a move, and a displayed incident can be opened in place while an unavailable or below-threshold one is named without a link
- **AND** Status links the listed origin of an open split and the listed successor of an open incident that reached its age limit, without repeating either in Related; the origin of an ended split appears in Related
- **AND** a below-threshold reference in Status or Related preserves the normal action and time with the same wording for screen readers. It shows the unlinked number followed by “(below its rule's threshold and not listed)” instead of “(not in this list)”. For a manual link, the sentence ends “, which is below its rule's threshold and not listed.”
- **AND** when a successor is linked or a related peer becomes listed, the link appears in place of the unlinked reference without collapsing the expansion or moving focus. The link is underlined at the sentence's size and weight.

#### Scenario: UI13 reopened facts do not guess at missing history
- **WHEN** one incident reopens for an observation earlier than its previous resolve and an older one has only evidence that it reopened
- **THEN** the first gives both observed times in their roles even when the observation is earlier, the second says “Open. It had resolved and reopened.”, and each appends its applicable admission condition; an incident without evidence of reopening has no reopen history in the status

#### Scenario: UI14 rule changes keep the opening policy and combine with status
- **WHEN** a rule is edited or removed for an incident that is open, reopened, split, capped, resolved, closed or merged, including work pinned before the publication that opened the incident after it
- **THEN** the introductory rule sentence does not claim publication was after opening and is independent of status; removed-ended says only “This rule was removed.”
- **AND** an ended state wins over all open history; an open row shows split or reopen history followed by one admission condition, in the order split, refused by cap, removed, edited with the opening cap if set, unchanged with a cap, ordinary admission
- **AND** restoring the identical rule removes the changed-rule explanation without resetting the incident's stored group, policy or history

### Requirement: Read member alerts without losing the reading position

An expansion SHALL page firing and departed memberships in the incident's scroll area. It SHALL show each member's available summary, source, join and departure facts and other crossed active incidents. Loaded rows SHALL keep their place through changes; new memberships wait for “Show them.” A stale page SHALL never append duplicated or skipped members.

#### Scenario: UI15 one alert and a complete small membership
- **WHEN** a reader opens an incident with one alert, then one with 2 to 50
- **THEN** the rule sentence and count pluralize correctly, all members appear in the initial order, and the expanded incident row sticks under the headers except on phones and when it takes more than half of the list

#### Scenario: UI16 later pages add members without losing focus
- **WHEN** a reader opens a large incident and presses “Show 200 more”
- **THEN** 50 rows appear first and up to 200 more per press in the same scroll, the shown and total counts are accurate, focus moves to the first newly shown row, and “Collapse incident” returns focus to the parent

#### Scenario: UI17 expanded memberships change in place
- **WHEN** an expanded incident gains new members, an existing firing member clears and another returns while a later page is open or in flight
- **THEN** existing member rows keep their position and update state, both join times are available on a return, and genuinely new memberships wait behind “Show them” with their count; activating it focuses the alert count heading

#### Scenario: UI18 member loading and retry retain usable data
- **WHEN** an initial page is pending or fails, a later page fails, or an order change invalidates a continuation during a later read
- **THEN** the facts already available stay visible; loading uses at most 50 member skeleton lines, first failure reports that alerts did not load, and a later failure says “The next alerts did not load. The [shown count] above loaded earlier and may have changed since.” with “Try again” and “Collapse incident”
- **AND** after a stale continuation, pressing “Try again” restarts at the first page, keeps the displayed rows and scroll anchor, and merges subsequent pages by alert ID without missing or repeating a member in the refreshed cohort

#### Scenario: A failed refresh warns beside the loaded incident alerts
- **WHEN** a refresh of loaded incident alerts fails while the incident list is current
- **THEN** the panel keeps its alert rows, the incident facts and totals keep updating from the list, and the connection still reads “Live”
- **AND** above the alert table, a warning says “These alerts did not update. They loaded earlier and may have changed since.” or “This alert did not update. It loaded earlier and may have changed since.” for one shown alert, with “Try again” below; this replaces any next-page warning and leaves focus where it was
- **AND** “Try again” restarts at the first page, merges by alert ID without dropping rows or moving the reader, and retains focus on the button while the read runs and if it fails
- **AND** a complete retry or automatic refresh clears the warning, announces the number of loaded alerts, and returns focus to the incident row if the retry button had focus
- **AND** closing and reopening the incident retains an unresolved warning, but connection loss and denied access use the whole-console notices instead

#### Scenario: UI19 missing alert details do not erase membership
- **WHEN** the member read contains a stored membership with no underlying alert details, or an older departure has no known reason or destination
- **THEN** the row says “Details of this alert have expired” and “Unknown” source with no source link if details are missing, retains the membership facts, and says “Left” or “Moved” without an invented destination as appropriate

#### Scenario: UI20 other memberships and long text remain usable
- **WHEN** a member belongs to several crossed incidents and its summary, source, rule, group values or owner is long
- **THEN** loaded incident numbers link in place, omitted numbers are plain, alert summaries wrap without clipping, source IDs follow the source display rules, and abbreviated rule, group and owner text is available in full in the expansion and row's accessible name
- **AND** a moved alert shows its destination once. “Also in” still lists its other incidents.

#### Scenario: UI34 accept new members in bounded pages
- **WHEN** more than 200 new members are waiting behind “Show them”, another joins during that action and a later page of the accepted interval fails
- **THEN** the first batch adds up to 200, the remaining interval can resume without repeating an alert, and the extra join waits for the next acceptance; a failed page preserves every earlier accepted row and its reading position

#### Scenario: UI35 rebases and late responses preserve the newer page
- **WHEN** an ordering change makes a continuation stale during rebase, or a requested page returns after collapse, eviction, denial or a newer accepted member response
- **THEN** an unsuccessful rebase preserves the loaded rows and scroll anchor, and the superseded response adds or replaces no member

### Requirement: Show hidden groups without changing list navigation

Without a status, severity, text or opening restriction the console SHALL show separate, noninteractive lines for open and resolved groups that never crossed their thresholds. A group closed by hand or merged before reaching its threshold SHALL appear in neither count. The console SHALL place the lines in the matching sections, or below an empty list in open-then-resolved order. Hide both lines under any restriction, including in speech. Order is not a restriction.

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

### Requirement: Distinguish stale data, denied access and server failures

The console SHALL distinguish a lost connection, retry, catch-up, a stalled read, access denial and a server error. It SHALL keep the last consistent view where access remains permitted, clear all console data on denial, and reject late results from an older request generation.

#### Scenario: UI25 connection loss and recovery preserve the view
- **WHEN** the stream drops or transport fails, then reconnects while rows and hidden counts are on screen
- **THEN** the console shows Offline, Reconnecting and Catching up with the appropriate last update and retains readable rows until a refusal or changed rights invalidate them
- **AND** Incidents applies one fresh current snapshot without replaying the missed ledger pages, preserves the reader's place and refreshes the panels already open when rights are unchanged; a rejected feed cursor also triggers a snapshot

#### Scenario: UI26 only stalled reads show Delayed
- **WHEN** either list has an open stream and no successful read for 30 seconds
- **THEN** that list says “Delayed” with “This list may be out of date.” and its last update time
- **AND** successful current reads keep both lists Live even when every page reports `heldBack` for more than 30 seconds. Neither list displays or announces a held-back warning

#### Scenario: UI27 refusal clears the whole console session
- **WHEN** the local policy denies access to a list, member or stream request while a previous reply is still in flight
- **THEN** rows, expansions, counts and selections clear, focus goes to the access heading, late replies cannot restore the data, and no retry is attempted until “Try again” is pressed

#### Scenario: UI28 server errors do not look like denied access
- **WHEN** the server fails the first snapshot or a later list read, other than a busy result or access denial
- **THEN** the first case shows the empty Error state with “Try now,” the later case marks the retained list by its last update, and retries occur every 10 seconds without repeated interrupting announcements

#### Scenario: UI32 a first transport failure is offline rather than a server error
- **WHEN** transport fails before the incident snapshot arrives
- **THEN** the console says Offline and retries with backoff, without manufacturing an “as of” time, counts, or an authorization refusal; it takes the initial snapshot once transport returns

#### Scenario: UI33 busy incident reads do not clear a list
- **WHEN** the server temporarily returns busy on a list or member read while the tab also has another read queued
- **THEN** the console keeps its current data and reading place, coalesces outstanding reads and retries promptly without displaying the server-error banner for busy

#### Scenario: CS16 Session ends during use
- **WHEN** either list, a panel or live recovery establishes that the session has ended
- **THEN** both lists clear, including hidden state and the person's identity, sign-in appears, and late responses, Back, pending retries and wake-ups cannot restart either list without a new confirmation
- **AND** an interrupted stream by itself does not establish that the session ended

### Requirement: Keep the approved layout accessible at every width

The console SHALL use the same light and dark foundation on both lists, no horizontal scroll, width-specific column folding, selectable text, keyboard navigation, and named accessible buttons, regions and tables. It SHALL preserve contrast, browser text enlargement, local-time labels and reduced-motion behavior.

#### Scenario: The system theme changes while the console is open
- **WHEN** the system switches between light and dark while a folded list, expanded incident, empty page or error page is visible
- **THEN** text and its background change to the new palette in the same frame without replacing the open page or its data

#### Scenario: UI29 narrow layouts and enlarged text fit without clipping
- **GIVEN** widths below are available list pixels after excluding the fixed navigation and accounting for text scale up to 200 percent
- **WHEN** the incident list is at least 1184 px wide at normal scale, then narrows through 1183, 1100, 1000, 760 and 759 px
- **THEN** from 1184 px the row has ten cells on one line at least 40 px high. From 760 to 1183 px it keeps every fact on two lines at least 56 px high. Below 760 px the phone row keeps the severity, the peak after it when it differs, status, number, rule and values, owner, alert count and both times
- **AND** expanded facts use two columns from 1184 px and the member table shows all columns above 1000 px. Enlarged text increases minimum heights
- **AND** at all widths and in both themes fields fit without horizontal scrolling or clipped content, short times have exact tooltips, and phone targets remain at least 44 pixels
- **AND** long counts wrap rather than truncate. A short status and its tag in the one-line layout convey the same facts as the full status on narrower rows and in speech
- **AND** status words and times stay whole. An action moves to its own line at enlarged sizes when it no longer fits beside the message. Icons scale with the text.
- **AND** a resolve, reopen, cutoff, successor, acknowledgement, join or departure from a different local day includes its date and UTC offset

#### Scenario: UI30 focus and selection operate independently
- **WHEN** the reader uses Tab, Up, Down, Home, End, Enter, Space or Escape, selects text with the pointer, or follows a link to a listed incident
- **THEN** the list is one tab stop, row navigation skips static text, expand and collapse keep or restore focus, selecting text does not toggle the row, and an incident link expands, scrolls to and focuses its destination
- **AND** the focused row shows a 2-pixel outline only when the last input was a key press. Pointer actions still move focus when required.

#### Scenario: UI31 announcements and motion do not compete with reading
- **WHEN** the reader opens a row or receives rapid updates with a screen reader or reduced motion enabled
- **THEN** the row speaks its expanded state and facts, details and alerts have their named region and table, decorative symbols are silent, changed values do not chatter, the latest polite message is delivered at most once every 10 seconds, and reduced motion removes the arrow turn but keeps the update tint

### Requirement: Show source IDs without ambiguity on both lists

The console SHALL show a named source by name alone in wide tables in short mode, with the full ID on hover and after Show full. It SHALL show the full ID below the summary on narrow screens and allow readers to copy full IDs. An unnamed or removed source SHALL keep its ID, never abbreviated when the ending collides. Neither list shows the source kind.

#### Scenario: UI36 source IDs are unambiguous and findable
- **WHEN** a reader uses either list at wide and narrow widths, uses the Source header control, or loads two distinct IDs with the same last eight characters across either list
- **THEN** at 1,000 list px the full ID sits under the summary without a Source column or toggle. At 1,001 list px the Source column shows a name alone or, for an unnamed or removed source, the last eight characters with a tooltip for the full ID. An ID of eight characters or fewer is already full
- **AND** a name wraps after hyphens first, then inside a piece too wide for its column. It never loses letters
- **AND** full IDs wrap only at hyphens regardless of platform, copying a wrapped all-digit ID returns it unchanged, and only a missing alert record shows “Unknown”
- **AND** the wide header control shows “Show full” or “Show short” with the corresponding accessible name ending in “source IDs”; it stays in view, retains focus and switches both lists until reload, while row IDs are selectable text
- **AND** receiving a collision or changing the display mode preserves the first visible row and its offset in both lists, including a member row and the hidden tab
- **AND** all IDs count toward collisions until reload or access reset. Only unnamed sources show a full ID because of a collision. A late reply after denial cannot restore one. At normal scale Alerts keeps 170 px and members keep 120 px, increasing to 160 px in full mode or while known IDs collide
- **AND** for an unnamed source the Alerts row ends in `source ending 11111111` or `source` and the full ID for a collision. The cell says `Source ending 11111111` when short or `Source 11111111-1111-4111-8111-111111111111` when full. Missing details say `Source unknown`
- **AND** the Alerts filter matches the full source ID, including any visible suffix, without regard to case

#### Scenario: SN9 Read and copy a named source
- **WHEN** the reader uses Alerts or an expanded incident with a named source, including a departed member with Also in or Moved to
- **THEN** the short wide cell shows only `icinga-fra`, even in a collision. Hover gives `icinga-fra, ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7`. Show full gives `icinga-fra  ID`, then `3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7` below. Show short restores the name alone
- **AND** at 700 to 1,000 list px show `icinga-fra  ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7` under the summary on one line if it fits. Below 700 put the name above `ID` and the whole UUID. Use normal text for the name and grey for ID text. Departed source text is all grey
- **AND** in both modes the Alerts row says `critical: Host db-07 is unreachable; source icinga-fra`. The cell says `Source icinga-fra` when short and `Source icinga-fra, ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7` when full. The tooltip is silent
- **AND** selecting the UUID alone copies it unchanged. The source link still opens the generator. Related numbers keep their labels and targets. Two names differing only in character 64 remain distinguishable even at 200% on a phone

#### Scenario: SN10 Match and update names without reviving an alert
- **WHEN** the reader filters loaded Alerts by a mixed-case name fragment, full UUID or ending and the next accepted snapshot changes only a name at equal version
- **THEN** the hint stays `Filter by summary, source or severity`. The UUID or `4e5c91d7` finds `icinga-fra` even when the ID is hidden. After a rename to `icinga-west`, `icinga-FRA` gives `No alerts match` if no other field matches. Summary and severity still match. No server query runs for a filter edit
- **AND** removing the name restores the grey ID. A rename adds no tint or announcement. Once the list is scrolled, it keeps the first visible surviving row at its offset even if names wrap differently. A list at the top stays at the top
- **AND** an older version, an equal tombstone or a reply from a refused generation cannot revive an alert or restore a name. A changed access stamp clears names with the rows, including hidden tabs, panels, semantics and held changes

### Requirement: Distinguish incidents that have the same rule and shared values

The console SHALL explain the grouping scope of an expanded incident using its existing `namespace` field. It SHALL distinguish folded rows only when the displayed rule and shared-value text match but their namespaces differ, and SHALL exclude split-off incidents from that comparison and its labels. A source name qualifies its UUID without changing the comparison or correlation.

#### Scenario: UI37 look-alike labels follow the displayed rows
- **WHEN** displayed incidents in either section that were not split off share a rule ID and formatted shared values but have distinct namespaces, including a null namespace
- **THEN** each shows its own `source icinga-fra`, `source <ID>` for an unnamed source, `namespace fra-shared` or `any source` in normal text color. A split-off incident does not join any set and never shows a label
- **AND** if a new row, removal or move is held, the labels change only when the corresponding row change is shown, keeping the first visible row and its offset, including a member below a pinned incident
- **AND** above 1,000 list px a source name, short ID or `any source` follows the values after a comma only if the label fits and the values retain at least 80 px or their full width, whichever is less. Otherwise the label gets its own line at the column's full width without the comma
- **AND** in the one-line layout the rule ID keeps the width it has without a label. A full ID or shared namespace always has its own line. Moving a label does not change the accessible row name
- **AND** at 1,000 px or below each label wraps on its own line, never clipped, and the row's accessible name appends the same distinction after the values

#### Scenario: UI38 the explanation names the opening scope and limits ordinary admission
- **WHEN** the reader expands an incident with a source ID, configured namespace name, or null opening namespace
- **THEN** for several alerts the first explanation ends `…, and come from source icinga-fra.` and for one `…, and by its source icinga-fra.` Apply SN11 in full mode and at 1,000 list px or below. Substitute the displayed ID for an unnamed source. Shared scopes keep `, and come from sources in namespace <name>.` or `, and by the namespace of its source, <name>.`
- **AND** a null namespace adds no source or namespace phrase
- **AND** when `splitFrom` is set, the first sentence instead reads “This incident keeps the grouping of incident <number>: rule <rule>, <values>” followed for a non-null scope by `, source icinga-fra`, the corresponding full or unnamed form, or `, namespace <name>`. The number is plain text. Status, member count and incoming merges do not change this sentence. A masked origin keeps the neutral wording of TR21
- **AND** for an incident that was not split off and has several members, a loaded incoming merge adds “, except those merged in,” after “put these alerts together”; it does so even if the merged incident never reached its threshold
- **AND** one member, an outgoing merge or unknown Related facts keep the ordinary wording; a Related update preserves the first visible row and its offset, including a member below a pinned incident
- **AND** only the ordinary open admission sentences, with or without an unreached age limit, add “from this source” or “from sources in this namespace”, keeping the existing observed-time cutoff when there is one

#### Scenario: UI39 namespace IDs share the source collision rules
- **WHEN** an accepted incident snapshot or feed carries a lowercase 8-4-4-4-12 hexadecimal source ID as its namespace
- **THEN** the folded label at any width keeps the name alone after `source` or, without a name, the last eight characters unless colliding. Hover reveals the full ID for a name or abbreviation. The toggle never changes the folded label. Only an abbreviated unnamed ID speaks `source ending 11111111`
- **AND** expanded prose follows the Source toggle above 1,000 list px and shows the full ID at or below 1,000. Without a name the spoken ending is `source ending 11111111.` when short or `source 11111111-1111-4111-8111-111111111111.` when full
- **AND** a full ID in the explanation wraps only at hyphens, copying the ID or the whole sentence returns the displayed text without added characters or line breaks, and a screen reader receives the explanation as one sentence
- **AND** a matching suffix from another ID on either list or an incident namespace forces only unnamed sources to show full IDs, including in folded rows. A named source stays named in short mode
- **AND** access denial clears the remembered IDs, and a late reply from the denied generation does not restore them

#### Scenario: SN11 A named opening source is still a scope
- **WHEN** a named source ID occurs in a folded distinction or expanded explanation, including a split, a hidden origin, a merge or a single member
- **THEN** the folded label always says `source icinga-fra`, never the ID, even after Show full. Speech includes `…, rack = fra2-r14, source icinga-fra. …` and hover gives `icinga-fra, ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7` without a second announcement
- **AND** the opening sentence uses UI38, ending `…, source icinga-fra.` for a split or linked elsewhere neutral explanation. Show full and narrow views end each form with `… source icinga-fra (ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7).` A 64-character name wraps without clipping
- **AND** read the sentence once, ending `source icinga-fra.` when short or `source icinga-fra, ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7.` when full. A merged member keeps its own source, not the opening source
- **AND** no source appears on an otherwise unlabelled folded row. Names do not replace a shared namespace or any source, change the admission sentence or disclose a hidden origin
- **AND** an accepted same-version window or member refresh updates its labels in place without reordering, tint, announcement or loss of the reading anchor. Offline and frozen rows, and rows waiting behind Show changes, keep their last read names. Rows on screen update in place.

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

### Requirement: Claim the first admin in the console

The installer SHALL enter the latest server-log token and an email at `/first-admin`, then confirm with the emailed code for that token and address. The page SHALL NOT claim setup is open, a message was sent or a token is still valid. It SHALL open Incidents as the confirmed admin on success. No setup lookup or separate registration is available.

#### Scenario: CS7 Create the admin
- **WHEN** the installer requests a code, goes back, corrects the address, requests again and enters the new code
- **THEN** going back retains the token and editable address, the claim uses the latest submitted address and token, and Incidents shows that email and the admin role

#### Scenario: CS8 Setup refused or unfinished
- **WHEN** the token is empty, the server rejects the token or address on request, or an acknowledged first-admin request produces no mail
- **THEN** an empty token stays local, a rejected request identifies the token or email field as appropriate, and no mail leaves the installer able to ask again without claiming success
- **AND** a refusal during code entry uses the common code error even after restart or another successful claim

### Requirement: Confirm the browser session

The console SHALL show only the email and current role returned for this browser by the server, never a display name or a locally assumed role. It SHALL restore that identity on reload with a valid cookie. Calls and live subscriptions SHALL use browser cookie mode. No usable session secret SHALL reach page script, responses visible to it, or app storage. The console SHALL keep codes and installer tokens out of URLs, logs and persistent storage.

#### Scenario: CS9 Restore the current person
- **WHEN** a signed-in reader reloads either list after a role change
- **THEN** the current server email and role appear, including "operator" for the incident operator, without another code, and both lists still receive changes

#### Scenario: CS10 Missing or rejected proof
- **WHEN** the browser refuses a new cookie, loses it, or reloads with an expired or revoked session and old sign-in metadata
- **THEN** no unconfirmed identity or successful entry appears and neither list connects without confirmation
- **AND** a fresh sign-in can establish a new session

#### Scenario: CS11 Interrupted or overlapping submissions
- **WHEN** someone submits twice before a reply, leaves a form, loses the reply or cannot confirm the new session
- **THEN** only one submission runs at a time, leaving clears the form, and an obsolete reply cannot redirect the reader or restore old personal data
- **AND** an unanswered call on the current form gives recovery instructions without replaying it, assuming a failed claim or displaying a different person's identity as success

#### Scenario: CS12 Cookie and live connection
- **WHEN** the installer and an invited reader use the built console at `http://127.0.0.1:18082` in Chromium, Firefox and WebKit, reload, lose the live connection and reconnect
- **THEN** credentialed calls and live opens use cookie mode against `127.0.0.1:18080` and a real update reaches the list after reconnect
- **AND** the host-only cookie is HttpOnly, SameSite=Lax, Path=/ with a seven-day maximum age, and no usable session secret appears in the response body, script, app storage or stream messages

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

### Requirement: Required console entry

The console SHALL serve `/sign-in` and `/first-admin` directly without requiring a session. The approved `console.html?#/signin` and `console.html?person=jonas#/first-admin` drawings dated 2026-12-22 bind the layout, placement, spacing, sizes, colors, type, icons, marks, controls and wording except for owner-approved corrections. Exclude the mockup bar and explanatory annotations. Both lists SHALL wait for a confirmed person.

#### Scenario: CS1 Direct entry without a session
- **WHEN** a local reader opens and reloads each page, follows "Sign in" from first admin, or opens `/`, `/alerts` and `/incidents` without a session
- **THEN** the two forms open outside the list shell, the link opens `/sign-in`, and the three list paths show sign-in without opening a list or live subscription

#### Scenario: CS2 Forms fit and errors are accessible
- **WHEN** someone uses either step of either form with the keyboard or touch, in light or dark, at desktop or phone width, including enlarged text and an invalid field
- **THEN** the controls and messages remain reachable without clipping or horizontal page scroll, labels and errors are available to assistive technology, and focus moves to the new step or offending field
- **AND** email and code fields offer their respective autofill hints, and the installer token has no autofill or spellcheck

#### Scenario: CS3 Compare every state
- **WHEN** the owner compares each built screen and state, including errors, with its planned counterpart at the same size and with comparable data
- **THEN** the two match apart from font rasterization and differences the owner accepts individually, and the owner can distinguish newly drawn states from the original references

#### Scenario: CS15 Check before connecting
- **WHEN** a reader opens a list with old metadata and a pending, failed or refused identity check
- **THEN** neither list sends a request or flashes Offline, and no personal data appears
- **AND** an unanswered check offers recovery without claiming sign-out, a missing session shows sign-in, and a valid check opens the requested list

### Requirement: Show who acted in incident rows and details

The console SHALL show the person's current email wherever the incident already names that actor. It SHALL use only the corresponding removal flag to add `Person removed` beneath the row address and ` (since removed from Correlia)` immediately after the full address in the accessible name, expanded Acknowledged by and Status. It SHALL preserve incident links, times and counts.

#### Scenario: AE8 A long address owns an incident
- **WHEN** a reader sees long addresses on desktop or phone
- **THEN** the row keeps its one-line end ellipsis at normal scale even when two addresses look alike, and enlarged text wraps
- **AND** a removed owner's second line can wrap and stays visible, with the existing person icon aligned to the address where present
- **AND** opening the row reveals the full address, for example `marta.kowalska@example.test at 14:21:08` or `piotr.lindqvist@example.test (since removed from Correlia) at 12:47:30`
- **AND** the row name uses the full address once, never the cut text or second line: `Incident 1047, Open. Severity critical. 4 of 4 firing. Rule service-latency, service = checkout-api, env = prod. Acknowledged by marta.kowalska@example.test. Opened 14:19, last change 14:30.`
- **AND** for a removed owner the corresponding phrase is `Acknowledged by piotr.lindqvist@example.test (since removed from Correlia).`

#### Scenario: AE9 The incident ended by hand
- **WHEN** the reader expands a manual close and the source of a merge
- **THEN** Status identifies the closer or merger independently of ownership, as in `Closed by marta.kowalska@example.test at 13:26:04. 2 alerts were still firing. They stay here, and new alerts do not join it.`
- **AND** examples after removal are `Closed by piotr.lindqvist@example.test (since removed from Correlia) at 10:48:57. No alert was firing.` and `Merged into incident 1038 by piotr.lindqvist@example.test (since removed from Correlia) at 13:44:19. The 2 alerts that were firing moved there.`

#### Scenario: AE10 A split changes state
- **WHEN** a reader expands an open split child and then sees it end
- **THEN** open Status names the splitter and origin, for example `Open. Split off from incident 1038 by piotr.lindqvist@example.test (since removed from Correlia) at 14:24:50. New alerts do not join it automatically.`
- **AND** the ended explanation takes precedence and Related does not acquire an actor

#### Scenario: AE11 The owner changes while reading
- **WHEN** another operator takes over and is then removed while an incident remains expanded
- **THEN** the row, accessible name and details follow the new owner and then indicate removal on the next successful current read, even at the same incident version with no new activity
- **AND** the incident stays in place in the list order and the panel stays open

#### Scenario: AE12 Not every reference is an email
- **WHEN** an incident shows a former machine, an unmatched ID or no recorded actor
- **THEN** machine names and unmatched IDs stay readable without a removal notice
- **AND** `Not acknowledged`, `Nobody yet`, `Nobody` and `Closed by hand at …` stay as they are, with no invented actor

#### Scenario: AE13 The reader compares the screens
- **WHEN** the owner compares the changed states with the approved drawings at matching desktop and phone sizes in light and dark themes
- **THEN** layout, placement, spacing, sizes, colors, type, icons, marks, elements and wording match except for font rasterization and differences the owner accepts individually

### Requirement: Correct a rejected sign-in field without clicking
After an error on either sign-in form the console SHALL leave the field named by the error focused, editable and ready for the next keystroke.

#### Scenario: Correct a local error
- **WHEN** a click or Enter submits a malformed address, a code other than six digits, or a blank or overlong setup token
- **THEN** the form sends no request, retains the entered values and associates the error with the offending field
- **AND** after the form settles, typing without clicking edits only that field, even on a repeated mistake or when the next error names another field

#### Scenario: Correct a refused code
- **WHEN** the server refuses a six-digit code on either page, immediately or after a wait
- **THEN** the same refusal message appears and typing without clicking edits only Code once the form settles

### Requirement: Inline incident references follow the sentence
The console SHALL size incident links and the opening grouping source ID like the text around them at every supported text size.

#### Scenario: Read expanded incident details
- **WHEN** a reader uses normal or enlarged text in Status, Related, To, Moved to, Also in or the grouping explanation
- **THEN** linked references and short or full inline source IDs match their sentence, including compact departure lines
- **AND** links still open the same incident, a single phone link still responds across its line, and separate links remain individually operable

### Requirement: Identify the console without a development warning

The console SHALL omit the "Development only" label and describe Correlia in one sentence in the page and web app manifest.

#### Scenario: BK3 Open a signed-in list

- **WHEN** a signed-in person opens the console at desktop or phone width, including enlarged text
- **THEN** the console shows Correlia and the connection state without a development warning or space reserved for one, and the account and Sign out are reachable, through the menu on narrow windows

#### Scenario: BK4 Read the packaged descriptions

- **WHEN** a browser loads the packaged page and its web app manifest
- **THEN** both descriptions say "Correlia collects monitoring alerts and groups related alerts into incidents."

### Requirement: Show only accessible snapshot and detail facts

The console SHALL apply its list, explanation and navigation rules to the returned scope. Where a peer is inaccessible this requirement overrides naming it in any status, grouping, departure or relationship text. Show exactly one plain line "linked elsewhere" in the expansion for any number of hidden explicit links. Never offer an action, accessible name or hint that identifies the peer.

#### Scenario: TR21 Only hidden links
- **WHEN** one or several links are inaccessible and none readable
- **THEN** Related ends with exactly one plain `linked elsewhere` in the expansion and its accessible reading, with no icon, tooltip, focus target, number, action, direction, timestamp or count for those links
- **AND** with no readable origin or incoming merge the example reads `This incident has this grouping: rule rack-power, labels.rack = fra2-r14.` with the existing split endings `, namespace …` or `, source …` before the full stop when applicable

#### Scenario: TR22 Mixed and replaced links
- **WHEN** links include readable listed, off-window and below-threshold incidents, and refresh adds then removes the last hidden link
- **THEN** normal navigation and unlisted explanations remain, `linked elsewhere` appears after every readable Related line then disappears without a new announcement or focus change, and an omitted relation update changes neither links nor line
- **AND** a readable incoming merge retains `except those merged in` where applicable. A hidden co-membership alone adds no line. `Also in 1036, 1042` becomes `Also in 1042` when 1036 is hidden, and disappears when neither is readable

#### Scenario: TR23 Neutral history
- **WHEN** a merge destination, split origin, successor or departure destination is withheld
- **THEN** a hidden merge target gives `Closed` with the closed icon and the same accessible status. Ignore the supplied closer and removal flag. Say `Closed at 14:20:33.`, on another day `Closed on 23 Dec at 14:20:33.`, or without a time `Closed.`
- **AND** an open split with a hidden origin says `Open` with the open icon and `Open. New alerts do not join it automatically.` No origin, splitter or split time appears. Use the neutral grouping from TR21 even with a readable incoming merge. Open and ended splits with a masked origin neither trigger a namespace distinction on another row nor show one themselves
- **AND** a hidden move shows `Left` once with no icon, destination or time. The Left cell is empty. With no time or destination, even for old history, there is no second label on phones and no empty text line at widths 700 through 1,000
- **AND** a manual close with hidden successor keeps `Closed by hand` and `Closed by marta.kowalska@example.test at 13:26:04. 2 alerts were still firing. They stay here, and new alerts do not join it.` With hidden split origin and zero firing it keeps `Closed by hand` and `Closed by marta.kowalska@example.test at 12:31:45. No alert was firing.`
- **AND** the resolved example keeps `Resolved` and `Resolved at 14:22:41, when its last alert cleared. It does not reopen.` The capped example keeps `Open` and `Open. It reached the age limit in its rule, so new alerts no longer join it automatically.` No hidden successor appears in text, tooltips or semantics

#### Scenario: TR24 Page ownership
- **WHEN** a first page or rebase supplies link state, a continuation omits it, and an obsolete refresh arrives after collapse
- **THEN** the continuation preserves the accepted state and the late result cannot restore a line in a newer panel

### Requirement: Replace both lists when rights change

The console SHALL check each connected list every ten seconds, even off tab and without a wake-up. Compare rights before applying a reply. A change SHALL override retention, frozen expansions, busy reading, cursor recovery and normal ordering rules. Discard both views and obtain fresh snapshots without replay. With a working connection and responsive reads the console SHALL reflect changed rights within a minute. A session failure or policy refusal still clears both lists.

#### Scenario: LV10 Old cursors cannot hide a grant
- **WHEN** a person joins a team whose activity precedes both cursors, or changes installation or team role with no new activity, and either list reports new rights
- **THEN** discard that reply and both cursors, take both snapshots and refresh the signed-in role alongside them. Newly readable rows appear up to the normal limits without a sign-in, wake-up or history replay, including on the other tab

#### Scenario: LV11 No frozen exception
- **WHEN** a person loses membership while reading a focused open incident, with a frozen expansion, a collapsed failed panel, selected text, alerts and changes waiting for Show changes
- **THEN** the next changed stamp clears both lists, badges, counts, held rows, selections, old source collisions and every panel before loading. No hidden row remains in text, semantics, focus or queued announcements. The person stays signed in on the same tab
- **AND** even a still-readable expansion closes. When rights do not change, ordinary window eviction still freezes an open row

#### Scenario: LV12 Late replies, refusals and a lost identity check
- **WHEN** a snapshot, feed, member continuation, refresh, reconnect check or retry from an earlier view finishes after replacement, including a second simultaneous mismatch
- **THEN** no old result, error, wake-up or timer can change the new view or start another reset. A refusal in the current view clears both tabs under the session and local access rules
- **AND** A lost identity check after a reset leaves the new lists running. They start empty without an identity check page or a manual reload. The header keeps the last confirmed role until the next successful check. A different confirmed person replaces the pair again
#### Scenario: LV13 Reconnect after a change
- **WHEN** transport fails for longer than a minute and a membership or the whole session ends before recovery
- **THEN** offline rows stay marked possibly out of date until a definite answer. Recheck a broken stream before reopening. A changed stamp on recovery replaces both views before showing Live, and a refused session returns to sign-in
- **AND** with unchanged rights Alerts resumes its cursor unless a snapshot is due or the cursor is rejected. Incidents takes its usual snapshot and refreshes open panels

### Requirement: Recheck the firing set without an alert event

The console SHALL replace even a complete connected Alerts list every third ten-second safety tick. Keep earlier refills of partial lists. A feed reply or a busy reader SHALL NOT postpone a due replacement. With responsive reads, update the displayed set within a minute even without a new stamp or a wake-up.

#### Scenario: LV14 Silent gains and losses
- **WHEN** a registered key takes an alert away, a threshold crossing changes the qualifying teams without an alert version step, or a label update changes visibility without a visible alert effect
- **THEN** a timed snapshot removes lost rows and adds newly readable rows with accurate order, filter results, omitted count and cursor, even for an empty or complete list. A partial list still refills on the next ten-second pull
- **AND** a long feed drain or a wake-up during replacement cannot let an older page restore a removed alert. After one failed replacement the next working tick still takes a snapshot within the minute

### Requirement: Navigate in the signed-in frame

The console SHALL use the binding frame in design.md for both live lists. Show only real counts, confirmed identity and working destinations. Keep the public sign-in and first-admin forms outside the frame. Never display the mockup controls.

#### Scenario: FR1 A reader switches lists
- **WHEN** a signed-in reader opens either list at 1440 px and selects the other
- **THEN** Main contains only Watch with Incidents before Alerts. Only the current link is selected. Correlia opens Incidents. The page title is a level-one heading and blank-state titles are level two. The connection describes the active list
- **AND** the bottom shows the confirmed email, installation role and Sign out, not an assumed display name, shift or team list

#### Scenario: FR2 Lists load independently
- **WHEN** one first read succeeds while the other waits or fails, then both succeed and the connection drops
- **THEN** only the successful list shows a count until both have loaded. Each link includes its last known count and unit while offline. No missing count is presented as zero

#### Scenario: FR3 Open and dismiss the phone menu
- **WHEN** a reader at 390 px opens navigation on Incidents, dismisses it, selects Alerts on the next visit, reopens the menu and uses browser Back
- **THEN** the button reports its state. Focus moves to the current entry and cannot reach covered content. Escape or Close navigation returns focus to the button without changing the route. Selection changes the list exactly once. Back changes the page to Incidents and closes the menu. Forward restores Alerts with the menu closed

#### Scenario: FR4 The reader loses access in the menu
- **WHEN** sign-out starts, the session ends or the grants change with the menu open and an old response pending
- **THEN** the menu closes. No old count, focus target, row or queued announcement survives replacement. A role change reloads both views on the same route. A session loss hides the identity and shows sign-in. A lost sign-out reply keeps the existing warning and never triggers another sign-out

#### Scenario: FR5 The window changes size
- **WHEN** the menu is open at 900 effective px and the window crosses 901 and returns while the reader has a long email and a selected list
- **THEN** one copy of Main remains reachable. The fixed navigation replaces the menu above 900. On return the menu is closed. The selected route, loaded member pages and reading position survive. The account and Sign out remain reachable on a short screen

#### Scenario: FR6 A manually closed incident still has firing alerts
- **WHEN** two of six members are firing after a manual close and both later clear
- **THEN** the row says "2 of 6 firing" and then "6 alerts". Only ended rows with no firing members use a total alone. Speech gives the full count in both cases, including "0 of 6 firing"
- **AND** every unowned row shows "Not acknowledged" in full, emphasized when open and muted when ended
- **AND** the current severity follows the remaining firing members. The expanded status retains the verified actor, time and two firing at close even after both clear

### Requirement: Read the frame in English

The console SHALL use Flutter generated English messages for the new frame, including semantics and count forms. Keep server content literal. No language selector or network translation service is required.

#### Scenario: FR8 Counts and labels
- **WHEN** a reader receives zero, one and several open incidents and firing alerts
- **THEN** the navigation and accessible names distinguish open incidents from firing alerts with English count forms and the exact totals

#### Scenario: FR9 Another browser language
- **WHEN** a reader opens either list with an unsupported browser locale and an email containing a plus sign
- **THEN** labels, menu actions and announcements remain English, the address remains intact and no translation request leaves the console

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
- **AND** the disclosure names choices and counts restrictions behind it, not visible search text or order. It stays open after a choice. Crossing the fold closes a menu and focuses its matching button or the closed disclosure. Clear returns focus to Status or the closed Filters button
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

### Requirement: Spread live reads

On the first wake-up for a connected, valid incident view, Incidents SHALL choose a random wait from zero through 1,000 ms. Later signals SHALL share that deadline. Expiry requests one serialized read of the current view. User choices, recovery and scheduled checks SHALL NOT wait for a wake timer. Alerts SHALL keep reading immediately on wake-up. A stopped view SHALL start no more reads.

#### Scenario: SR1 Signals keep coming
- **WHEN** Incidents receives a burst and then a steady stream, including during a read
- **THEN** at both zero and 1,000 ms the first deadline stands. If it expires during a read, one follow-up uses the returned position. If the read finishes first, the deadline still requests one read. No calls overlap

#### Scenario: SR2 Earlier work wins
- **WHEN** sign-in starts Incidents, Try now requests a read or a ten-second check falls inside an incident wake wait
- **THEN** the incident read is due immediately, consumes any wake wait and leaves the safety schedule unchanged

#### Scenario: SR3 A view ends or loses contact
- **WHEN** sign-out, denial, a changed access stamp, disposal or disconnection interrupts a pending incident wake or retry
- **THEN** cancelled work and obsolete replies cannot restart the view. New authorized lists start immediately. Recovery adds no delay to the normal identity check or read
- **AND** if the Alerts stream breaks after a wake queued a follow-up, the old Alerts reply starts no read while offline

#### Scenario: SR4 Another choice
- **WHEN** an incident filter or sort changes during a wake or busy wait, goes invalid or changes again offline
- **THEN** cancel old incident work, leave Alerts alone and request only the latest valid snapshot as soon as connected and checked, behind any running call

#### Scenario: SR5 Busy is not a new wake
- **WHEN** an incident list, member or refresh read returns busy and more signals or safety checks arrive
- **THEN** retain the view and queued work. Retry once after a fresh draw from the same range. Signals add at most one due list read and cannot cancel, postpone or duplicate the retry

### Requirement: Submit a search or range without sending drafts

The console SHALL keep Search visible and apply text on Search or Enter. Apply both opening bounds together on Apply or Enter in either field. While Search has focus show and speak the warning about browser history and shared links before typing. Menus commit immediately against applied criteria. Keep drafts visibly distinct from active choices. Clear filters removes restrictions and drafts, keeping order. Never run a partial query.

#### Scenario: SG12 Draft, submit and clear
- **WHEN** a reader types db over disk, changes severity, submits text, applies two dates, clears the search alone and then clears filters
- **THEN** typing makes no request or history step. Mark the relevant submit button. Where a status line exists, prefix it with what is pending and what still applies. Keep Show changes usable. Announce the transition once, even offline. On first-read Error only the solid button marks the draft. The menu uses disk and preserves the marked draft. Search applies db without unsubmitted times. Apply uses the committed text. Clear search (x) immediately removes applied and draft text only. Deleting the letters by hand still needs submission. Remove times immediately clears both bounds only. Clear filters also discards drafts and retains order
- **AND** typing text or times neither starts nor cancels a wake or busy wait. Applying changed text or times cancels either wait and requests the latest snapshot at once under SR4, behind any running call and only once connected and checked
- **AND** each real change closes panels, starts at the top and follows IQ15 once. A no-op submit normalizes the draft only. Back, Forward and leaving Incidents discard unsent edits and restore only committed values. A live answer never rewrites an edit

#### Scenario: SG13 Local time and correction
- **WHEN** a reader in Europe/Berlin types 14:05 on 30 December 2026, enters a skipped or repeated local time, or pastes an absolute instant
- **THEN** a time alone means today. Show the date on blur, the offset beside each field and the applied range on its button. From includes 13:05Z. Before excludes its instant. Empty fields leave that side unbounded. Preserve untouched instants and up to nine fractional digits
- **AND** reject local 2026-03-29 02:30 with the skipped interval. Give dates for gap boundaries across midnight. With no offset transition use the ordinary date error. Pasted 2026-03-29T02:30:00+01:00 becomes 03:30. Accept a valid foreign offset even in December. For local 2026-10-25 02:30 in either field require a choice of first (00:30Z) or second (01:30Z). Never guess
- **AND** invalid text, an impossible date, malformed offset, excess precision, missing choice or equal or reversed range leaves the prior address and view untouched. Reveal and focus the first bad field. Give the error and correction visually and in speech. For a bad range say "Before must be later than From." Allow keyboard correction

#### Scenario: SG14 A broken time link
- **WHEN** a signed-out reader opens a structurally valid link with an invalid time or range on a phone and signs in
- **THEN** keep the address and other criteria. Show "This link has a wrong opening time" and the correction instructions. Open Filters and the time fields, focus the first error and disable unrelated choices. Keep correction, Apply, Clear filters and Show all incidents available. A closed disclosure says "Correct the opening time". Use the Alerts connection with no incident answer, count or read until correction or explicit reset
- **AND** Back returns to the error once. Structural errors take priority under IQ6.

### Requirement: Explain search results at every width

The console SHALL place Search and the opening-time button on one new line above the existing choices in direct mode. In folded mode keep Search outside Filters and open the time fields inside it. Explain a summary-only hit without loading member pages. Preserve the existing busy, connection, selection, focus and access rules when a match changes.

#### Scenario: SG15 Operate the controls
- **WHEN** a reader uses keyboard, touch and speech at the IQ13 widths and 680 px in both themes and scales
- **THEN** the disclosure counts status, severity, one range and each chosen name, never order, group or the visible text. Open only, Error and above, full, a range and Newest first give "Filters, 3 set". Name the applied choices behind it. The time box opens under its button in direct mode. Provide the full applied range even when the button must shorten
- **AND** keep editing keys local. Tab reaches each action and then one list stop. Escape closes the innermost box without discarding drafts and returns focus. Preserve focus and reading order across folds. Speak each field with its help or error and each repeated-time choice under its question

#### Scenario: SG16 Reasons and changing matches
- **WHEN** an incident matches only a current or departed summary, then a summary changes at equal incident version during selection or expansion
- **THEN** show and speak "Found in a current alert" or "Found in a past alert" under the rule even before expansion. A direct hit has no such line. Refresh reasons and totals now. Preserve held positions, anchors, frozen expansions, re-entry and collapse under IQ16. Keep IQ12 empty and partial answers, including both omission counts

#### Scenario: SG18 Busy, offline and lost access
- **WHEN** a search gets busy, loses transport, changes offline and recovers during an identity check, then loses a grant or signs out with a late reply pending
- **THEN** busy keeps loading or the same stale result and retries under UI33 and SR5, not Error. A timeout or current typed validation rejection uses UI28. A rejected first read shows Error without another query's rows. Try now and the ordinary automatic retry use the same criteria. Preserve IQ15 phases and badge. Offline shows the last success only for unchanged criteria. An offline choice changes the address but cannot start a read before identity succeeds. Resume only the latest query under IQ17
- **AND** a changed stamp discards both lists, reasons, drafts, selections and announcements before replacement. Reapply the same address for current rights. Refusal clears both until Try again. Sign-out on Incidents shows the form at that address without results. Returning from Alerts cannot restore another session's hidden address. A stale response changes nothing

### Requirement: Choose grouping without applying drafts

The console SHALL follow the approved grouping drawing in both themes through 200% text. Put Group beside opening time above Order in direct mode and after Order inside Filters otherwise. Apply changes immediately against committed criteria. Grouping and order are not restrictions. Clear filters keeps both. Ended only hides both choices and retains their values.

#### Scenario: SG12-G Choose and clear
- **WHEN** a reader types db over full, edits a time, chooses By team, then clears filters with Newest first selected
- **THEN** the choice uses full and the prior applied range, preserves both drafts and follows IQ15 once, closing panels and starting at the top. Reselecting adds no read or history. Blur does not change a pasted instant. Clear removes drafts and restrictions and leaves `/incidents?sort=new&group=team`. Grouping alone keeps both applicable below-threshold lines
- **AND** Ended only shows the fixed ended order, no Group or open order choice. Returning to all restores both choices. A wrong time link disables Group until correction or reset
- **AND** Clear leaves Filters open and moves focus to Status. If Filters is closed, focus goes to Filters. With only full and By team at default order, open Filters says "Keeps the group" before Clear and shows no Clear button or note afterwards

#### Scenario: SG15-G Reach the menu across folds
- **WHEN** a reader uses keyboard, touch and speech at 1440, 1400, 1217, 901, 760, 680, 390 and 320 px at normal and double text in both themes
- **THEN** from 680 effective list pixels keep the two existing direct lines and show name choices directly as well. Below that keep Search visible and fold the rest. Open only, Error and above, full, a range, By team and Newest first give "Filters, 3 set". Name the group and order without counting either. Keep the drawn Clear note. Nothing clips or scrolls sideways
- **AND** offer Not grouped, By team, By rule and By owner in order. Speak the value, selection, expanded state and both sentences of the note. Follow IQ13 for opening, movement, commit, Escape, Tab, focus across folds and Clear. A choice leaves the disclosure open. Enter and Space on a row still toggle its details

### Requirement: Explain the group and the omissions

The console SHALL qualify the Open heading with the order within each group. Give each painted open group a static heading and speak the group before each row, with any search reason last. Show and speak counts only for membership that agrees with the current returned window. Use the latest returned identities for coverage, never held positions. No heading is a row or a link target.

#### Scenario: SG16-G Names and counts
- **WHEN** two visible teams named Storage have keys storage and net, a real team is named No team, or the viewer groups by rule or owner
- **THEN** distinguish the namesakes and the real No team by visible key in the heading and spoken key there and on each affected row. Otherwise omit keys. Wrap long names. Distinguish missing assignments, retain Person removed and read the complete heading with the count and kind. Tab, arrows, Home and End skip headings
- **AND** for the base four opens, By rule gives disk-pressure 2, packet-loss 1 and heartbeat 1. By owner gives alex@example.test 2 and Not acknowledged 2. A section with no open rows gets no invented group

#### Scenario: SG16-L Partial and absent groups
- **WHEN** the two SG6 windows arrive
- **THEN** show and speak 500 of 515 with three open and twelve ended missing at the established notice and footer positions. Network says "2 of 4 shown" then "2 of 5 shown". Append "At least one group is missing." at both ends only in the first case, where 498 plus four is less than 503
- **AND** sum each represented full count once. Ended omissions alone never trigger that sentence. Preserve the final omission line when a connection or waiting notice replaces the top one
- **AND** one team with 501 matching opens says "500 of 501 shown" without a missing-group sentence. When 3499 drops to warning and 3500 takes place 500 in the first SG6 case, hide Network's count until the swap, even though its shown size stays two

### Requirement: Hold grouped positions until the reader is ready

The console SHALL refresh facts and section totals now but defer structural changes under IQ16. Count each changed section or group once even at the same index. Preserve focus and reading position across group movement. Losing access overrides retention. Live changes never rewrite the address.

#### Scenario: SG17 Groups change while reading
- **WHEN** 1041 loses its full hit and 1039 gains one, or 1039 gains owner marta@example.test without changing position, while the reader is busy
- **THEN** the first case holds one arrival and one exit. The second shows the owner now under the old placement and counts one move. Omit counts and their speech only where painted membership differs. A rename alone updates the heading, not placement. Show changes or idle applies just the latest order with surviving anchor, focus and details, even when whole blocks change rank
- **AND** with the only match 1042 expanded under Storage for `%_`, losing the hit freezes it under a count-free heading with its last read time and zero open matches. It is not a departure or live target. Collapse removes the empty heading. Re-entry refreshes details. Never split another group around a frozen row
- **AND** a row that waits to leave shows and speaks no match reason, unless its details are open. Under full, if expanded 1042 loses its hit while 1040 stays, keep 1042's frozen details and reason. Show Open 2. Announce the freeze, then "1 incident would move." The retained order changes from 1040, 1041 to 1041, 1040. Do not count 1042 as leaving. Show changes places Network 1 first, then Storage without a count, with 1042 above 1040. Collapse leaves Storage 1

#### Scenario: SG18-G Recovery and replacement
- **WHEN** a grouped reader disconnects, changes choices offline or leaves them alone, then reconnects, loses Storage or signs out with a late answer pending
- **THEN** unchanged choices retain stale headings and last success. An edit replaces the address and clears results under IQ15. Verify identity before the fresh snapshot of the latest criteria. Discard obsolete work before effects, including A to B to A
- **AND** a stamp change removes both views, old names, counts, drafts, selections, focus targets and queued speech before reloading the same address. Without Storage the base team view has only 1041, 1039 and 1037. Refusal clears both until Try again. Sign-out or expiry leaves the form at the current address without identity or results. History cannot restore data without confirmation

### Requirement: Choose one exact name at a time

The console SHALL offer Team, Owner, Rule and Source as drawn in E1. Place them after Severity at 1,136 effective list pixels and above, on their own line from 680 to below 1,136 and inside Filters below 680. Keep Search outside. Follow typing under P2 without submitting a form. Apply only an explicit selection. Keep the menu text separate from the incident search, opening drafts and address.

#### Scenario: NF15 Type and choose
- **WHEN** Sam opens Team, types St, selects Storage, then reselects it
- **THEN** keep Any and the fixed choices available. Offer My teams and No team apart from actual teams and Acknowledged by me and Not acknowledged apart from people. Put No team third after Any team and My teams, with no extra words. A real No team in any capitalization shows its key in the menu, on the button and in the phone summary. Show Network with net and Storage without the redundant storage key. Show a source ID only in place of a missing name. Rows, not menus, mark removed people
- **AND** keep matching suggestions visible while looking for more. Pin an absent selection once below the fixed choices. Choosing closes the menu, follows IQ15 once and keeps Filters open. Reselection only closes the menu. No link warning appears in these menus

#### Scenario: NF16 Read and operate every state
- **WHEN** the reader uses pointer, touch, keyboard and speech at the SG15-G widths, including short windows and 200 percent text
- **THEN** Enter, Space or Down opens the named dialog. Focus the field in direct mode and the chosen option in Filters. Down from the field reaches the first match or, when empty, the first option. Enter in the field moves to the first match and a second Enter chooses it. Up from the first line returns to the field. Arrows, Home and End move among options. Tab traverses the field, Try again if present, options and next control. Reverse Tab reverses this. Leaving closes the menu. Escape and selection return to the button. Crossing the fold closes the menu. Row keys stay local
- **AND** expose full values, visible keys, checked and expanded states, help, status and field errors. Only choices belong inside the list. Keep labels readable on opening without sideways scrolling. Direct buttons shorten the longest names to a common cap at most 320 px with dots and full tooltips. Folded values wrap
- **AND** in all four menus, if fewer than two lines of names would fit, keep the field at the top and scroll everything below it together within the window. Announce the first-50 hint immediately even at the bottom. Otherwise scroll only the names

#### Scenario: NF17 Count and clear
- **WHEN** Sam applies Open only, Error and above, full, 14:05 inclusive to 14:11 exclusive, By team, Newest first, Storage, Alex, disk-pressure and monitor-east
- **THEN** show only 1042, Storage 1, Found in a past alert, Filtered: 1 of 4 open, navigation 4 open and Filters, 7 set. Say "Open only, error and above, opened 14:05 to 14:11, Storage, alex@example.test, disk-pressure, monitor-east, by team, newest first". Shorten names over 24 characters in the closed summary only. Give full values in speech and expanded rows. Count No team once. Hide threshold lines. Use IQ12 and SG16-L when applicable
- **AND** preserve unfinished text and times on a choice. Any clears only its kind. Clear removes all restrictions and drafts, keeping `/incidents?sort=new&group=team` and SG12-G focus. Ended only retains names and hides Group and Order. A bad time link locks names until correction or reset

### Requirement: Keep lists and choices in the same session

The console SHALL isolate each menu visit and typed prefix. Apply only current answers under the active list rights. Never cache suggestions across visits. Reuse existing view replacement, refusal, offline and sign-out rules. Do not let a menu request advance the list, change history, interrupt live checks or apply a draft.

#### Scenario: NF18 Slow, empty or failed lookup
- **WHEN** a menu loads slowly, returns no names, receives busy, times out, is missing on an older server or rejects an overlong input
- **THEN** distinguish loading, narrowing, more than 50, no names, no matches, busy, offline, failure and local input error as drawn. For zz say `Nothing starts with "zz".` in all four menus. Keep fixed choices and the chosen name usable. Offer Try again for busy or failure. No silent retries. Before a link resolves show Chosen team, Chosen person, Chosen rule or Chosen source. Afterwards use Team not available, Person not available, Rule not available or Source not available for absent or hidden IDs alike. Never reflect an unverified identifier

#### Scenario: NF19 Ignore obsolete lookups
- **WHEN** the reader opens a menu and types A, B and A, then closes and reopens it, visits history, goes offline or changes the list while requests are outstanding
- **THEN** request the empty prefix once per online opening. Narrow a complete opening result locally when matching is equivalent. Otherwise request only the newest valid text after 300 ms without edits and after any outstanding request of this visit finishes. Never overlap within a visit or queue across visits. Local and remote capital matching agree. A new visit can start immediately
- **AND** stale success, error and stamp cannot paint, speak, focus, replace rights or change either list. A current different stamp or refusal takes priority over showing suggestions. Keep list wake, busy retry and safety work independent

#### Scenario: NF20 Read through a change
- **WHEN** Marta acknowledges expanded 1039 under Not acknowledged and By team, or the selected team changes name while a menu is open
- **THEN** keep the menu's existing options and focus until another request or dismissal. Refresh the applied label now. Keep the 1039 details frozen under No team without a group count until collapse or return. Count one of four open and two of two ended. Preserve IQ16 and SG17 for collapsed moves and Show changes. The address stays put

#### Scenario: NF21 Rights and recovery
- **WHEN** the browser goes offline, clears one name, reconnects, loses Storage while browsing choices, faces refusal or signs out with a late request pending
- **THEN** discard suggestions offline. Permit removal without lookup. Keep stale data only for the unchanged query. Resume the last address only after the identity check. Clear both lists, labels, selections, drafts, speech and menus on stamp change before reloading. A lost team and unknown key give the same unavailable choice and zero matches. Refusal leaves Try again without data
- **AND** keep the visible address through sign-out and confirmation. Drop any hidden return address across sessions on Alerts. History restores criteria, not menu state or another person's data

### Requirement: Apply personal views as complete incident choices

The console SHALL offer All incidents, Waiting for my teams and Acknowledged by me before the person's saved views. Identify the first exact match of applied choices in display order. A different choice replaces the whole query and its drafts immediately. Do not write view metadata to history or show numbers on views.

#### Scenario: PV13 Built-in queries
- **WHEN** an admin in one team chooses All incidents, Waiting for my teams and Acknowledged by me
- **THEN** use defaults, then open with actual membership and no owner, then open with the caller as owner. Reset other criteria including grouping and order. Write one ordinary address per change and no private name or view ID

#### Scenario: PV14 History and edits
- **WHEN** a reader switches views with a draft and an expanded row, goes Back and Forward, edits severity in a saved grouped query, then clears
- **THEN** the switch discards drafts, closes details and starts at the top. History restores criteria. Editing leaves the saved copy alone and clears its selection unless another view matches. Clear retains order and group. Reselecting an identical query adds no entry or read
- **AND** While the new list loads, or if its read fails, every view stays listed, selectable and removable

#### Scenario: PV15 Same criteria twice
- **WHEN** two names match a query, a built-in also matches, or the reader types without submitting
- **THEN** mark only the first matching choice, built-ins first. With no built-in match use the first matching saved name. Label later twins "Same choices as" with the first name. A draft does not affect the mark. An unmatched query says "No view". Never offer Save when a built-in matches

#### Scenario: PV16 Reach every action
- **WHEN** a keyboard, touch or screen reader user visits the approved V1 layouts with ten saved views and long names
- **THEN** the views stay outside Filters at every width. Put one button beside Incidents, before Save as view when offered and Search. Until the first answer show "Views" and "Loading your views." Keep every choice and its full accessible name reachable, including the last removal. Distinguish focus from selection without color alone. Speak state, errors and action targets. No clipped action or horizontal page scroll. Keep row shortcuts local
- **AND** use one nonmodal box. Tab leaves it. If a live update removes the focused view, focus the next view. An invalid link shows no view button

### Requirement: Manage saved choices without losing the list

The console SHALL save only applied choices and confirm removal by name. Preserve the list, address and reading position on either write. Permit removal even for unsupported saved formats. Distinguish a known refusal from an unknown outcome and never automatically repeat a write.

#### Scenario: PV17 Save applied choices
- **WHEN** a reader saves with unsent text or times, submits a blank, long or duplicate name, then corrects it, or a competing tab fills the last place
- **THEN** explain privacy, fixed opening dates, server storage of applied search text and which edits are not saved. Keep the name through errors and outside dismissal until Cancel or changed choices. Focus the field on name errors. At ten offer removal instead of an eleventh save and return with the typed name intact. A successful save leaves current criteria and panels intact

#### Scenario: PV18 Remove or cancel
- **WHEN** a reader cancels, then confirms removal of a selected or incompatible view
- **THEN** choose from a separate removal list, ask "Remove this view?", name the target in full and start on Cancel. Keep built-ins immutable. Cancel sends nothing. Confirm once and return focus to the view button unless resuming the full save form. Keep the same list and recompute the match

#### Scenario: PV19 One outstanding write
- **WHEN** save or removal is pending, gets a named refusal, succeeds, fails in any other way or loses its reply
- **THEN** prevent a second submission while it is pending. A named refusal keeps the draft. After success, close the form. After any other outcome keep the draft and say that Correlia could not confirm the change and the person should look at their views before trying again. After every outcome except a name or description refusal request one list read through the existing queue. Never repeat a write automatically

#### Scenario: PV20 Session and version
- **WHEN** the console receives a late read or write, a different access stamp, refusal, sign-out or a window lacking personal views
- **THEN** ignore obsolete responses. Clear private data on rights or session replacement before another answer. Check admission and stamp before anything else in the answer. If an answer has no collection of saved views, show its list by the existing rules, offer the three built-ins, and leave out saved views, saving and removal. Never present a missing collection as an empty one

#### Scenario: PV21 Offline and return
- **WHEN** a signed-in reader loses the connection, reconnects or another person signs in at the same address
- **THEN** allow choosing views offline like other filters. A different choice empties the list until reconnection. Keep unchanged rows marked stale. Wait for a live checked connection before saving or removing. Keep the visible address but no private names, pending edits or status across people. Invalid links keep existing recovery controls instead of view actions
