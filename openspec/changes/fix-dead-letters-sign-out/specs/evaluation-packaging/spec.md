# Spec Delta

## ADDED Requirements

### Requirement: Say how a maintenance run ended

When the maintenance recipe cannot confirm that it signed out, it SHALL warn that the session stays valid until it expires and exit with 1, except that an earlier interruption of the listing or replay SHALL retain exit code 130. It SHALL still print the result it received and any earlier error, and SHALL NOT suggest that a completed replay is in doubt. Without a six-digit code it SHALL say that nothing was listed or replayed and exit with 1.

#### Scenario: PK35 The connection drops during sign-out
- **WHEN** a signed-in run was refused, replayed nothing or completed its replay, and the connection drops before the sign-out is answered
- **THEN** the run prints the warning, then the earlier error if there was one, and exits with 1
- **AND** it does not print that Correlia did not answer

#### Scenario: PK36 The server does not accept the sign-out
- **WHEN** a replay completed and the sign-out is answered with a status other than 200
- **THEN** the run prints the result and the warning, and exits with 1

#### Scenario: PK37 No code at the prompt
- **WHEN** the operator presses Ctrl-D at the empty code prompt in a terminal
- **THEN** the run prints "That is not a six-digit code. Nothing was listed or replayed.", exits with 1 and sends no sign-in

### Requirement: End an interrupted maintenance run

An operator's interrupt during the sign-out SHALL count as a sign-out that is not confirmed, with the same warning and exit code 1. After an interrupt of the listing or the replay, the maintenance recipe SHALL still ask for the sign-out, SHALL warn if it is not confirmed, and SHALL exit with 130 in either case.

#### Scenario: PK38 The operator interrupts the sign-out
- **WHEN** a signed-in run was refused or completed its replay, and the operator presses Ctrl-C while the sign-out is unanswered
- **THEN** the run prints the warning, then the earlier error if there was one, and exits with 1

#### Scenario: PK39 The operator interrupts the replay
- **WHEN** the operator presses Ctrl-C while the replay is unanswered
- **THEN** the run requests sign-out and exits with 130 whether or not sign-out is confirmed
- **AND** it prints the warning only if the sign-out is not confirmed
