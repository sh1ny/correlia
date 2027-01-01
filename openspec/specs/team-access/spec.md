# team-access Specification

## Purpose
Decide which incidents a person may see and operate, from their role in the incident's team or their installation role. The same decision limits alerts, both live feeds and stored simulation. Only an installation admin can create a team, and it applies from the next read.

## Requirements

### Requirement: One incident access decision

The server SHALL check grants in one snapshot without client grants, caching, per-team queries or later filtering. Admins have all rights. Otherwise only team members may read assigned incidents and only that team's operators may act. All active people may read unassigned incidents. Only installation operators and admins may act on them. Cover all eight `incidentOperator` calls, snapshots, members, refresh, stored simulation and both feeds, including paging, current views and related IDs.

#### Scenario: TA1 Opposite roles
- **WHEN** an installation viewer operates Blue, views Red and has no Green membership
- **THEN** the check allows reading Blue, Red and unassigned incidents, allows acting only in Blue and grants nothing in Green
- **AND** becoming an installation operator adds action rights only on unassigned incidents, and becoming an admin grants all rights even without memberships
- **AND** Operational feed notices require installation admin access.

#### Scenario: TA2 Many memberships
- **WHEN** a person has 50 memberships in a registry of 1,000 teams and only one of the specified pair allows them to act
- **THEN** a single decision covers the pair and refuses the action, with the same number of access queries as for two teams

#### Scenario: TA3 No caller bypass
- **WHEN** the access check refuses every resource for a signed-in admin who has a saved action and a private note
- **THEN** none of the seven mutations, an exact retry or a note page returns a protected result or changes incident, note, receipt, activity or delivery state

### Requirement: Empty registry on installation and upgrade

A new installation and an upgrade from 0.1.0 SHALL start with no teams or memberships. Existing incidents SHALL remain unassigned. Teams SHALL have a stable text key separate from the display name. Each person may hold only one role per team, viewer or operator, for an existing team. Only an admin using `teams.create` can register a key. The next read SHALL use it without another observation, sign-in or membership change.

#### Scenario: TA4 Install and upgrade without assignment
- **WHEN** the server starts fresh or upgrades a populated installation with people, incidents, placements, notes, activity and committed requests, then restarts
- **THEN** neither start creates a team or membership, all prior records keep their identity and contents, and old incidents have no team
- **AND** an ordinary new opening with a team label but no rule assignment stays unassigned

#### Scenario: TA5 One role per person and team
- **WHEN** a fixture tries a duplicate team key, a second role for one person in that team, a team admin role, an unknown person or a nonexistent team for membership or incident assignment
- **THEN** each attempt fails without replacing a valid grant, and one person can have different roles in two teams with identical display names

#### Scenario: TA6 Registration activates stored evidence
- **WHEN** an admin creates a team matching a public alert's stored label and then grants a role, renames the team and withdraws the grant
- **THEN** before the grant only admins can read that alert, the member gains and loses access on the next reads and the rename changes nothing about access
- **AND** another alert with the same label but a crossed incident of a different team still follows that incident, and a different unknown spelling stays public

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
- **THEN** there is no registered team, old alerts retain their IDs and null keys until a winning update, new winners store their exact labels and all signed-in readers see the same firing alerts
- **AND** both installations retain one valid, non-unique `alerts_firing_id_idx` on `alerts(id)` restricted to `status = 'firing'` after restart

### Requirement: Scope matches and rank before taking a window

Both incident list calls SHALL apply the existing incident read decision in SQL before matching, ranking, counting or limiting. An inaccessible incident SHALL contribute no match, place, omitted count, label or error detail. A query grants no access. Empty and nonempty windows SHALL use the same authorization and access stamp rules.

#### Scenario: IQ9 Hidden competitors
- **WHEN** an assigned viewer, an outsider and an admin each request every order with an unassigned match and higher-ranked assigned matches, first with and then without the outsider's hidden rows
- **THEN** the outsider's returned IDs, order, totals, omissions and errors are identical. The viewer and admin see only the additional matches their grants allow. Removing a grant changes the next answer without a new session

#### Scenario: IQ10 No second route to data
- **WHEN** a signed-in admin faces a read decision that refuses every incident on filtered snapshot and feed, or a caller lacks admission
- **THEN** the admin receives empty incident results and zero incident counts including matches and omissions, no incident entries or updates and no held incident signal. The unadmitted caller receives no business data. Neither failure names any incident or team

### Requirement: Scope names before disclosing a choice

The server SHALL use the active caller and the shared read decision in one database view for every lookup and every label. Offer registered teams readable by assignment, including empty teams, and only people, opening rules and member sources evidenced by readable crossed incidents in the default tenant. Never infer eligibility from a supplied key, cursor, prefix or label.

#### Scenario: NF8 Names are readable facts
- **WHEN** a viewer with two memberships, an outsider and an admin open each menu, then a denying decision replaces the normal one
- **THEN** members see their own teams and admins all, including ones with no incidents. Only the exact resolved owner references contribute person IDs and emails, even for former owners. No menu removal flag is returned. Never list all people, rules or configured sources. An available member of a readable parent counts even without independent Alerts access. Deny-all yields no candidates, labels, matches or indication of more names even for the admin

#### Scenario: NF9 No hidden competitors
- **WHEN** a caller guesses a well-formed unseen value of each kind, then only hidden, other-tenant or uncrossed incidents, people, sources, namesakes or placements change
- **THEN** a hidden value and an absent one yield no selected label or matches. With visible facts fixed, choices, order, indications of more names, labels, totals, omissions, errors and matching rows are identical. Hidden names cannot change disambiguation. No other member, note, configuration or peer facts escape

#### Scenario: NF10 A grant changes during a lookup
- **WHEN** the server pauses after acquiring the view, a second session revokes membership, and the same caller requests another lookup and filtered window
- **THEN** the first answer and stamp use only the first view. The next answers use only current grants. An inactive caller in the view receives no names or stamp. Regrant takes effect without a new session
