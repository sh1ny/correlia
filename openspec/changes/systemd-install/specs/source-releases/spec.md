# Source releases

## ADDED Requirements

### Requirement: Allow for delayed release signatures
After publishing once, the job SHALL repeat the signature verification for a limited time until it succeeds. It MUST NOT report success unless verification succeeds. It MUST NOT repeat a release write.

#### Scenario: SD15 Signature arrives late
- **WHEN** verification fails at first and then succeeds within the limit
- **THEN** the job succeeds without another release write

#### Scenario: SD16 Verification never succeeds
- **WHEN** every attempt fails, for whatever reason
- **THEN** the job fails with the last error and leaves the public version untouched
