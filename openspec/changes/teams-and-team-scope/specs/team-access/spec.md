# Spec Delta

## MODIFIED Requirements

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
