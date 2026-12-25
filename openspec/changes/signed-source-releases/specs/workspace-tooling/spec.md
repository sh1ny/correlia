# Source-only packaging checks

## MODIFIED Requirements

### Requirement: Native Linux image proof
The packaging check SHALL build the same source archive outside Git on native Linux x86-64 and arm64. Each run SHALL use only its own isolated services, private files and volumes. `Linux verification` SHALL require both native results, identical installed plugin locks, the source build and both supported x86-64 Engine/Compose checks. No CI download, registry or shared build cache SHALL offer a compiled Correlia server.

#### Scenario: LI9 Prove sign-in and delivery on both CPUs
- **WHEN** both native jobs verify and unpack the same archive with their own PostgreSQL 16, JetStream and private demo inbox
- **THEN** each job serves the console, rejects a wrong code, accepts a mailed code backed by an Argon2id hash, reads the signed-in person and proves delivery of the matching alert through the installed output
- **AND** each job checks both compiled bind choices, publishes only the two loopback ports for the Compose launch and none for the local launch, and neither uses a host database or broker, uploads runtime secrets or leaves its test resources behind on normal completion

#### Scenario: LI10 An incomplete proof blocks the gate
- **WHEN** either required native job fails, skips, is cancelled while the gate is active or supplies no successful verification output
- **THEN** the gate names the missing or failed prerequisite and cannot report success even if both supported Docker pairs passed

#### Scenario: SR13 Share source only
- **WHEN** packaging jobs exchange files on a public pull request, push or manual run
- **THEN** the only packaging download contains source and its checksum, and neither a runner filesystem nor Docker build output is exported for reuse by another job

#### Scenario: SR14 Detect different inputs or outputs
- **WHEN** a job receives a different archive or the two native builds disagree on the canonical plugin lock
- **THEN** the job rejects the wrong archive before extraction or the gate refuses the divergent locks, respectively
