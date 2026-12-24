# Spec Delta

## ADDED Requirements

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

## MODIFIED Requirements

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
