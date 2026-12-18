# incident-operator-api

## MODIFIED Requirements

### Requirement: Authenticate incident operators separately

Only a ready API or all process SHALL serve incident calls. A caller SHALL be a signed-in person with the operator or admin role, or a machine with a credential from the private incident credential file. A request with an `Authorization` header SHALL be judged only as a machine; a request without one SHALL be judged as a person (method-access). Dead-letter credentials SHALL NOT grant incident access. The actor SHALL be the verified person or machine, never a request field. A machine credential that is unknown, repeated or malformed SHALL receive `operator_access_denied` without querying incident state. A request with neither a credential nor a session SHALL be answered as signed out (HTTP 401) without querying incident state.

#### Scenario: An incident credential identifies the actor
- **WHEN** a caller uses a valid incident machine credential on a ready API process and acknowledges an open incident
- **THEN** the action succeeds, and the owner and ledger actor are the machine name associated with that credential

#### Scenario: Access is denied before incident lookup
- **WHEN** a caller sends an invalid or repeated bearer header, a dead-letter credential, a valid credential on an unready or worker-only process, or a bearer header while the incident credential file is not configured, each with and without a valid operator's session cookie
- **THEN** the call reports `operator_access_denied` whether or not its incident exists and writes nothing
- **AND** a caller with neither a credential nor a session gets HTTP 401 whether or not its incident exists, and nothing is written

#### Scenario: Bad credential configuration fails closed
- **WHEN** startup reads a malformed, nonprivate or oversized incident credential file, or a token digest appears in both that file and the dead-letter credential file
- **THEN** no incident mutation or note read by a machine is enabled, and startup reports the configuration error without exposing any digest or token

#### Scenario: IO1 a signed-in operator acts as themselves
- **WHEN** a signed-in operator acknowledges an open incident, adds a note and reads the notes
- **THEN** the owner, the ledger actor and the note author are that person, and the console shows their name or address marked as a person, while a machine actor is marked as a machine

#### Scenario: IO2 a signed-in viewer is refused
- **WHEN** a signed-in viewer acknowledges an incident, adds a note or reads notes, for an incident that exists and one that does not
- **THEN** every call is answered forbidden in the same way and writes nothing

#### Scenario: IO3 a person's request keys are their own
- **WHEN** a person and a machine use the same request UUID for different actions
- **THEN** each commits its own action, and neither replays the other's result

### Requirement: Retried actions have one committed result

Every mutation SHALL require a caller-chosen UUID scoped to the verified actor. The same key and inputs SHALL return the original committed result even if versions later change. Using a committed key with different inputs SHALL return `idempotency_conflict`. A failed attempt SHALL leave the key available for retry. The result SHALL commit with the action and its intents. The incidents a request names SHALL be checked against the caller's resource scope before any receipt lookup or storage sample, and an uncovered one SHALL answer `not_found`. On every path that reaches a committed receipt (the first lookup, the lookup after a full storage sample and the insert conflict), the incidents the stored result names SHALL be checked against the scope before the result is replayed or compared; any uncovered one SHALL answer `not_found`, whether or not the inputs match.

#### Scenario: Lost replies do not repeat actions
- **WHEN** callers lose the replies to a close, merge, split and note addition and resend those same requests after later incident changes
- **THEN** the original versions and any new incident or note IDs are returned without another state change, note, ledger entry, crossing work item or delivery intent

#### Scenario: Concurrent use of the same key
- **WHEN** two authenticated requests for the same actor and key arrive through separate connections, both with the same inputs
- **THEN** they return the same committed result, or the waiting call can retry after a transient refusal, and only one action commits

#### Scenario: Reusing a committed key with different inputs
- **WHEN** the same actor reuses a committed key with a different action, expected version, ID or note text
- **THEN** the call reports `idempotency_conflict` without reading a later result as a new success or changing any state; another actor with the same UUID has its own key

#### Scenario: A refused action does not reserve the key
- **WHEN** a merge cannot queue both sides and the caller retries with the same key once there is room and both versions are still current
- **THEN** the retry commits once; the refused attempt left no result, membership change, ledger entry, crossing work or delivery intent

#### Scenario: IO4 a stored result outside the caller's scope
- **WHEN** a caller committed an action, the access check then gives that caller the scope `none`, and it resends the same key, once with the same inputs and once with changed inputs
- **THEN** both calls answer `not_found`, neither returns the stored result nor `idempotency_conflict`; no incident, receipt, ledger entry or session ending changes, and only the operator's own due last use may be recorded

#### Scenario: IO4b each side of a merge or link
- **WHEN** an operator merged incidents A into B and linked C to D, and a test double then gives a scope holding only A, only B, only C or only D, in separate runs, and the operator resends each request
- **THEN** every resend answers `not_found` and returns no incident id

#### Scenario: IO4c each direction of a split
- **WHEN** an operator split incident S into a new incident N, and a test double gives a scope holding S but not N, and in another run N but not S, and the operator resends the split
- **THEN** both resends answer `not_found` and neither returns N's id

