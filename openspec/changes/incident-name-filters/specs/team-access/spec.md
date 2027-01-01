## ADDED Requirements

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
