## ADDED Requirements

### Requirement: Show only accessible snapshot and detail facts

The console SHALL apply its list, explanation and navigation rules to the returned scope. Where a peer is inaccessible this requirement overrides naming it in any status, grouping, departure or relationship text. Show exactly one plain line "linked elsewhere" in the expansion for any number of hidden explicit links. Never offer an action, accessible name or hint that identifies the peer.

#### Scenario: TR21 Only hidden links
- **WHEN** one or several links are inaccessible and none readable
- **THEN** the expansion and its accessible reading each contain the line once, with no focus target, number, action, direction, timestamp or count for those links

#### Scenario: TR22 Mixed and replaced links
- **WHEN** links include readable listed, off-window and below-threshold incidents, and refresh adds then removes the last hidden link
- **THEN** normal navigation and unlisted explanations remain, the single plain line appears then disappears, and an omitted relation update changes neither links nor line

#### Scenario: TR23 Neutral history
- **WHEN** a merge destination, split origin, successor or departure destination is withheld
- **THEN** folded and expanded text, tooltips, icons and semantics never identify the peer, invent a manual close or promise automatic joins for a split, and Also in names only supplied alternatives

#### Scenario: TR24 Page ownership
- **WHEN** a first page or rebase supplies link state, a continuation omits it, and an obsolete refresh arrives after collapse
- **THEN** the continuation preserves the accepted state and the late result cannot restore a line in a newer panel

#### Scenario: TR25 Scoped screen counts
- **WHEN** the snapshot contains only readable totals and a member missing from the alert snapshot
- **THEN** the lists, badges, filters, empty and partial notices and below-threshold lines reflect only the supplied rows and counts, while the incident still shows the member