#### Scenario: IO4d a resend at the storage limit
- **WHEN** a disk budget is configured, an operator whose scope, from a test double, holds incident S but not N sends a split of S whose first receipt lookup misses, an independent writer allowed to do so commits the same actor's split of S into N with that key before the second lookup, and the operator's refreshed sample reaches the watermark; once with the same inputs and once with changed inputs; and in control runs the scope holds both S and N
- **THEN** a test hook shows the sample was taken and the second lookup found the receipt; with S only, both requests answer `not_found`, not `storage_capacity`, not the stored result and not `idempotency_conflict`; in the control runs the same inputs return the stored result and changed inputs `idempotency_conflict`

#### Scenario: IO4f an uncovered input under storage pressure
- **WHEN** a disk budget is full, and an operator whose scope leaves out one incident of a merge, a link or a note sends that request, once with a committed receipt for its key and once without
- **THEN** each answers `not_found`, a test hook shows that neither a receipt lookup nor a storage sample ran; no incident, receipt, ledger entry or session ending changes, and only the operator's own due last use may be recorded

#### Scenario: IO4e a conflict on two connections
- **WHEN** a split of S into N with a scope holding both reserves its receipt and pauses, a duplicate with the same actor and key, whose scope from a test double holds S but not N, meets that reservation through the insert conflict, once with the same inputs and once with changed inputs, and the first request then commits; and in control runs the duplicate's scope holds both
- **THEN** a test hook shows the duplicate took the insert-conflict path; with S only it answers `not_found` and returns nothing of the stored result, not `idempotency_conflict`; in the control runs the same inputs return the stored result and changed inputs `idempotency_conflict`; and the first request returns its own result

### Requirement: Shared storage limits all new operator mutations

With a disk budget configured, a new mutation SHALL return `storage_capacity` if the shared refreshed sample is at or above the watermark. Check credentials, input and the scope of the incidents the request names first, then the committed receipt and the scope of its stored result, then storage, and only then incident state. A full sample SHALL be followed by one more receipt lookup, and an insert conflict SHALL read the receipt; each SHALL check the stored result's scope before any replay or `idempotency_conflict`. A refusal SHALL leave no action data or receipt. Committed replays SHALL still work for a caller whose scope covers the stored result, and reads for a caller with the scope `all`; any other caller SHALL get `not_found`. With no budget, the check SHALL NOT refuse writes. Sampling can allow a small overshoot; publishing actions still settle their delivery bytes.

#### Scenario: Shared storage refusal does not inspect incidents
- **WHEN** the shared sample reaches the watermark and an authorized caller submits any new valid mutation, including with no subscribers, a missing incident or a stale version
- **THEN** the call reports `storage_capacity` without changing incidents, memberships, links, notes, receipts, ledger, crossing work or deliveries
- **AND** without a disk budget, the same sample does not block a valid retry, and a stale version is reported normally

#### Scenario: Receipts and private note reads work at the storage limit
- **WHEN** the storage budget is full and a caller with the scope `all` repeats a committed request, reuses its key with different inputs, or reads its notes
- **THEN** the exact replay returns the original result, changed inputs return `idempotency_conflict`, and note reads still succeed without another write beyond the caller's due last use (method-access MA22)

### Requirement: Notes are private and append-only

Incident operators SHALL be able to append and page through plain-text notes on open, resolved and closed incidents, including merged incidents. Each note SHALL hold its author and time and be at most 4,096 UTF-8 bytes. The protected note read SHALL be the only API that returns note text. Empty text, NUL, malformed Unicode and oversize text SHALL be refused without a note or ledger entry.

#### Scenario: Private notes stay with their incident
- **WHEN** an operator adds notes before and after the incident is merged, then pages through notes using the protected API
- **THEN** the original incident's page returns both notes in order with author and time, the target has neither, and the note text is absent from the general feed, incident snapshots, outputs and logs

#### Scenario: Exact byte bound and invalid text
- **WHEN** a caller sends valid text of exactly 4,096 UTF-8 bytes and then an empty, NUL-containing, malformed or oversized note under a different key
- **THEN** only the exact-fit text is stored; each invalid input reports a sanitized refusal without echoing any text or writing a ledger entry

#### Scenario: Note paging and denied reads
- **WHEN** an incident has more notes than one requested page, and a signed-in viewer and a caller with neither a session nor an incident credential each try to read it
- **THEN** an authorized reader following the next cursor sees each note once, while the viewer gets HTTP 403 and the other caller HTTP 401, with no text, authors or note count

#### Scenario: Invalid note list parameters do not expose notes
- **WHEN** an authorized caller supplies a malformed cursor or a page limit outside 1 to 100, or requests a valid page for an unknown incident
- **THEN** the call reports `invalid_input` or `not_found`, respectively, without returning any note text or count
