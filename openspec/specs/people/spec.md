# people Specification

## Purpose
Give invited people one identity and a current role, starting with the installer who claims the first admin.

## Requirements

### Requirement: First admin
The installer SHALL get a one-time token from the server log. The token authorizes an invitation to one address for the first admin. Only the matching emailed code and token together SHALL create and sign in that admin. A successful claim permanently closes setup.

#### Scenario: P1 Claim once
- **WHEN** the installer supplies the logged token and an email address, then submits that token and the code sent to that address
- **THEN** the installer has an admin session and can sign in later with email alone
- **AND** replaying the token after restart cannot invite or sign in another admin

#### Scenario: P2 Incomplete or wrong proof
- **WHEN** someone supplies a wrong token, or tries to finish with another address's code, an expired code, or just the ordinary sign-in flow
- **THEN** no admin or session results, a wrong token sends no mail, and the installer can still complete setup

#### Scenario: P3 Concurrent claims
- **WHEN** two callers finish the same valid first-admin challenge concurrently
- **THEN** exactly one gets a session, one admin exists and setup is closed

### Requirement: Current membership
Only a signed-in current admin SHALL invite an address as viewer, operator or admin, change an installation role or remove a person through the API. Each protected call SHALL identify the person independently of sign-in method and read their current role, ignoring session roles. Signed-in people can read their own email and role. Removal ends access to these calls and cancels outstanding sign-in authority. It keeps the person's record, and inviting that address again restores the same person.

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

### Requirement: Team roles follow the person

Only installation admins may manage memberships. Removing a person SHALL clear all their team roles in the same transaction. An invitation SHALL NOT restore them. An installation role change alone SHALL NOT edit them. A concurrent team edit SHALL require an active target and a current admin when serialized with people changes.

#### Scenario: P10 Removal clears every team role
- **WHEN** an admin changes the installation role of a person who views Red and operates Blue, removes that person and then invites the same address again
- **THEN** the role change leaves both memberships intact, removal clears both and the same person returns with only the new installation role
- **AND** other members keep their roles and the returning person does not regain a Blue receipt or private notes through their former membership

#### Scenario: P11 Failed removal preserves grants
- **WHEN** an admin removal fails before commit or would remove the last admin
- **THEN** the person's active status, memberships, sessions and unused sign-in authority remain intact

#### Scenario: P12 Grant against removal and invitation
- **WHEN** an admin sets a role while another removes the person and invites the address again
- **THEN** a grant ordered before removal disappears, an edit while inactive fails with `notFound`, and only an explicit edit ordered after the invitation can leave a role
- **AND** a first invitation racing an edit either supplies an active target or the edit reports `notFound`

#### Scenario: P13 Admin and target demotion
- **WHEN** two admins edit the same grant and one loses installation admin rights while waiting
- **THEN** the edit ordered after its caller's demotion fails with `notAdmin`, and a target's demotion alone neither blocks a valid edit nor clears a role
- **AND** if both callers remain admins the last serialized edit wins, even when it removes a role

### Requirement: Last admin
Once the first admin exists, at least one active admin SHALL remain. The server SHALL refuse a removal or role change that would leave none, whoever asks for it and however many changes arrive at once. A refused change SHALL alter nobody's role, access or sessions.

#### Scenario: P8 Keep the last admin
- **WHEN** the only active admin removes themselves or takes the viewer or operator role
- **THEN** the server refuses, names the last-admin rule, and that admin's session and role still work
- **AND** once a second active admin exists, the same change succeeds

#### Scenario: P9 Two admins leave at once
- **WHEN** the only two active admins remove or demote each other, or each removes or demotes themselves, at the same moment
- **THEN** exactly one change succeeds and one active admin remains, who can still invite someone

### Requirement: Remove personal incident views with the account

Account removal SHALL delete that person's saved incident views in the removal transaction. Reinviting the same person SHALL NOT restore them. A role edit or ordinary sign-out SHALL NOT delete them.

#### Scenario: PV9 Removal and return
- **WHEN** a person changes roles, signs out, faces a refused or rolled back removal, then is removed and invited again
- **THEN** the views survive all but the committed removal. The returning person has none and another account keeps its views

#### Scenario: PV10 Removal during a save
- **WHEN** a write overlaps removal in either lock order
- **THEN** a committed earlier write disappears with removal. An account that is inactive when the lock is granted cannot write
