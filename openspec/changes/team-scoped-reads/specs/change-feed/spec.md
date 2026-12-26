## ADDED Requirements

### Requirement: Only readable rows enter snapshots

For snapshot calls, all existing window, ordering, count and handover rules SHALL apply to readable rows only. Apply access before ranking, limiting, resolving displayed actors or counting. Preserve the global watermark and active-rule indicator. This does not scope either live feed.

#### Scenario: TR9 Four incident totals
- **WHEN** inaccessible incidents outrank readable ones and both sets include crossed open and ended incidents and all three uncrossed states
- **THEN** only readable crossed rows fill 500 places in the existing order and determine open and ended totals, only readable uncrossed open and resolved groups count below threshold and no closed uncrossed group counts

#### Scenario: TR10 Empty and partial windows
- **WHEN** a reader has no grants and then gains a team with 501 open incidents and one ended incident, with no public incidents
- **THEN** the first reply has no rows, actors or nonzero counts but keeps rule presence and a cursor, and the second lists 500 open rows with totals 501 and one

#### Scenario: TR11 Omitted alerts
- **WHEN** higher-ranked hidden alerts compete with zero, 499, 500 or 501 readable firing alerts, including ties and several placements per alert
- **THEN** each readable firing alert counts once, the first 500 follow the original order, omittedCount is zero except for one at 501 and the cursor still marks the snapshot view

### Requirement: A member page belongs to its parent

A valid page or refresh SHALL require a readable crossed parent before any stored-state check. All placements of that parent are readable in this context, even when the alert is not separately readable. Preserve existing input limits, ordering, counts and stale recovery on that set. Refresh SHALL return only requested members of that parent and relations only when requested.

#### Scenario: TR12 Hidden equals absent
- **WHEN** a valid first page, continuation, interval, exclusion rebase or refresh targets an inaccessible, uncrossed or absent incident, including after revocation with an obsolete cursor
- **THEN** all give the same not_found without version, reorder, anchor, count, relation or alert detail, even for an empty refresh or an upper bound beyond the stored version

#### Scenario: TR13 Syntax does not probe
- **WHEN** an oversized, duplicate or malformed ID list, wrong-parent cursor or unsupported limit accompanies a hidden or missing ID
- **THEN** both fail identically with invalid_member_request before parent lookup, while a permitted parent still distinguishes a stale cohort from an invalid anchor

#### Scenario: TR14 Parent defines membership
- **WHEN** a public incident has 251 active and departed placements including a Red-only alert, a move and a placement lacking alert details
- **THEN** an outsider sees exact member, firing, firing-at-close where applicable and cohort counts, pages of 50, 200 and one, and the Red membership but not the standalone Red alert

#### Scenario: TR15 Targeted reads
- **WHEN** a reader refreshes a subset mixed with unrelated IDs, then rebases with exclusions and a new placement above the ceiling
- **THEN** only requested members appear on refresh, unrequested links stay absent, excluded identities do not affect counts and the new placement does not invalidate the accepted cohort

### Requirement: Inaccessible references disclose only link existence

In snapshots, member pages and refresh, the server SHALL withhold inaccessible peers from all references, including status and movement history. Return one existence flag for inaccessible explicit links when returning relations. Keep readable off-window and below-threshold links distinct. Only readable crossed active peers qualify for Also in. Apply the combined 16,384 limit to returned relation and Also in rows only.

#### Scenario: TR16 Hidden and visible links
- **WHEN** links include manual, successor, split and merge facts in both directions, with inaccessible peers and readable unlisted and uncrossed peers
- **THEN** one flag covers every inaccessible link without peer ID, title, direction, time, kind or count, and only readable links retain their details and existing order

#### Scenario: TR17 Mask history at source
- **WHEN** a snapshot includes an incident with a restricted merge target or split origin
- **THEN** no hidden ID or merge tally appears, including in serialized history, while local times, ownership and canReopen keep their original meaning
- **AND** for a hidden merge destination the proposed nameless variant returns null `closedBy` and false `closedByRemoved`, while the alternative retains the actual closer and removal flag. The owner selects one variant before implementation
- **AND** both variants preserve genuine manual closers, readable merge actors and admin attribution, including removed people

#### Scenario: TR18 Other placements and moves
- **WHEN** a member moved to an inaccessible peer and is also active in other incidents, some inaccessible or uncrossed
- **THEN** the hidden move has no departure kind, time or destination, Also in contains only readable active crossed alternatives once each, and a readable historical destination never changes to a later one

#### Scenario: TR19 Combined relation budget
- **WHEN** a page or refresh has 16,384 readable links and member-peer pairs together, plus inaccessible ones, then one more readable pair
- **THEN** the first succeeds even with many hidden peers and the next gives console_read_failed without a partial result, including when links alone overflow

#### Scenario: TR20 No inferred link
- **WHEN** an alert shares an inaccessible placement but the parent has no explicit link to it
- **THEN** the placement adds neither an Also in reference nor a hidden-link indication, and a refresh requesting only links returns no member rows
