# Spec Delta

## MODIFIED Requirements

### Requirement: Isolated runtime rule failure

A runtime rule failure SHALL leave no partial rule effects. The event SHALL continue, the failure SHALL count against its pinned snapshot and rule, and the first failure for that pair SHALL emit one durable activity-feed notice (the self-alert), not an ingest alert or output delivery. Runtime failure SHALL NOT publish, replace or disable configuration. An operator fix SHALL use normal publication and validation.

#### Scenario: RUL-3 regex computation exhausts its budget
- **WHEN** a regex evaluation or extraction times out
- **THEN** that rule is skipped and counted for the pinned version, and the event continues through the remaining rules and pipeline

#### Scenario: Regex worker exits before readiness or exhausts its regex budget
- **WHEN** the regex worker exits before readiness or the regex-only budget is exhausted across events in one raw row, before the shared write reserve
- **THEN** affected regex rules are skipped and counted, eligible non-regex work continues, and processing does not wait for a replacement worker for that row

#### Scenario: Optional matcher work leaves time to commit the skip
- **WHEN** a controlled clock reaches the shared optional cutoff during a regex or non-regex rule step
- **THEN** the incomplete patch is discarded and counted, previously admitted effects and baseline work commit, later optional evaluations do not start and are reported separately rather than counted as failing rules, and no raw retry attempt is consumed

#### Scenario: Late action failure discards all staged changes
- **WHEN** a rule stages a label and route then fails a later action and another rule succeeds
- **THEN** neither staged effect leaks, the later rule's effects commit, the failure is counted only if the event commits, and the stored and delivered events carry the same bounded sanitized diagnostic when it fits

#### Scenario: Matcher additions exceed the raw batch fanout budget
- **WHEN** otherwise admissible events in a raw batch would exceed the fanout budget for retained events and alert copies only after applying a matcher patch
- **THEN** only that whole patch is skipped and counted, later fitting patches and all source routes remain, and the raw batch commits unless its mandatory incident copies exceed the combined limit, which fails the row with `batch_bound`

#### Scenario: A losing quarantine insert does not reserve matcher capacity
- **WHEN** another transaction wins a concurrent quarantine insert and a later patch fits only if the losing candidate is not charged
- **THEN** the losing candidate uses no baseline capacity and produces no matcher failure count, the fitting patch commits, and the quarantine event exists once without an output intent

#### Scenario: A diagnostic does not overflow the event wire bound
- **WHEN** a matcher fails on an otherwise valid event with room in the raw batch but no room for another diagnostic in the event
- **THEN** the event and its matching delivery bytes commit without an overflowing diagnostic, and the matcher failure still counts

#### Scenario: RUL-7 repeated timeouts do not publish configuration
- **WHEN** a rule times out on every event across multiple workers
- **THEN** each event continues, each committed failure counts against the pinned snapshot and rule, exactly one activity notice exists for that pair, and the active snapshot is unchanged

#### Scenario: RUL-7 operator publishes a correction
- **WHEN** an operator publishes a higher-revision replacement for a failing rule
- **THEN** a valid correction activates only for new pins, and a correction referencing a removed output is rejected without changing the active snapshot or any pin
