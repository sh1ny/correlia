## MODIFIED Requirements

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
