## ADDED Requirements

### Requirement: Authorize stored candidates before selection

The simulator SHALL restrict stored keys to readable candidates before applying disposition preference, decoding evidence or evaluating rules. Use the current matching alert when present, otherwise the stored event label. Only admins may inspect internal notices. All existing selection, diagnostics and preview rules apply only after authorization. Incident membership informs access alone, never the simulation or correlation prediction.

#### Scenario: TR26 Alert over event
- **WHEN** a stored event label conflicts with the matching alert or that alert has a null key and a different old label
- **THEN** the current alert decision wins, including resolved alerts and crossed past teams, and a null alert key never falls back to the event

#### Scenario: TR27 Event only
- **WHEN** no alert matches and stored canonical labels are missing, unknown or registered, including a different alert with a similar identity
- **THEN** only a registered key restricts the result and an authorized operator gets the original kept member, not the label projection

#### Scenario: TR28 Escaped zero
- **WHEN** the event contains a JSON NUL escape in an unrelated value and literal escaped backslashes before u0000 in a label
- **THEN** the true escape does not break lookup, the literal key still matches exactly, and stored bytes and the authorized decoded result stay unchanged

#### Scenario: TR29 Disposition order
- **WHEN** ready, late or future_dated candidates share a key and the preferred row is hidden
- **THEN** the first readable row in that order wins, an explicit hidden disposition returns event_not_found on eventId and no hidden candidate influences a pin or trace

#### Scenario: TR30 No diagnostic oracle
- **WHEN** a hidden key has missing raw evidence, an unreadable pin or ambiguous members, or would trigger a matcher query
- **THEN** the complete result matches an absent key with the same options, with no raw or pin read, sibling data, diagnostic, query, evaluation or trace, while a visible control retains its normal outcome

#### Scenario: TR31 Internal notices
- **WHEN** the registry is empty and an installation operator and admin request a Correlia-origin notice
- **THEN** the operator gets event_not_found as for absence and the admin still gets raw_unavailable because no sender row exists

#### Scenario: TR32 Unchanged input boundary
- **WHEN** a viewer with a team operator role supplies a broken draft and an installation operator submits a pasted event, invalid key or invalid draft syntax
- **THEN** the viewer is refused before validation and the operator retains the existing input-only validation and pasted simulation without stored-event access
