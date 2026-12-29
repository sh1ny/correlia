## MODIFIED Requirements

### Requirement: Navigate between live read-only console lists

For a confirmed person the console SHALL open Alerts at `/` and `/alerts` and Incidents at `/incidents`. Both lists SHALL stay live while either list is hidden. Incidents SHALL expand in place and expose no incident mutation, notes, search, filters or settings.

#### Scenario: UI1 switch tabs and return to the same place
- **WHEN** a reader opens an incident, pages its alerts, scrolls, uses Alerts and returns by navigation or browser history
- **THEN** the browser title and path identify the selected list, the original scroll and member pages remain, and keyboard focus stays on the selected navigation item or the closed menu button until the reader returns to the list
- **AND** both lists have continued to receive changes; any structural incident change that would disturb the reader waits as if they were still there

#### Scenario: UI2 direct navigation and the existing alert list
- **WHEN** a reader opens or reloads either path, or enters a summary, source or severity value in the existing Alerts filter
- **THEN** the requested list opens; Alerts keeps its filtered live rows, partial count, time fields, selection and source link in the new shared foundation, and neither list adds an incident action
- **AND** with a filter, the Alerts bar reports loaded matches, for example “1 of 2 loaded alerts matches the filter.” A partial list also gives the full firing total, separate from the loaded match count. Without a filter the bar keeps its firing-alert count.

### Requirement: Keep the approved layout accessible at every width

The console SHALL use the same light and dark foundation on both lists, no horizontal scroll, width-specific column folding, selectable text, keyboard navigation, and named accessible buttons, regions and tables. It SHALL preserve contrast, browser text enlargement, local-time labels and reduced-motion behavior.

#### Scenario: The system theme changes while the console is open
- **WHEN** the system switches between light and dark while a folded list, expanded incident, empty page or error page is visible
- **THEN** text and its background change to the new palette in the same frame without replacing the open page or its data

#### Scenario: UI29 narrow layouts and enlarged text fit without clipping
- **GIVEN** the effective viewport divides its width by text scale up to 200 percent, and the list body excludes any fixed navigation
- **WHEN** Incidents spans 1400 px or more at normal scale, then narrows through 1399, 1000 and 700 px
- **THEN** the full row has ten cells and a minimum height of 40 px. Below 1400 Peak and Opened fold away. Through 1000 Status and Alerts also fold away. Through 700 the header and chevron disappear and the row shows number, severity, last change, rule and shared values, owner and alert count in the drawn order
- **AND** folded facts remain available through expansion and semantics. Expanded facts use two columns from 1240 available px and the member table shows all columns above 1000 available px. Enlarged text increases minimum heights
- **AND** at all widths and in both themes fields fold into the approved order with no horizontal scrolling or clipped content, short times have exact tooltips, and phone targets remain at least 44 pixels
- **AND** where displayed, the alert count and “Not acknowledged” are never shortened
- **AND** status words and times stay whole. An action moves to its own line at enlarged sizes when it no longer fits beside the message. Icons scale with the text.
- **AND** a resolve, reopen, cutoff, successor, acknowledgement, join or departure from a different local day includes its date and UTC offset

#### Scenario: UI30 focus and selection operate independently
- **WHEN** the reader uses Tab, Up, Down, Home, End, Enter, Space or Escape, selects text with the pointer, or follows a link to a listed incident
- **THEN** the list is one tab stop, row navigation skips static text, expand and collapse keep or restore focus, selecting text does not toggle the row, and an incident link expands, scrolls to and focuses its destination
- **AND** the focused row shows a 2-pixel outline only when the last input was a key press. Pointer actions still move focus when required.

#### Scenario: UI31 announcements and motion do not compete with reading
- **WHEN** the reader opens a row or receives rapid updates with a screen reader or reduced motion enabled
- **THEN** the row speaks its expanded state and facts, details and alerts have their named region and table, decorative symbols are silent, changed values do not chatter, the latest polite message is delivered at most once every 10 seconds, and reduced motion removes the arrow turn but keeps the update tint

## ADDED Requirements

### Requirement: Navigate in the signed-in frame

The console SHALL use the binding frame in design.md for both live lists. Show only real counts, confirmed identity and working destinations. Keep the public sign-in and first-admin forms outside the frame. Never display the mockup controls.

#### Scenario: FR1 A reader switches lists
- **WHEN** a signed-in reader opens either list at 1440 px and selects the other
- **THEN** Watch lists Incidents with its open count before Alerts with its firing count. Only the current link is selected. Correlia opens Incidents. The title and connection describe the active list. Each count waits for its own first read
- **AND** the bottom shows the confirmed email, installation role and Sign out, not an assumed display name, shift or team list

#### Scenario: FR2 Destinations that have not shipped
- **WHEN** a reader inspects the navigation with a pointer, keyboard or screen reader
- **THEN** Set up names Sources, Enrichment and Grouping rules. Run names System, Plugins and People and access. Your sessions sits under the identity. Each is identified as unavailable with the reason, has no link, press action, warning count or tab stop, and sends no request

#### Scenario: FR3 Open and dismiss the phone menu
- **WHEN** a reader at 390 px opens navigation, dismisses with Escape, reopens and selects Alerts
- **THEN** the button reports its state. Focus enters the menu and cannot reach covered content. Escape returns focus to the button without changing the route. Selection closes the menu and changes the list exactly once. Back restores Incidents

#### Scenario: FR4 The reader loses access in the menu
- **WHEN** sign-out starts, the session ends or the grants change with the menu open and an old response pending
- **THEN** the menu closes. No old count, focus target, row or queued announcement survives replacement. A role change reloads both views on the same route. A session loss hides the identity and shows sign-in. A lost sign-out reply keeps the existing warning and never triggers another sign-out

#### Scenario: FR5 The window changes size
- **WHEN** the menu is open at 900 effective px and the window crosses 901 and returns while the reader has a long email and a selected list
- **THEN** one copy of Main remains reachable. The fixed navigation replaces the menu above 900. On return the menu is closed. The selected route, loaded member pages and reading position survive. The account and Sign out remain reachable on a short screen

### Requirement: Open the shipped incident details without a page

Enter on a focused incident or activation of its number SHALL open the existing complete details in place. Space and a row press SHALL toggle them. No control SHALL imply an unavailable action or page.

#### Scenario: FR6 Open twice and fold once
- **WHEN** the reader presses Enter twice on a collapsed row, then Space, then activates its number
- **THEN** the second Enter keeps the same details and loaded members without another request. Space closes them. The number reopens the same incident without changing the path. The row announces its expanded state

#### Scenario: FR7 A child control owns the key
- **WHEN** a reader presses Enter on a member paging button, activates a generator link, selects text or presses Escape inside details
- **THEN** the button only pages, the link only opens its target, selection changes no expansion and Escape closes the containing details and restores row focus. No incident write is offered

### Requirement: Read the frame in English

The console SHALL use Flutter generated English messages for the new frame, including semantics and count forms. Keep server content literal. No language selector or network translation service is required.

#### Scenario: FR8 Counts and labels
- **WHEN** a reader receives zero, one and several open incidents and firing alerts
- **THEN** the navigation and accessible names distinguish open incidents from firing alerts with English count forms and the exact totals

#### Scenario: FR9 Another browser language
- **WHEN** a reader opens either list with an unsupported browser locale and an email containing a plus sign
- **THEN** labels, menu actions and announcements remain English, the address remains intact and no translation request leaves the console
