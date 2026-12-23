# Spec Delta

## ADDED Requirements

### Requirement: End-to-end tier in two CI jobs
CI SHALL run the end-to-end tier as two parallel jobs. Together they SHALL run every test of the tier exactly once. `Linux verification` SHALL succeed only if both jobs succeeded and each one recorded at least one passing, non-skipped test case. A failure in one job SHALL NOT cancel the other.

#### Scenario: Both halves pass
- **WHEN** both end-to-end jobs succeed and each records a passing test case, and every other required job passes
- **THEN** the `Linux verification` check concludes `success`

#### Scenario: One half has no proof
- **WHEN** one end-to-end job fails, is cancelled, is skipped or records no passing test case, whatever the other one reports
- **THEN** the `Linux verification` check concludes `failure` and its log names the end-to-end half or halves without proof

#### Scenario: Every test runs once
- **WHEN** the test names recorded by the two jobs of one run are compared with the names of an unsharded run over the same test sources
- **THEN** no name appears in both jobs, and the two lists together equal the unsharded list

#### Scenario: One half fails early
- **WHEN** one end-to-end job fails while the other is still running
- **THEN** the other job runs to its end and reports its own result
