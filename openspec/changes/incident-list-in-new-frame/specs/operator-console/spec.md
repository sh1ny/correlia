## MODIFIED Requirements

### Requirement: Navigate between live read-only console lists

For a confirmed person the console SHALL open Incidents at `/` and `/incidents` and Alerts at `/alerts`. Both lists SHALL stay live while either list is hidden. Incidents SHALL expand in place and expose no incident mutation, notes, search, filters or settings.

#### Scenario: UI1 switch tabs and return to the same place
- **WHEN** a reader opens an incident, pages its alerts, scrolls, uses Alerts and returns by navigation or browser history
- **THEN** the browser title and path identify the selected list, the original scroll and member pages remain, and keyboard focus stays on the selected navigation item or the closed menu button until the reader returns to the list
- **AND** both lists have continued to receive changes; any structural incident change that would disturb the reader waits as if they were still there

#### Scenario: UI2 direct navigation and the existing alert list
- **WHEN** a reader opens or reloads `/`, `/incidents` or `/alerts`, or enters a summary, source or severity value in the existing Alerts filter
- **THEN** the first two paths open Incidents and the third opens Alerts. The Alerts filter sits above the status line after the first successful read. Alerts keeps its filtered live rows, partial count, time fields, selection and source link. Neither list adds an incident action
- **AND** with a filter, the Alerts bar reports loaded matches, for example “1 of 2 loaded alerts matches the filter.” A partial list also gives the full firing total, separate from the loaded match count. Without a filter the bar keeps its firing-alert count.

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

### Requirement: Distinguish incidents that have the same rule and shared values

The console SHALL explain the grouping scope of an expanded incident using its existing `namespace` field. It SHALL distinguish folded rows only when the displayed rule and shared-value text match but their namespaces differ, and SHALL exclude split-off incidents from that comparison and its labels. This changes neither correlation nor the fields sent to the browser.

#### Scenario: UI37 look-alike labels follow the displayed rows
- **WHEN** displayed incidents in either section that were not split off share a rule ID and formatted shared values but have distinct namespaces, including a null namespace
- **THEN** each of those rows shows its own “source <ID>”, “namespace <name>” or “any source” in the normal text color; a split-off incident does not join any set and never shows a label
- **AND** if a new row, removal or move is held, the labels change only when the corresponding row change is shown, keeping the first visible row and its offset, including a member below a pinned incident
- **AND** above 1,000 px a short ID or “any source” follows the values after a comma only if the values retain at least 80 px or their full width, whichever is less; otherwise the label gets its own line at the column's full width, without the comma
- **AND** in the one-line layout the rule ID keeps the width it has without a label; a full ID or configured name always has its own line, and moving a label does not change the accessible row name
- **AND** at 1,000 px or below each label wraps on its own line, never clipped, and the row's accessible name appends the same distinction after the values

#### Scenario: UI38 the explanation names the opening scope and limits ordinary admission
- **WHEN** the reader expands an incident with a source ID, configured namespace name, or null opening namespace
- **THEN** for several alerts the first explanation ends “, and come from source <ID>.” or “, and come from sources in namespace <name>.”; for one it ends “, and by its source <ID>.” or “, and by the namespace of its source, <name>.”
- **AND** a null namespace adds no source or namespace phrase
- **AND** when `splitFrom` is set, the first sentence instead reads “This incident keeps the grouping of incident <number>: rule <rule>, <values>” followed by “, source <ID>” or “, namespace <name>” for a non-null opening scope; the number is plain text, and the sentence does not change with status, member count or incoming merges
- **AND** for an incident that was not split off and has several members, a loaded incoming merge adds “, except those merged in,” after “put these alerts together”; it does so even if the merged incident never reached its threshold
- **AND** one member, an outgoing merge or unknown Related facts keep the ordinary wording; a Related update preserves the first visible row and its offset, including a member below a pinned incident
- **AND** only the ordinary open admission sentences, with or without an unreached age limit, add “from this source” or “from sources in this namespace”, keeping the existing observed-time cutoff when there is one

#### Scenario: UI39 namespace IDs share the source collision rules
- **WHEN** an accepted incident snapshot or feed carries a lowercase 8-4-4-4-12 hexadecimal source ID as its namespace
- **THEN** the folded row abbreviates it to its last eight characters at any width, with full ID on hover and “source ending <suffix>” in its accessible name; the display toggle does not change it
- **AND** the same source ID in expanded prose follows the existing Source toggle above 1,000 px, uses the full ID at or below 1,000 px and speaks “source ending <suffix>” when short
- **AND** a full ID in the explanation wraps only at hyphens, copying the ID or the whole sentence returns the displayed text without added characters or line breaks, and a screen reader receives the explanation as one sentence
- **AND** a matching suffix from a different source ID in either list or an incident namespace makes all those IDs full, including in otherwise short folded rows
- **AND** access denial clears the remembered IDs, and a late reply from the denied generation does not restore them

### Requirement: Identify the console without a development warning

The console SHALL omit the "Development only" label and describe Correlia in one sentence in the page and web app manifest.

#### Scenario: BK3 Open a signed-in list

- **WHEN** a signed-in person opens the console at desktop or phone width, including enlarged text
- **THEN** the console shows Correlia and the connection state without a development warning or space reserved for one, and the account and Sign out are reachable, through the menu on narrow windows

#### Scenario: BK4 Read the packaged descriptions

- **WHEN** a browser loads the packaged page and its web app manifest
- **THEN** both descriptions say "Correlia collects monitoring alerts and groups related alerts into incidents."

## ADDED Requirements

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
