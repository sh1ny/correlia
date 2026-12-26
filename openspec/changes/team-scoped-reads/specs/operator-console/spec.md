## ADDED Requirements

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
- **THEN** a hidden merge target gives `Closed` with the closed icon and the same accessible status. The recommended variant says `Closed at 14:20:33.`, on another day `Closed on 23 Dec at 14:20:33.`, or without a time `Closed.` The alternative says `Closed by piotr.lindqvist@example.test at 14:20:33.` Test the variant the owner approves
- **AND** an open split with a hidden origin says `Open` with the open icon and `Open. New alerts do not join it automatically.` No origin, splitter or split time appears. Use the neutral grouping from TR21 even with a readable incoming merge
- **AND** a hidden move shows `Left` once with no icon, destination or time. The Left cell is empty. With no time or destination, even for old history, there is no second label on phones and no empty text line at widths 700 through 1,000
- **AND** a manual close with hidden successor keeps `Closed by hand` and `Closed by marta.kowalska@example.test at 13:26:04. 2 alerts were still firing. They stay here, and new alerts do not join it.` With hidden split origin and zero firing it keeps `Closed by hand` and `Closed by marta.kowalska@example.test at 12:31:45. No alert was firing.`
- **AND** the resolved example keeps `Resolved` and `Resolved at 14:22:41, when its last alert cleared. It does not reopen.` The capped example keeps `Open` and `Open. It reached the age limit in its rule, so new alerts no longer join it automatically.` No hidden successor appears in text, tooltips or semantics

#### Scenario: TR24 Page ownership
- **WHEN** a first page or rebase supplies link state, a continuation omits it, and an obsolete refresh arrives after collapse
- **THEN** the continuation preserves the accepted state and the late result cannot restore a line in a newer panel

#### Scenario: TR25 Scoped screen counts
- **WHEN** the snapshot contains only readable totals and a member missing from the alert snapshot
- **THEN** the lists, badges, filters, empty and partial notices and below-threshold lines reflect only the supplied rows and counts, while the incident still shows the member
