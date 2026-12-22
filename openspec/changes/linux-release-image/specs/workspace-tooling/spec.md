# Spec Delta

## ADDED Requirements

### Requirement: Native Linux image proof
The evaluation packaging check SHALL also exercise the candidate on native Linux x86-64 and arm64 for the same revision without publishing it. Each run SHALL use only its own isolated services, private files and volumes. `Linux verification` SHALL require both native results as well as the existing evaluation jobs.

#### Scenario: LI9 Prove sign-in and delivery on both CPUs
- **WHEN** both native jobs run with their own PostgreSQL 16, JetStream and private mailbox
- **THEN** each job serves the console, rejects a wrong code, accepts a mailed code backed by an Argon2id hash, reads the signed-in person and proves delivery of the matching alert through the installed output
- **AND** neither job publishes a port, uses a host database or broker, uploads runtime secrets or leaves its test resources behind on normal completion

#### Scenario: LI10 An incomplete proof blocks the gate
- **WHEN** a native job fails, skips, is cancelled while the gate is active, reports the wrong CPU or revision, or supplies no successful sign-in and delivery result
- **THEN** the gate names the missing or failed prerequisite and cannot report success even if both existing evaluation jobs passed
