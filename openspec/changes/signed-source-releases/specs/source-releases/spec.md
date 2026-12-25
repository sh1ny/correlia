# Source releases

## Purpose

Operators can verify the exact source that passed release checks before they build it. The owner controls which versions become public.

## ADDED Requirements

### Requirement: One reviewed source distribution
A release SHALL have one product version from `VERSION`, reviewed changes for that version, tag `v<version>` at the approved commit and exactly two uploaded assets, `correlia-<version>-source.tar.gz` and `SHA256SUMS`. The archive SHALL include the production build inputs, licences and notices. No compiled Correlia server, image, dependency cache, developer skills or private installation files may ship.

#### Scenario: SR1 Prepare an identifiable archive
- **WHEN** a release is prepared from an eligible commit
- **THEN** the archive expands under one versioned directory with that version, executable setup, both build and runtime inputs, the Elastic License and the third-party notices
- **AND** the checksum file contains one SHA-256 entry naming that archive

#### Scenario: SR2 Refuse invalid inputs
- **WHEN** the version is malformed, the matching changes are absent or empty, a required input is missing or private or compiled output would be included
- **THEN** preparation fails before approval and identifies the failing input without printing private values

### Requirement: Approve the checked bytes
Only a manual run for `sh1ny/correlia` on verified `main` SHALL publish. It MUST present the commit, version and both SHA-256 values after both native checks pass. Only the publishing job may write or request GitHub signatures, and only after the owner approves that run. It SHALL use the checked files without rebuilding them.

#### Scenario: SR3 Approve one run
- **WHEN** the owner approves the displayed commit, version and hashes for a successful pair of native archive checks
- **THEN** the publisher accepts only those two files for that commit and version, and signs both through GitHub without a project signing key

#### Scenario: SR4 Reject stale or ineligible work
- **WHEN** the repository, event, branch, dispatch SHA, current head, successful main push verification or approval does not match, including a change while waiting for approval
- **THEN** the run cannot sign, create a draft or publish

#### Scenario: SR5 Reject an incomplete or substituted candidate
- **WHEN** a native proof is missing or failed, the CPUs report different plugin locks, or either file differs from the hashes presented to the owner
- **THEN** no signing or release write occurs even if the two downloaded files agree with each other

### Requirement: Publish a complete version once
The publisher SHALL make a complete immutable release public in one transition after verifying both uploaded assets. A published version SHALL never be reused. It MUST leave Python's `v1.0` unchanged. The public rehearsal `0.1.0-rc.1` needs its own approval and MUST NOT be latest. The first stable release `0.1.0` requires part 7 and separate approval.

#### Scenario: SR6 Publish a release or rehearsal
- **WHEN** both signed assets in the draft match the approved names, sizes and digests and the target still matches
- **THEN** the tag resolves to the approved SHA and both assets become public together with the reviewed notes, immutable and verifiable as one release
- **AND** a rehearsal is marked prerelease and cannot authorize the stable version

#### Scenario: SR7 Fail before publication
- **WHEN** an upload fails, an unexpected asset appears, a digest differs or the run stops before publication
- **THEN** no partial release becomes public and the workflow never publishes that draft on retry
- **AND** after confirming it never went public, removing just that draft and confirming no tag remains, the owner can start a fresh run for that version with new approval

#### Scenario: SR8 Refuse collisions and uncertain outcomes
- **WHEN** a tag, release or outstanding draft already exists, another dispatch overlaps, or the publisher loses the final response
- **THEN** no job replaces assets, moves a tag or repeats a publication blindly. The owner must establish the outcome before another attempt. A public release consumes the version even if subsequently deleted.

### Requirement: Verify before extraction
An operator SHALL be able to check release membership, repository, signing workflow, source revision and file integrity before extracting any source, without trusting a checksum from the same download alone.

#### Scenario: SR9 Verify both downloads
- **WHEN** the operator downloads the two named assets for the requested immutable release
- **THEN** GitHub verification binds both to the requested tag and the release workflow on the approved main commit, and the archive matches `SHA256SUMS`

#### Scenario: SR10 Refuse a different download
- **WHEN** bytes change, a different tag, repository, workflow or revision signed the files, or someone substitutes an automatic source snapshot
- **THEN** verification fails before the operator runs any code from the archive
