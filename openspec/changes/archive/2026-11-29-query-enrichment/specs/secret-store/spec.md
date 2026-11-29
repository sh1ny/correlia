# Secret store delta

## ADDED Requirements

### Requirement: Query bearer material stays keyed and private

Query bearer references SHALL use byte-object secret imports and immutable encrypted records with keyed commitments. Correlia SHALL send a bearer only over verified HTTPS to its configured destination. It SHALL check for credential echoes in the decoded value a query action reads, before recording a label or trace. Fixed diagnostic text and unused response fields SHALL NOT be treated as credential echoes.

#### Scenario: Query secret survives restart and publication changes
- **WHEN** the operator imports a bearer, restarts without the import file, and later rotates the active target to a different bearer reference while work remains pinned to the first one
- **THEN** the first pinned work sends the first bearer, new work sends the new bearer, and public snapshots contain references and keyed commitments rather than either bearer value

#### Scenario: Decoded credential echo is never staged
- **WHEN** the query target's decoded sample value contains the configured credential, including when JSON escapes obscure the echo in the HTTP bytes
- **THEN** the rule fails with a fixed credential-echo code before a label or trace can include that value, and it leaves no effects from earlier actions in the same patch

#### Scenario: Unused response fields are not echoed
- **WHEN** an ignored metric label or upstream warning contains the credential but the decoded value used for the label does not
- **THEN** the action can apply the valid value without copying the unused field or warning to any state or diagnostic

### Requirement: Query bearers join the historical reuse inventory

A query bearer SHALL follow the stream-password two-way reuse invariant for every bare SHA-256 commitment. Reusing the same bytes SHALL fail regardless of reference, publication order or later removal. Correlia SHALL NOT activate a query bearer until the historical reuse inventory is complete.

#### Scenario: Distinct keyed bearer activates
- **WHEN** reuse inventory is complete and the new bearer differs from every bare-commitment secret
- **THEN** publication succeeds and only a keyed reuse digest represents its bytes in the inventory

#### Scenario: Historical bare commitment prevents bearer reuse
- **WHEN** a query bearer has the same bytes as a removed source credential, an earlier signing key or a legacy bare plugin commitment
- **THEN** publication fails with a fixed reuse error and leaves both the active snapshot and secret records unchanged

#### Scenario: Removed bearer still prevents a bare commitment
- **WHEN** a bearer is removed and a later revision tries to publish a bare-commitment secret with the same bytes
- **THEN** the later publication fails without adding the bare digest or activating the revision

#### Scenario: Same-publication conflict and pending backfill
- **WHEN** a publication declares both a bearer and a bare-commitment secret with equal bytes, or tries to activate a bearer before backfill finishes
- **THEN** activation is refused with a fixed reuse or inventory-pending code, respectively, and no new snapshot commits

## MODIFIED Requirements

### Requirement: Only this release or newer publishes after the upgrade

The database SHALL refuse publication by a release older than its current publisher version. Schema step 0005 SHALL install the publisher fence and record the original reuse backfill boundaries in one transaction holding the publication lock. The query bearer cutover SHALL raise the fence to publisher version 3 under the same lock, without resetting the reuse inventory, boundaries or progress.

#### Scenario: Publication in flight at the cutover
- **WHEN** a pre-inventory process holds the publication lock with its snapshot inserted but not committed as schema step 0005 starts
- **THEN** the step waits for it, the older snapshot is within the recorded boundary and its digests are backfilled, and no later publication by the pre-inventory process commits

#### Scenario: Older process publishes after the upgrade
- **WHEN** after the schema step an older-release `api` process tries to activate a revision adding a source credential
- **THEN** the database refuses it, no snapshot or commitment is written, and the active revision is unchanged

#### Scenario: Rollback after a password was published
- **WHEN** a stream password is published and a process of the previous release then starts with a new configuration revision
- **THEN** its publication is refused, and the password's bytes never appear under a bare commitment

#### Scenario: Version 2 publication in flight at the query cutover
- **WHEN** a version 2 publication that adds a bare credential holds the publication lock while the query cutover starts
- **THEN** the cutover waits for that publication, its reuse evidence is available before a version 3 publisher can activate a bearer, and subsequent version 2 publications are refused

#### Scenario: Version 2 publisher cannot ignore bearer reuse
- **WHEN** a query bearer is published, and a version 2 publisher that does not know about query bearers tries to activate any new revision
- **THEN** the database refuses the publication and no snapshot, commitment or active pointer changes
