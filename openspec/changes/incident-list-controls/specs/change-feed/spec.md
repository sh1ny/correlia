## MODIFIED Requirements

### Requirement: Capture the incident window and counts together

An incident snapshot SHALL return at most 500 crossed incidents, matching the optional incident list query in its order. Without a query use the default order and all crossed rows up to that limit. The same read SHALL return the full listed-category and hidden-category totals, the presence of active correlation rules, and a feed cursor. The totals SHALL cover the same committed database view as the rows and exclude closed uncrossed incidents.

#### Scenario: CF4 both sides of the 500 boundary
- **WHEN** 41 crossed incidents are open and 2,269 have ended, including rows tied on severity and time
- **THEN** all 41 open rows precede the 459 most recently changed ended rows, stable incident-number ties are ascending, and totals are 41 open and 2,269 ended
- **AND** if open incidents exceed 500, the window has only the first 500 open rows, and omitted open and ended counts derive from the same totals and window

#### Scenario: CF5 ordering does not recalculate incident severity
- **WHEN** open incidents have current severities critical, error, warning, unknown and info, and the unknown and info rows have different peaks
- **THEN** the rows use that order, but their current and peak values and member counts match stored correlation state

#### Scenario: CF6 hidden groups are not omitted rows
- **WHEN** crossed and uncrossed incidents exist in all three statuses, including an incident that previously crossed but dropped below threshold
- **THEN** only crossed incidents count toward the list and its open and ended totals, only uncrossed open or resolved incidents count in their respective hidden totals, and an uncrossed manually closed or merged incident is in neither

#### Scenario: CF7 publications without incident activity
- **WHEN** an active correlation rule is edited, removed, or restored unchanged without any alert change, and another publication changes only unrelated configuration
- **THEN** a subsequent console safety read sees the current rule presence and each applicable opening rule's edited, removed or unchanged status; only the rule's own canonical definition affects the edited comparison

#### Scenario: IQ7 The window changes but the ledger does not
- **WHEN** a caller supplies the same query to `incidentConsole.snapshot` and `incidentConsole.feed` across a delayed watermark, a readable nonmatch, a match leaving and another entering, with a concurrent commit
- **THEN** each snapshot or feed window gives `matchedOpen` and `matchedEnded` before limiting from its own view. `openTotal`, `endedTotal`, `hiddenOpen`, `hiddenResolved`, rule presence and access stamp keep their unfiltered scope
- **AND** entries, current updates, cursor, lookahead and held status agree with an unfiltered feed at the same position in that view. No entry is required for a replacement row. The window never mixes precommit rows with postcommit counts

#### Scenario: IQ8 Mixed versions and invalid input
- **WHEN** an old caller omits the optional query or a new caller sends defaults
- **THEN** the original fields and order agree and both match totals equal their crossed totals. A malformed query model or unsupported enum value fails without business data, rather than selecting defaults
- **AND** a new console receiving an old window without match totals can use it for defaults only. For a nondefault choice it presents a read error, never its rows, counts or updates, whether the old server ignored or refused the argument
