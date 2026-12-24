## REMOVED Requirements

### Requirement: Authenticate incident operators separately
**Reason**: A shared machine credential cannot identify the person acting or enforce their current role.
**Migration**: Sign in by email as an operator or admin and use the module session for incident calls. Remove the incident credential file setting.

## ADDED Requirements

### Requirement: Authorize incident calls by current person

All eight `incidentOperator` calls SHALL require a valid session and an active operator or admin on a ready local API or all process. The server SHALL read the current person and role before looking up an incident, receipt or note. It SHALL use only the person's stable ID as the actor, distinct from every former machine. No address, client-supplied actor, role claim or machine credential grants permission or supplies attribution.

#### Scenario: I1 The person takes responsibility
- **WHEN** an operator or admin acknowledges an open incident, adds a note, reads notes and performs the other five actions with valid inputs, even with a false actor in the request
- **THEN** each call succeeds and all new owners, authors, closing actors, activity and receipts identify that person, not their address or the supplied actor

#### Scenario: I2 Denial precedes lookup
- **WHEN** a caller tries each action and note read anonymously, as a viewer, after removal or with only a source or retired operator credential, or a signed-in operator calls outside the ready local API or all boundary
- **THEN** access fails for both known and unknown incidents, without protected data, note counts, action results or changes to incident, history, receipt or delivery state

#### Scenario: I3 A retry needs current authority
- **WHEN** an admin demotes an operator to viewer after a committed action and the same session retries the action, requests notes or tries a new action
- **THEN** all three are denied, including the saved result, and promoting the viewer again allows the same session to retrieve the committed result once more

#### Scenario: I4 People and machines never share receipts
- **WHEN** an incident has a machine owner, note, activity and committed request and a person sends that request with its now stale version
- **THEN** the person gets `stale_version`, not the saved result or a key conflict, and the original owner, note author, activity and receipt remain unchanged
- **AND** with a current version the same UUID is available to that person, whose next authorized session can replay the new result but another person cannot

## MODIFIED Requirements

### Requirement: One versioned action per call

The API SHALL accept one merge, split, link, acknowledge, unacknowledge, close or add-note action per mutation call. It SHALL require the version seen for each existing incident named by the action. It SHALL return the IDs and versions at commit. Acknowledgement SHALL claim for the caller; unacknowledgement SHALL clear ownership. Errors SHALL use stable codes without exposing SQL or supplied text.

#### Scenario: Another operator claims ownership
- **WHEN** two signed-in operators acknowledge the same open incident in turn using the current version, then the second unacknowledges it
- **THEN** the owner changes to the first, then the second, then none; status and membership are unchanged, and each action has one ledger entry with its actor and time and no output intent

#### Scenario: A stale side prevents the entire action
- **WHEN** one incident's version changed after the caller read it, and the caller attempts a merge or link with that version and a current version for the other incident
- **THEN** the call reports `stale_version` and leaves both incidents, links, notes, ledger and outbox unchanged

#### Scenario: Invalid action parameters are refused
- **WHEN** an authorized caller gives a malformed ID, version or request key, or names the same incident twice in a pair
- **THEN** the request reports `invalid_input` and writes nothing

#### Scenario: Missing and closed incidents produce specific results
- **WHEN** an authorized caller acknowledges a missing incident, acknowledges a closed incident, or closes an already closed incident with a new request key
- **THEN** the calls report `not_found`, `incident_closed` and `already_closed`, respectively, and write nothing, including when a closed incident's version is stale

### Requirement: Notes are private and append-only

Incident operators SHALL be able to append and page through plain-text notes on open, resolved and closed incidents, including merged incidents. Each note SHALL hold its author and time and be at most 4,096 UTF-8 bytes. The protected note read SHALL be the only API that returns note text. Empty text, NUL, malformed Unicode and oversize text SHALL be refused without a note or ledger entry.

#### Scenario: Private notes stay with their incident
- **WHEN** an operator adds notes before and after the incident is merged, then pages through notes using the protected API
- **THEN** the original incident's page returns both notes in order with author and time, the target has neither, and the note text is absent from the general feed, incident snapshots, outputs and logs

#### Scenario: Exact byte bound and invalid text
- **WHEN** a caller sends valid text of exactly 4,096 UTF-8 bytes and then an empty, NUL-containing, malformed or oversized note under a different key
- **THEN** only the exact-fit text is stored; each invalid input reports a sanitized refusal without echoing any text or writing a ledger entry

#### Scenario: Note paging and denied reads
- **WHEN** an incident has more notes than one requested page and a second caller without operator access tries to read it
- **THEN** an authorized reader following the next cursor sees each note once, while the other caller receives no text, authors or note count

#### Scenario: Invalid note list parameters do not expose notes
- **WHEN** an authorized caller supplies a malformed cursor or a page limit outside 1 to 100, or requests a valid page for an unknown incident
- **THEN** the call reports `invalid_input` or `not_found`, respectively, without returning any note text or count
