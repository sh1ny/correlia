## MODIFIED Requirements

### Requirement: One incident access decision

The server SHALL check grants in one snapshot without client grants, caching, per-team queries or later filtering. Admins have all rights. Otherwise only team members may read assigned incidents and only that team's operators may act. All active people may read unassigned incidents. Only installation operators and admins may act on them. Cover all eight `incidentOperator` calls, snapshots, members, refresh, stored simulation and both feeds, including paging, current views and related IDs. Operational feed notices require installation admin access.

#### Scenario: TA1 Opposite roles
- **WHEN** an installation viewer operates Blue, views Red and has no Green membership
- **THEN** the check allows reading Blue, Red and unassigned incidents, allows acting only in Blue and grants nothing in Green
- **AND** becoming an installation operator adds action rights only on unassigned incidents, and becoming an admin grants all rights even without memberships

#### Scenario: TA2 Many memberships
- **WHEN** a person has 50 memberships in a registry of 1,000 teams and only one of the specified pair allows them to act
- **THEN** a single decision covers the pair and refuses the action, with the same number of access queries as for two teams

#### Scenario: TA3 No caller bypass
- **WHEN** the access check refuses every resource for a signed-in admin who has a saved action and a private note
- **THEN** none of the seven mutations, an exact retry or a note page returns a protected result or changes incident, note, receipt, activity or delivery state

### Requirement: Alert visibility follows crossed teams

For an alert, the server SHALL use all current and past placements in incidents that crossed threshold and have a team. If any qualify, only members of at least one such team and installation admins may read the alert. Otherwise the exact stored team key decides. A null or unknown key allows all active people. A known key requires membership or admin. This governs alert snapshots, live alert entries and current rows, and stored simulation, not membership facts inside a readable incident.

#### Scenario: TR1 Past teams win
- **WHEN** a Red alert leaves a crossed Red incident, joins a crossed Blue incident, has an old unassigned placement and carries a Green label
- **THEN** Red and Blue members and an admin see it, but a Green-only operator and an outsider do not, even after both incidents end and the alert fires again

#### Scenario: TR2 Crossing changes access
- **WHEN** a Payments label and an unlabelled alert each have an uncrossed Red group and a crossed unassigned incident
- **THEN** the first follows Payments and the second is public until Red crosses, then both follow Red without an alert update

#### Scenario: TR3 Registered key
- **WHEN** a key matches only a display name, then a team registers that exact key and later renames itself
- **THEN** the alert is public before registration and restricted afterwards, including after the rename, while a missing key stays public

#### Scenario: TR4 Fresh install and upgrade keep the firing index
- **WHEN** a fresh installation and a populated previous installation start twice and process labelled alerts without a team registry entry
- **THEN** there is no registered team, existing alerts retain their identity and null assignment, no winner writes a team yet and all signed-in readers see the same firing alerts
- **AND** both installations retain one valid, non-unique `alerts_firing_id_idx` on `alerts(id)` restricted to `status = 'firing'` after restart
