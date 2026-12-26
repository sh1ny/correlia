## MODIFIED Requirements

### Requirement: Current membership
Only a signed-in current admin SHALL invite an email address as viewer, operator or admin, change a role or remove a person through the API. Each protected call SHALL identify the person independently of sign-in method and read their current role, ignoring session roles. Signed-in people can read their own email and role. Removal ends access to these calls and cancels outstanding sign-in authority. It keeps the person's record, and inviting that address again restores the same person. This role is installation-wide. Only installation admins may manage memberships. Removal SHALL clear all team roles in the same transaction. An invitation SHALL NOT restore them. An installation role change alone SHALL NOT edit them.

#### Scenario: P4 Manage a person
- **WHEN** an admin invites Sam as viewer and later changes Sam to operator, then admin
- **THEN** Sam sees the same person, email and updated role on each next call without signing in again, and only the admin role allows Sam to invite someone

#### Scenario: P5 No delegated privilege
- **WHEN** an anonymous caller, a viewer, an operator or a demoted admin with an old session attempts each management operation
- **THEN** the server refuses every operation without changing anyone, even if a session reports admin privileges

#### Scenario: P6 Remove and invite again
- **WHEN** an admin removes Sam while Sam has two sessions and an unused code, then invites that address again
- **THEN** neither session nor the old code works after removal or after the new invite, and a fresh code signs Sam in as the same person with the newly assigned role

#### Scenario: P7 One person across sign-in methods
- **WHEN** two test identities linked to the same person ask for the current role after a role change
- **THEN** both resolve to one person and the same new role without copying the role to either identity

#### Scenario: P10 Removal clears every team role
- **WHEN** an admin changes the installation role of a person who views Red and operates Blue, removes that person and then invites the same address again
- **THEN** the role change leaves both memberships intact, removal clears both and the same person returns with only the new installation role
- **AND** other members keep their roles and the returning person does not regain a Blue receipt or private notes through their former membership

#### Scenario: P11 Failed removal preserves grants
- **WHEN** an admin removal fails before commit or would remove the last admin
- **THEN** the person's active status, memberships, sessions and unused sign-in authority remain intact
