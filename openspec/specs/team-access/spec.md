# team-access Specification

## Purpose
Decide which incidents a person may see and operate, from their role in the incident's team or their installation role. The same decision limits alerts and stored simulation. Teams are stored but cannot be created yet, and the live feed does not use this decision.

## Requirements

### Requirement: One incident access decision

The server SHALL check current grants in one snapshot, without client grants, caching, per-team queries or later filtering. Admins have all rights. Otherwise only team members may read assigned incidents and only that team's operators may act. All active people may read unassigned incidents. Only installation operators and admins may act on them. In this release the decision covers only the eight `incidentOperator` calls. Lists, feeds and stored-event simulation do not apply it yet.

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

### Requirement: Empty registry on installation and upgrade

A new installation and an upgrade from the previous release SHALL start with no teams or memberships. Existing incidents SHALL remain unassigned. Teams SHALL have a stable text key separate from the display name. Each person may hold only one role per team, viewer or operator, for an existing team. No call, setting, grouping rule or alert label SHALL create a team in this release.

#### Scenario: TA4 Install and upgrade without assignment
- **WHEN** the server starts fresh or upgrades a populated installation with people, incidents, placements, notes, activity and committed requests, then restarts
- **THEN** neither start creates a team or membership, all prior records keep their identity and contents, and old incidents have no team
- **AND** an ordinary new opening with a team label stays unassigned and no team administration call is available even to an admin

#### Scenario: TA5 One role per person and team
- **WHEN** a fixture tries a duplicate team key, a second role for one person in that team, a team admin role, an unknown person or a nonexistent team for membership or incident assignment
- **THEN** each attempt fails without replacing a valid grant, and one person can have different roles in two teams with identical display names
