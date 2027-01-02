# incident-views Specification

## Purpose
Keep named incident choices for the same person across browsers without storing a result set or sharing access.

## Requirements

### Requirement: Keep views private to one person

The server SHALL save a private name and a bounded description of applied choices for the signed-in person only. It SHALL accept at most ten saved views per person. Never resolve a criterion during a write or change incidents, activity or notifications. Treat each saved copy as distinct even when the criteria match.

#### Scenario: PV1 Private even from admins
- **WHEN** two viewers and an admin save the same name and one tries to remove another person's view by ID
- **THEN** all three saves succeed independently. Removing a foreign or missing ID gives identical success without deleting anyone else's view. No caller can choose another account or learn its quota, names or criteria

#### Scenario: PV2 Names and limits
- **WHEN** a caller saves a blank name, a control character, 64 or 65 Unicode scalar values, a built-in name, a trimmed case variant of a saved name, or an eleventh distinct name
- **THEN** reject blank, controls and 65 at the name field, accept 64, reject either collision before testing capacity and refuse the eleventh. Preserve the trimmed spelling, including internal spaces. No failure changes a saved view

#### Scenario: PV3 Competing devices
- **WHEN** two sessions race for the tenth place or the same folded name, then one deletes and recreates a name before the other confirms the old removal
- **THEN** only one competing insert succeeds. Report full or duplicate as appropriate. Repeating the old removal cannot remove the replacement. A rolled back change consumes no place

#### Scenario: PV4 Bounded private data
- **WHEN** a caller saves syntactically bounded descriptions naming hidden or nonexistent resources, then submits an empty, control-bearing or over 4096 byte description
- **THEN** the first two get the same treatment regardless of visibility. Reject the malformed envelopes without reflecting data. Neither success nor failure adds activity or a wake-up

### Requirement: Open only a complete supported description

The console SHALL save the canonical incident address. It SHALL accept only a description it can read completely. Keep unsupported choices removable but never navigate to them. Reevaluate identities under the current person's rights whenever a view opens.

#### Scenario: PV5 All applied choices
- **WHEN** a query includes status, severity, order, submitted literal text, both absolute bounds with nanoseconds, grouping and four exact identities
- **THEN** save all eleven applied criteria and no draft, prefix, resolved label, panel or scroll state. Equivalent offsets and omitted defaults compare equal. Case differences in submitted text stay distinct

#### Scenario: PV6 No partial opening
- **WHEN** a saved description has a wrong path, repeated key, unknown term, bad encoding or invalid time
- **THEN** refuse it as a whole. Never use a default or a subset. A valid sibling still decodes, including equivalent term orders and space encodings. Navigate only to the address rebuilt from the query

#### Scenario: PV7 Lost choice
- **WHEN** a saved exact team, owner, rule or source is hidden, missing, renamed or still represented by readable history
- **THEN** apply the original identity unchanged. Use current returned labels or the same unavailable wording as a link. Do not guess from the private name. Retain matches allowed by the same link, even for a past source or removed owner

### Requirement: Install private storage without rewriting incidents

Fresh installation and stopped upgrade SHALL start with no personal views and preserve existing accounts and incident records. A failed schema step SHALL leave neither a partial table nor an applied version.

#### Scenario: PV8 Fresh and restored databases
- **WHEN** the server starts fresh, upgrades populated step 30 under a conflicting lock, then retries after release and starts again
- **THEN** the blocked step fails cleanly. Both successful paths leave one empty table with its personal keys and unchanged earlier rows. A later startup preserves a saved view
