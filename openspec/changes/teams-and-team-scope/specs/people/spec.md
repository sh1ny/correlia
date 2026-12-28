# Spec Delta

## MODIFIED Requirements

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

