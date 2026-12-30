## MODIFIED Requirements

### Requirement: Show source IDs without ambiguity on both lists

The console SHALL show the source instance ID on both lists with its current name when present, never its kind. It SHALL show the full ID below the summary on narrow screens and allow readers to show or copy full IDs in the wide Source column. A shared suffix must never make two source IDs look the same.

#### Scenario: UI36 source IDs are unambiguous and findable
- **WHEN** a reader uses either list at wide and narrow widths, uses the Source header control, or loads two distinct IDs with the same last eight characters across either list
- **THEN** at 1,000 px the full ID sits under the summary without a Source column or toggle, and at 1,001 px the Source column shows the last eight characters with a tooltip for the full ID; an ID of eight characters or fewer is already full
- **AND** full IDs wrap only at hyphens regardless of platform, copying a wrapped all-digit ID returns it unchanged, and only a missing alert record shows “Unknown”
- **AND** the wide header control shows “Show full” or “Show short” with the corresponding accessible name ending in “source IDs”; it stays in view, retains focus and switches both lists until reload, while row IDs are selectable text
- **AND** receiving a collision or changing the display mode preserves the first visible row and its offset in both lists, including a member row and the hidden tab
- **AND** colliding IDs stay in full wherever shown until reload or access refusal clears their record; at normal text size the incident Source column is 160 px in full mode or while known IDs collide, and a late reply after denial cannot restore a collision
- **AND** the Alerts row's accessible name ends in “source ending” and the suffix, or “source” and the full ID for a collision; the source itself is named “Source ending” and the suffix when shortened, “Source” and the full ID when full, or “Source unknown” when details are missing
- **AND** the Alerts filter matches the full source ID, including any visible suffix, without regard to case

#### Scenario: SN9 Read and copy a named source
- **WHEN** the reader uses Alerts or an expanded incident with a named source, including a departed member with Also in or Moved to
- **THEN** the complete name accompanies the same short or full ID as UI36. The short ID tooltip gives the full ID with the name. Show full and Show short affect only IDs. Selecting the full ID copies exactly that UUID without the name
- **AND** the row and source speech add the complete name before the existing ID wording, without a second tooltip announcement. The source link still opens the generator. Related numbers keep their own labels and targets
- **AND** two names differing only in character 64 remain distinguishable, even at 200% text on a phone. A UUID-shaped or suffix-shaped name is distinguishable from the real ID. Named IDs count toward collisions with unnamed IDs across both lists

#### Scenario: SN10 Match and update names without reviving an alert
- **WHEN** the reader filters loaded Alerts by a mixed-case name fragment, full UUID or ending and the next accepted projection changes only a name at equal version
- **THEN** the labels and matches reflect the change, including loss of a name. Existing summary, severity and ID searches still work. No server query runs for a filter edit
- **AND** an older version, an equal tombstone or a reply from a refused generation cannot revive an alert or restore a name. A changed access stamp clears names with the rows, including hidden tabs, panels, semantics and held changes

### Requirement: Distinguish incidents that have the same rule and shared values

The console SHALL explain the grouping scope of an expanded incident using its existing `namespace` field. It SHALL distinguish folded rows only when the displayed rule and shared-value text match but their namespaces differ, and SHALL exclude split-off incidents from that comparison and its labels. A source name qualifies its UUID without changing the comparison or correlation.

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

#### Scenario: SN11 A named opening source is still a scope
- **WHEN** a named source ID occurs in a folded distinction or expanded explanation, including a split, a hidden origin, a merge or a single member
- **THEN** UI37 through UI39 still govern which distinctions appear, grammar, toggle, hover, collisions and exact selection. Add the complete name before the ID in visible and spoken source phrases, including the short ID tooltip's full identification. Speak the explanation as one sentence
- **AND** no source appears on an otherwise unlabelled folded row. Names do not replace a shared namespace or any source, change the admission sentence or disclose a hidden origin
- **AND** an accepted same-version window or member refresh updates its own labels in place without reordering, losing the reading anchor or announcing a new incident. Frozen rows keep their last facts until a current read replaces them
