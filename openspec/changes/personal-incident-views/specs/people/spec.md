## ADDED Requirements

### Requirement: Remove personal incident views with the account

Account removal SHALL delete that person's saved incident views in the removal transaction. Reinviting the same person SHALL NOT restore them. A role edit or ordinary sign-out SHALL NOT delete them.

#### Scenario: PV9 Removal and return
- **WHEN** a person changes roles, signs out, faces a refused or rolled back removal, then is removed and invited again
- **THEN** the views survive all but the committed removal. The returning person has none and another account keeps its views

#### Scenario: PV10 Removal during a save
- **WHEN** a write overlaps removal in either lock order, including a delayed old session after reinvitation
- **THEN** a committed earlier write disappears with removal. An inactive account or revoked old session cannot write after removal
