# Source releases

## ADDED Requirements

### Requirement: Allow for delayed release signatures
After publishing once, the job SHALL allow a bounded wait for GitHub's release attestation. It MUST NOT report success unless signature verification succeeds. It MUST NOT repeat a release write, retry a failed verification or treat any other lookup failure as an absent attestation.

#### Scenario: SD15 Signature arrives late
- **WHEN** GitHub initially has no release attestation and then makes it available within the wait
- **THEN** the job verifies the published tag once and succeeds if the signature is valid

#### Scenario: SD16 Signature never arrives
- **WHEN** the attestation remains absent through the last lookup
- **THEN** the job fails with a diagnostic and leaves the public version untouched

#### Scenario: SD17 Other failures
- **WHEN** the lookup fails for another reason or verification of an available signature fails
- **THEN** the job reports the failure immediately without another attempt or write
