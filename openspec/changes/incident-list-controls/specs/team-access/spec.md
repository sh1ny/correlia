## ADDED Requirements

### Requirement: Scope matches and rank before taking a window

Both incident list calls SHALL apply the existing incident read decision in SQL before matching, ranking, counting or limiting. An inaccessible incident SHALL contribute no match, place, omitted count, label or error detail. A query grants no access. Empty and nonempty windows SHALL use the same authorization and access stamp rules.

#### Scenario: IQ9 Hidden competitors
- **WHEN** an assigned viewer, an outsider and an admin each request every order with an unassigned match and higher-ranked assigned matches, first with and then without the outsider's hidden rows
- **THEN** the outsider's returned IDs, order, totals, omissions and errors are identical. The viewer and admin see only the additional matches their grants allow. Removing a grant changes the next answer without a new session

#### Scenario: IQ10 No second route to data
- **WHEN** a signed-in admin faces a read decision that refuses every incident on filtered snapshot and feed, or a caller lacks admission
- **THEN** the admin receives empty incident results and zero incident counts including matches and omissions, no incident entries or updates and no held incident signal. The unadmitted caller receives no business data. Neither failure names any incident or team
