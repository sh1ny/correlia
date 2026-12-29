## MODIFIED Requirements

### Requirement: Set a member's role

`teams.setMember(key,email,role)` SHALL require a string and return no value on success. Use the same mailbox as `people.invite`. Set exactly `viewer` or `operator`. Only `remove` clears membership. Repeating the current state succeeds. Never invite, change installation rights or grant team administration. Unknown teams give `unknownTeam`, malformed mailboxes `invalidEmail`, unknown or inactive people `notFound` and other strings `invalidRole`. Refusal changes nothing.

#### Scenario: TM6 Set and clear
- **WHEN** an admin sets viewer twice using differently cased addresses, changes to operator, then removes the role twice
- **THEN** the same person has one grant, then the new grant, then none, with no change to other teams or the installation role
- **AND** a grant to an admin has no limiting effect but counts after demotion

#### Scenario: TM7 No implicit invitation
- **WHEN** an admin uses an absent team, an invalid email, an unknown or removed person even for removal, or the role `admin` or `incidentOperator`
- **THEN** each request gives the corresponding refusal and preserves all people and grants

#### Scenario: TM10 No accidental removal
- **WHEN** an admin posts a valid key and member email without `role`, with only `rol`, or with `role` set to null
- **THEN** each response is HTTP 400 with the text `Missing required query parameter: role` and the member keeps the same role
- **AND** an unknown string such as `Remove` gives HTTP 400 with `TeamException` reason `invalidRole` and leaves the role unchanged

#### Scenario: TM11 Login before decoding, admin before business checks
- **WHEN** an anonymous caller and a signed-in non-admin each send a missing or null role
- **THEN** the first gets HTTP 401 and the second gets the same missing-parameter response as an admin, without revealing whether the team or person exists
- **AND** for either `remove` or an unknown string the non-admin gets HTTP 400 with `notAdmin` and no membership changes

#### Scenario: TM12 Explicit removal in the admin example
- **WHEN** an admin enters a missing, misspelled, null or unknown role before a valid removal in the same script session
- **THEN** the script refuses the bad line locally, sends neither edit and signs out with the membership intact
- **AND** in a new session the exact string `remove` succeeds and removes only that membership
