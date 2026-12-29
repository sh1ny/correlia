# Spec Delta

## ADDED Requirements

### Requirement: Real Chrome demo waits

Both Real Chrome tests SHALL wait for the requested observation, using real time only to guard against hangs. A failure SHALL name the pending step and show the demo's output so far without exposing credentials. The tests SHALL preserve the normal demo command's startup limit.

#### Scenario: Slow work completes
- **WHEN** readiness or the viewer prompt arrives after the old cutoff but before the test guard
- **THEN** the test proceeds on that event and still checks the successful API and live clearing, or all four rows and their recovery, respectively

#### Scenario: Progress stops
- **WHEN** the guard fires before the next observation
- **THEN** the failure names that observation and shows progress and diagnostics already received, even if the demo is still running

#### Scenario: The demo fails first
- **WHEN** the demo reports an error or exits unexpectedly while the test waits for output or drives Chrome
- **THEN** the test fails on the error or exit status without waiting for the guard, even for an unexpected zero exit
- **AND** the requested final interrupt succeeds only with a clean exit and removal of the viewer code
