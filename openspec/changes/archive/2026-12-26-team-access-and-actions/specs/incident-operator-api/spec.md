## MODIFIED Requirements

### Requirement: Retried actions have one committed result

Every mutation SHALL require a caller-chosen UUID scoped to the verified actor. After current access to the submitted incidents passes, the same key and inputs SHALL return the original committed result even if versions later change. An authorized caller using a committed key with different inputs SHALL return `idempotency_conflict`. A failed attempt SHALL leave the key available for retry. The result SHALL commit with the action and its intents.

#### Scenario: Lost replies do not repeat actions
- **WHEN** callers who retain operator rights lose the replies to a close, merge, split and note addition and resend those same requests after later incident changes
- **THEN** the original versions and any new incident or note IDs are returned without another state change, note, ledger entry, crossing work item or delivery intent

#### Scenario: Concurrent use of the same key
- **WHEN** two authenticated requests for the same actor and key arrive through separate connections, both with the same inputs
- **THEN** they return the same committed result, or the waiting call can retry after a transient refusal, and only one action commits

#### Scenario: Reusing a committed key with different inputs
- **WHEN** the same actor with access to the submitted incidents reuses a committed key with a different action, expected version, ID or note text
- **THEN** the call reports `idempotency_conflict` without reading a later result as a new success or changing any state; another actor with the same UUID has its own key

#### Scenario: A refused action does not reserve the key
- **WHEN** a merge cannot queue both sides and the caller retries with the same key once there is room and both versions are still current
- **THEN** the retry commits once; the refused attempt left no result, membership change, ledger entry, crossing work or delivery intent

#### Scenario: I5 Losing access hides a saved result
- **WHEN** a caller loses membership on one side of a committed merge or link, or on the source of a split or note, and retries with the old session and key
- **THEN** the exact request, a valid changed request still naming the hidden side and the missing-ID controls all give `operator_access_denied` if the caller lost their last operator right, otherwise `not_found`
- **AND** neither result reveals a saved reply or a conflict, even under storage pressure
- **AND** viewer rights alone on every named incident give `operator_access_denied`, and restoring operator rights returns the original reply without repeating the action

#### Scenario: I6 Changed request names only accessible incidents
- **WHEN** the person reuses that key for other incidents they may operate on, even after losing access to an incident named by the original action
- **THEN** the only result is `idempotency_conflict` without the original targets, versions or note identifiers
- **AND** reversing the sides of an otherwise identical authorized link with the corresponding versions returns the original reply

### Requirement: Shared storage limits all new operator mutations

With a disk budget configured, a new admitted mutation SHALL return `storage_capacity` if the shared refreshed sample is at or above the watermark. Check current access before looking up a receipt or sampling storage. For an admitted request check the committed receipt before storage and storage before incident state. A missing ID SHALL never authorize a later write. A refusal SHALL leave no action data or receipt. Authorized reads and committed replays SHALL still work. With no budget, the check SHALL NOT refuse writes. Sampling can allow a small overshoot; publishing actions still settle their delivery bytes.

#### Scenario: Shared storage refusal does not inspect incidents
- **WHEN** the shared sample reaches the watermark and an operator submits a new mutation on an incident they may operate, including with no subscribers or a stale version
- **THEN** the call reports `storage_capacity` without changing incidents, memberships, links, notes, receipts, ledger, crossing work or deliveries
- **AND** a missing ID gives `not_found` instead, even on an installation without teams or with changed inputs under a saved key
- **AND** without a disk budget, the same sample does not block a valid retry, and a stale version is reported normally

#### Scenario: Receipts and private note reads work at the storage limit
- **WHEN** the storage budget is full and a caller authorized on all submitted incidents repeats a committed request, reuses its key with different inputs, or reads its notes
- **THEN** the exact replay returns the original result, changed inputs return `idempotency_conflict`, and note reads still succeed without another write

#### Scenario: I7 A full store cannot reveal a hidden incident
- **WHEN** storage is full and a person with operator rights somewhere sends valid mutations with fresh keys for a hidden incident, a missing incident, one they may only view and one they may act on with a stale version
- **THEN** the respective codes are `not_found`, `not_found`, `operator_access_denied` and `storage_capacity`, with no new receipt or action effect
- **AND** clearing the pressure leaves the first three codes unchanged and allows the last request to report `stale_version`
- **AND** a person with no operator rights anywhere gets `operator_access_denied` for all four requests at either storage level

#### Scenario: I8 A duplicate waits during sampling
- **WHEN** an authorized duplicate misses the first receipt lookup and the original commits while the duplicate waits for a full storage sample
- **THEN** the duplicate returns the saved result, not a storage refusal, and only one action commits

