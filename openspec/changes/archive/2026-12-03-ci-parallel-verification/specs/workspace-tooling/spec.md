# Workspace tooling delta

## MODIFIED Requirements

### Requirement: Linux CI verification
Every pull request to `main` and every push to `main` SHALL run independent, parallel Linux jobs for `mise run check`, all tests selected by `mise run test:all`, and the headless Chrome enrichment demo. Tests SHALL run on fresh Linux runners and exclude the `load` tier. The required check named `Linux verification` SHALL succeed only if every required command succeeded and each test job recorded at least one passing, non-skipped test case.

#### Scenario: Passing pull request
- **WHEN** a pull request to `main` runs `mise run check`, the non-load server tests, the full Icinga2 sender suite, and the real Chrome enrichment demo, and all pass
- **THEN** the `Linux verification` check of that head concludes `success`

#### Scenario: Failing gate
- **WHEN** a pull request's head fails `mise run check`, for example on an unformatted file
- **THEN** the `Linux verification` check concludes `failure` and the check job log names the failing step
- **AND** other required jobs do not depend on `mise run check` succeeding

#### Scenario: Failing test tier
- **WHEN** any required test job fails, including the Icinga2 sender or the real Chrome demo
- **THEN** the `Linux verification` check concludes `failure` and the failing job log identifies the failure

#### Scenario: Cancelled or skipped prerequisite
- **WHEN** a required job is cancelled or skipped while the workflow remains active, its required command does not succeed, or a test job records no passing, non-skipped case
- **THEN** the `Linux verification` check concludes `failure` and names the prerequisite that did not pass

#### Scenario: Pinned tools only
- **WHEN** any verification job installs its toolchain
- **THEN** the doctor check (`mise run doctor`, or the doctor step of `mise run check` in the check job) passes on that job's runner before its tests run, for the versions pinned in `mise.toml`

#### Scenario: Superseded run
- **WHEN** a new commit is pushed to a pull request while its previous `Linux verification` run is still running
- **THEN** the previous run is cancelled and cannot satisfy the required check for the new head

#### Scenario: Successive pushes to main
- **WHEN** three commits are pushed to `main` one after another while the first push's `Linux verification` run is still running
- **THEN** none of the three runs is cancelled or replaced by concurrency grouping, and each runs all required checks for its own commit
