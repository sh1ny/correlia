# Spec Delta

## ADDED Requirements

### Requirement: Real Chrome demo waits

Both Real Chrome tests SHALL wait for observations. Only hang guards SHALL time their waits, server starts, HTTP calls, builds, broker, stream setup, sign-in and evidence stages. Failures SHALL name the pending observation and show demo output so far without credentials. Normal demo limits SHALL stay unchanged. Tests can still hit #154 limits on helpers, stops, reaping, private SQL, instant queries, simulator HTTP, JetStream reads, catalog locks and sweeps.

#### Scenario: Slow work completes
- **WHEN** readiness or the viewer prompt arrives after the old cutoff while the test and demo are still waiting
- **THEN** the test proceeds on that event and still checks the successful API and live clearing, or all four rows and their recovery, respectively

#### Scenario: Progress stops
- **WHEN** the test guard fires before the demo reports a command failure
- **THEN** the failure names the missing observation and shows progress and diagnostics already received, even if the command is unknown

#### Scenario: The demo fails first
- **WHEN** the demo reports an error or exits unexpectedly while the test waits for output or drives Chrome
- **THEN** the test fails on the error or exit status without waiting for the guard, even for an unexpected zero exit
- **AND** the requested final interrupt succeeds only with a clean exit and removal of the viewer code

#### Scenario: The demo exhausts its own budget
- **WHEN** the viewer driver starts the demo with no time left for the first build
- **THEN** the demo names `build-nats` and its expired deadline on stderr and exits with status 1