### Requirement: Authorize incident calls by current person

All eight `incidentOperator` calls SHALL require a valid session and an active person on a ready `api` or `all` process under the existing network rules. They SHALL require operator rights on every named incident, including for private notes, retries and continuations. Only the person's stable ID supplies the actor, distinct from every former machine. No address, client-supplied actor, role claim or machine credential grants permission or supplies attribution.

A person with no operator rights anywhere SHALL get `operator_access_denied` before any target lookup or input error. For everyone else, malformed input SHALL give `invalid_input` without target lookup. Valid input naming any missing or unreadable incident SHALL give `not_found` before any receipt or storage check, even if another side is read-only. Otherwise insufficient rights SHALL give `operator_access_denied`. Refusals SHALL NOT disclose the side, IDs, versions, state, note metadata, submitted text or database details.

#### Scenario: I1 The person takes responsibility
- **WHEN** a person with operator rights on all named incidents acknowledges an open incident, adds a note, reads notes and performs the other five actions with valid inputs, even with a false actor in the request
- **THEN** each call succeeds and all new owners, authors, closing actors, activity and receipts identify that person, not their address or the supplied actor

#### Scenario: I2 Denial precedes lookup
- **WHEN** a caller tries each action and note read anonymously, as a viewer with no operator rights anywhere, after removal or with only a source or retired operator credential, or a signed-in operator calls outside the process, readiness or network boundary
- **THEN** access fails for both known and unknown incidents, without protected data, note counts, action results or changes to incident, history, receipt or delivery state

#### Scenario: I3 A retry needs current authority
- **WHEN** an admin demotes an operator to viewer after a committed action on an unassigned incident and the same session retries the action, requests notes or tries a new action
- **THEN** all three are denied, including the saved result, and promoting the viewer again allows the same session to retrieve the committed result once more

#### Scenario: I4 People and machines never share receipts
- **WHEN** an incident has a machine owner, note, activity and committed request and a person sends that request with its now stale version
- **THEN** the person gets `stale_version`, not the saved result or a key conflict, and the original owner, note author, activity and receipt remain unchanged
- **AND** with a current version the same UUID is available to that person, whose next authorized session can replay the new result but another person cannot

#### Scenario: I9 Hidden, absent and readable controls
- **WHEN** a signed-in outsider calls each of the eight methods against a hidden incident and a missing ID with otherwise identical input, including stale versions, closed incidents, invalid fields, an inactive split member and note continuations
- **THEN** each pair has the same HTTP status and response body, with no action effect or saved result
- **AND** both replies give `operator_access_denied` without operator rights anywhere, otherwise `not_found` for valid input or `invalid_input` for malformed input
- **AND** an authorized control reaches the normal input, state or success result

#### Scenario: I10 Both sides before either state
- **WHEN** a caller submits a merge or link with a read-only side and a hidden or missing side, in either order, even with a stale version or an incompatible pair
- **THEN** callers with operator rights elsewhere get `not_found` and callers with no operator rights anywhere get `operator_access_denied`, without identifying a side even at capacity, and neither incident changes
- **AND** a readable pair with only one operable side gives `operator_access_denied` before state checks

#### Scenario: I11 Private pages require current parent rights
- **WHEN** the caller requests the next page after losing operator rights on the parent, including a closed or merged source
- **THEN** a read-only parent gives `operator_access_denied`. A hidden and a missing parent both give `not_found` if the caller can still operate elsewhere, otherwise `operator_access_denied`
- **AND** no refusal reveals text, authors, versions, count or cursor, even to someone who can operate the merge target
- **AND** an authorized empty page succeeds and a later grant allows paging the original parent's notes again

## ADDED Requirements

### Requirement: Team ownership of manual moves

A merge SHALL move active members to the chosen target without changing either incident's team or moving notes. A split SHALL require rights on its source before checking the selected member and give the child the source's team, including no team. A link SHALL leave both assignments intact. The existing tenant, rule, state, version and delivery constraints still apply.

#### Scenario: I13 Two authorized teams
- **WHEN** an operator of both teams links and merges otherwise compatible incidents in different teams
- **THEN** the link leaves both teams unchanged, the target keeps its team and gains the active members, and the closed source retains its team and notes

#### Scenario: I14 Split inherits the source
- **WHEN** an operator splits a firing member from a team incident and from an unassigned incident
- **THEN** the first child belongs to the source team and the second is unassigned, even if the alerts have different labels
- **AND** the parent's notes stay there and the child immediately requires the corresponding operator rights
