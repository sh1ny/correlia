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
- **WHEN** a live list has open and ended rows, then the last open incident ends
- **THEN** the section totals and “Last update” are current, the Incidents tab counts open crossed incidents, and the empty Open section reads “No incident is open.” with the first ended row reachable by Tab

#### Scenario: UI5 the 500 limit distinguishes omitted open and ended incidents
- **WHEN** more than 500 crossed incidents exist, first with at most 500 open and then with more than 500 open
- **THEN** the partial status and final line state how many are shown and omitted; the first case states all matching open incidents are included, and the second warns how many open and ended incidents are missing; End selects the last loaded row
- **AND** the status and final line count omissions against matches, not all incidents. Name only missing categories in the final line, including singular forms for one open or one resolved or closed match.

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

## ADDED Requirements

### Requirement: Operate the incident controls at every width

The console SHALL offer status, severity and open order only, with the current choices and a way to restore defaults. Below 760 effective list pixels use one Filters disclosure. Keep controls operable with keyboard, touch and speech, in both themes and at 200 percent text. Count open readable crossed incidents in navigation, independently of the choices. Count all matching incidents in each included section, even beyond the window.

#### Scenario: IQ11 Choices and clear
- **WHEN** a reader chooses Open only, Error and above and Newest first with four readable open incidents, two of which match, then clears both restrictions
- **THEN** navigation says four open, the list says two open, no ended section or threshold lines appear and the order is newest opening first. Clearing restores four and both applicable threshold lines without changing sort. Selecting the default order restores the bare address
- **AND** ended only shows no open section, never offers an ineffective sort action and explains the fixed latest-change order. Returning to all restores the open order

#### Scenario: IQ12 No match or too many
- **WHEN** a filter leaves no match, then 501 open and 12 ended matches, then 499 open and two ended
- **THEN** the empty result offers to clear filters without saying no rules exist. The next shows 500 of 513 with one open and 12 ended left out. The last shows 500 of 501 with only one ended left out. Neither held nor frozen rows change the arithmetic

#### Scenario: IQ13 Fold and use a menu
- **WHEN** a reader at 1440, 1400, 1217, 901, 760, 390 and 320 px operates each choice in light and dark with normal and doubled text
- **THEN** the lists retain their row folds and all facts. No text clips or needs horizontal scrolling. The closed phone button gives the number of active restrictions and exposes nondefault order. Opening it reveals the same choices. Resizing across a fold leaves one reachable set without losing criteria
- **AND** Tab reaches labeled controls and then the list. Enter or Space opens a menu, arrows traverse choices, selection commits once and Escape dismisses without a change. Speech gives label, value, selection and expanded state. Focus returns to the trigger. Row keys still act on rows only

### Requirement: Restore the address without reusing another answer

The console SHALL keep the incident choices in browser history. A changed query SHALL start a fresh incident view without displaying old data as its answer. An invalid query SHALL show an error instead of loading incidents. No obsolete response, retry or queued announcement may alter the current view. Sign-in and access checks take precedence over all results.

#### Scenario: IQ14 Shared address and history
- **WHEN** someone opens a filtered link signed out, confirms their identity, changes a choice, visits Alerts, returns, uses Back and Forward and reloads
- **THEN** the form precedes any list calls. Confirmation opens the linked choices for that person. Each real choice adds one history step, not a menu visit, re-selection or live update. History restores criteria, including errors, with menus closed. Returning from Alerts to unchanged choices preserves reading position and panels
- **AND** a bad link stays bad after sign-in until corrected or explicitly reset. Direct sign-in without an incident destination still opens the default list

#### Scenario: IQ15 Late answer and loss of access
- **WHEN** an edit replaces an expanded list, a newer snapshot succeeds and an older reply, error, panel refresh or retry arrives
- **THEN** only the latest choices have rows, totals, focus, announcements and a usable cursor. The old work changes neither list. While waiting the controls show the requested choices and no previous matches
- **AND** a current stamp change clears both lists and all retained details before reloading under the same address. Current policy refusal clears both and retains the address for Try again. Sign-out or expiry removes identity and data, leaving the form at the current address. History cannot restore data without confirmation

### Requirement: Hold changes within the same query

While the query stays the same, the console SHALL apply its normal busy, anchor and focus rules to matching rows. Full match totals update with the current window. An expanded row outside that window SHALL freeze with its last read time and an explanation that covers either displacement or a lost match. Only current rows are incident link targets. Losing access overrides retention.

#### Scenario: IQ16 A row leaves and another arrives
- **WHEN** a busy reader has an open-only expansion that resolves, a collapsed row stops matching, another starts matching and a severity change reverses two retained rows
- **THEN** current values and totals update without reordering. Show changes or idle applies the latest arrivals, removals and order with the surviving anchor. The expansion stays frozen outside the totals and link targets even on explicit apply. Collapse removes it and restores nearby focus. A return before collapse refreshes it in place. The address never changes

#### Scenario: IQ17 Offline with a filter
- **WHEN** transport fails and recovers, once with unchanged choices and once after an offline edit
- **THEN** unchanged choices retain stale rows with last success until access is checked and a fresh snapshot refreshes open panels. An edit changes the address and clears old answers immediately. Recovery requests only the latest criteria. Neither case replays missed incident pages or resets Alerts without cause
