# source-releases Specification

## Purpose
Operators can check the same source that passed release CI before they build it. The owner chooses each public version.

## Requirements

### Requirement: One reviewed source distribution
A release SHALL have one product version from `VERSION`, reviewed changes, tag `v<version>` at the approved commit and exactly two uploaded assets: `correlia-<version>-source.tar.gz` and `SHA256SUMS`. The archive MUST include the production build inputs, licences and notices. No compiled Correlia server, image, dependency cache, developer skills or private installation files may ship.

#### Scenario: SR1 Prepare an identifiable archive
- **WHEN** CI exports the reviewed commit
- **THEN** one versioned directory contains the matching Compose tag, executable setup, source and notices, without untracked files or excluded trees
- **AND** the checksum file contains one SHA-256 entry naming that archive

#### Scenario: SR2 Refuse inconsistent metadata
- **WHEN** the version is malformed, the default image tag differs or matching changes are absent or empty
- **THEN** preparation fails before approval

### Requirement: Approve the checked bytes
Only a manual run on `main` in `sh1ny/correlia` SHALL publish. It MUST run full CI on its own commit, show the owner the version, commit and both SHA-256 values, and require the owner's approval for that run. Only the publisher may write. It SHALL use that run's checked files without rebuilding them.

#### Scenario: SR3 Approve one run
- **WHEN** all required checks pass and the owner approves the displayed commit, version and hashes
- **THEN** only the protected publishing job can create the release and its tag at that commit

#### Scenario: SR4 No approval or incomplete proof
- **WHEN** a run selects another ref, lacks the owner's approval, fails a required check or loses its source artifact
- **THEN** no release is published

### Requirement: Publish a complete version once
The publisher SHALL publish both files together in one immutable GitHub release. Public versions SHALL never be reused. Leave Python's `v1.0` unchanged. The optional public `0.1.0-rc.1` rehearsal needs its own approval and MUST NOT be latest. The first stable release `0.1.0` requires part 7 and separate approval.

#### Scenario: SR6 Publish a release or rehearsal
- **WHEN** the publisher finishes uploading both files to a private draft and publishes it
- **THEN** GitHub signs the release tag, commit and assets, locks the tag and assets, and displays the reviewed notes
- **AND** a rehearsal is a prerelease, never approval for stable

#### Scenario: SR7 Fail before publication
- **WHEN** an upload fails before publication
- **THEN** no partial release is public and the owner can retry that version with fresh approval after confirming the draft never went public, deleting only that draft and confirming no tag exists

#### Scenario: SR8 Refuse collisions and uncertain outcomes
- **WHEN** a tag or draft already exists, dispatches overlap or the publisher loses the final response
- **THEN** no run replaces assets, moves a tag or retries publication blindly. The owner checks the outcome. A public release consumes the version even if deleted.

### Requirement: Verify before extraction
An operator SHALL be able to verify the two downloads against the requested signed GitHub release before running anything from the archive.

#### Scenario: SR9 Verify both downloads
- **WHEN** the operator verifies `SHA256SUMS` for the requested repository and tag and checks the named archive against it
- **THEN** the release signature and the archive checksum both verify

#### Scenario: SR10 Refuse a different download
- **WHEN** someone substitutes the checksum file or the archive, including an automatic snapshot
- **THEN** signature verification or the checksum check fails before extraction

### Requirement: Allow for delayed release signatures
After publishing once, the job SHALL repeat the signature verification for a limited time until it succeeds. It MUST NOT report success unless verification succeeds. It MUST NOT repeat a release write.

#### Scenario: SD15 Signature arrives late
- **WHEN** verification fails at first and then succeeds within the limit
- **THEN** the job succeeds without another release write

#### Scenario: SD16 Verification never succeeds
- **WHEN** every attempt fails, for whatever reason
- **THEN** the job fails with the last error and leaves the public version untouched
