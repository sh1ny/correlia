# teams Specification

## Purpose
Let installation admins register a permanent team key and manage who can read and operate that team's incidents.

## Requirements

### Requirement: Register and name a team

`teams.create(key,name)` SHALL register a new key with no members. `teams.rename(key,name)` changes only the display name. Both return `{key,name}`. Both fields are exact Unicode text of 1 to 128 scalar values, neither blank after trimming nor containing C0, DEL or C1 controls. No trimming, folding or normalization on write. Names may repeat. A key SHALL NOT change, be deleted or be reused. Writes take effect in database order.

#### Scenario: TM1 Exact identity
- **WHEN** an admin creates ` Red/% `, `red/%` and canonically distinct spellings with the same name, then renames one twice to the same new name
- **THEN** each result preserves the supplied values, the teams start empty, and only that team's name changes

#### Scenario: TM2 Duplicate create
- **WHEN** two admins create the same key with different names and the winner repeats the request after adding a member
- **THEN** one creation succeeds, both other attempts give `keyTaken`, and neither replaces the winner's name or membership

#### Scenario: TM3 Invalid text
- **WHEN** an admin supplies empty or all-space text, a control, an unpaired surrogate or 129 characters for a key or name
- **THEN** the call refuses `invalidKey` or `invalidName` without a write, but accepts 128 supplementary characters
- **AND** renaming a well-formed absent key gives `unknownTeam`

### Requirement: Find a team by name

`teams.search(prefix)` SHALL return up to 50 `{key,name}` pairs in ascending database-lowercased name order by UTF-8 bytes, then key order. Match the literal start of the lowercased name against the lowercased prefix. A prefix is 0 to 128 Unicode scalars without C0, DEL or C1 controls. An empty prefix gives the first 50 teams. There is no total or continuation. The exact key works in `listMembers` regardless of rank.

#### Scenario: TM4 Narrow a search
- **WHEN** the admin types a mixed-case prefix containing percent, underscore and backslash, then a longer prefix and then one without matches
- **THEN** the response includes only literal matches, the longer prefix narrows them and the final list is empty

#### Scenario: TM5 Search boundary
- **WHEN** 51 teams share a name and an admin searches by that name
- **THEN** the first 50 keys appear in order and the admin can check the last by key
- **AND** an overlong or malformed prefix gives `invalidPrefix`, and an empty one gives the first 50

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

### Requirement: Read a team's members

`teams.listMembers(key,after)` SHALL return `{team:{key,name}, members:[{personId,email,role}], next}` for a registered key, even when empty. Each request gives a fresh page of up to 50 explicit members in ascending person UUID order strictly after the cursor. Start at null. Return the last emitted UUID only if another row exists, otherwise null. A malformed cursor gives `invalidCursor`, an absent team `unknownTeam`. No total or implicit admins.

#### Scenario: TM8 Continue past a removed member
- **WHEN** an admin reads the first 50 of 101 members, removes the fiftieth and follows each returned cursor
- **THEN** the next pages have 50 and one distinct members in order, and only the last lacks a continuation
- **AND** a fresh page reflects current roles and an exact final 50 has no continuation

#### Scenario: TM9 Empty or invalid page
- **WHEN** an admin checks an empty team, a position beyond the end, a malformed UUID and a missing team
- **THEN** the first two return the team with no members and null continuation, and the others give `invalidCursor` and `unknownTeam` respectively
