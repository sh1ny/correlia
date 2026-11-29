# Matcher rules delta

## ADDED Requirements

### Requirement: Versioned instant-query targets

Matcher version `1` SHALL accept `matcher.query_targets`, keyed by target name. Each target SHALL specify a URL ending in `/api/v1/query` and MAY specify a `bearer_ref` and one static tenant header (`Thanos-Tenant` or `X-Scope-OrgID`). Each `query` action SHALL name a target, an `expr`, a destination label `key` and optionally `timeout_ms`. Targets SHALL be guarded, published and pinned with the matcher content.

#### Scenario: Guarded query configuration and restore
- **WHEN** a publication adds a target and a rule, a later revision changes only the destination or credential reference, and an operator restores the earlier matcher content
- **THEN** each edit requires the expected active snapshot; the restore publishes at a higher revision, and each processing attempt uses the target and commitment in its own pinned snapshot

#### Scenario: Reject invalid query configuration before activation
- **WHEN** a query names an unknown target, sets `correlia.noise_class`, has an invalid timeout or target shape, or declares a header other than one of the two tenant headers
- **THEN** publication reports a field error and leaves the active snapshot unchanged

#### Scenario: Refuse an unsafe destination
- **WHEN** a target URL contains user info, a query string or a fragment, uses HTTP outside the development/test loopback exception, or configures a bearer over HTTP
- **THEN** publication reports a field error without the URL or secret, and no request is sent

### Requirement: PromQL substitution uses original event text

A `{{field.path}}` placeholder SHALL refer to a text field in the matcher catalog and occur only inside a double-quoted exact label comparison (`=` or `!=`). Correlia SHALL re-encode the entire PromQL string literal after substitution. Substituted values SHALL come only from the original normalized event, not staged or committed matcher writes.

#### Scenario: Substitution preserves label selection
- **WHEN** an event field contains a quote, backslash, newline or text resembling a second placeholder
- **THEN** the instant query carries one exact label operand with that literal value, and the inserted text is not reinterpreted

#### Scenario: Unsafe or missing template inputs
- **WHEN** a document places a placeholder outside an exact label operand or names a non-text field, or a valid template is evaluated on an event missing that field
- **THEN** invalid documents fail validation and, for an absent runtime field, the entire rule fails without sending a request

### Requirement: Instant queries contribute one label atomically

A matching `query` action SHALL POST form data to the pinned target. It SHALL use the event's observed time, clamped to the attempt's query-phase start. It SHALL stage the exact finite numeric string from a scalar or single float sample that fits the canonical label value limit. An empty vector SHALL leave the patch unchanged. Errors SHALL discard the rule's whole patch and use fixed diagnostic codes.

#### Scenario: Scalar and single float sample stage a label
- **WHEN** matching rules receive a successful scalar and a successful one-element float vector from their configured targets
- **THEN** each stages the returned numeric string under its configured label key, with origin `matcher`; metric labels and sample timestamps are not copied, and in-rule and later-rule writes follow existing ordering

#### Scenario: Evaluation time uses receipt, not source or upstream sample time
- **WHEN** one event was observed before query-phase start and another has a future observed time
- **THEN** the first request uses its observed time and the second uses the one captured phase start, even if its query starts later

#### Scenario: Empty vector does not erase a label
- **WHEN** a query returns an empty vector for a label already set by the source or another action
- **THEN** the query leaves that label as it was and does not count as a failed rule

#### Scenario: Failed query leaves no effect from its rule
- **WHEN** a rule stages another label or route and its query receives a redirect, failure status, malformed result, multiple samples, native histogram, or non-finite value
- **THEN** the whole patch is skipped under a fixed failure code; the redirect is not followed, later eligible rules can apply, and no raw query, reply body, URL or upstream error text is copied to diagnostics

#### Scenario: An overlong finite sample fails before staging
- **WHEN** a successful response carries a finite numeric string longer than the canonical label value limit
- **THEN** the query fails before staging that label, the entire rule's patch is discarded, and a simulation shows a fixed failure code without the sample text

### Requirement: Query work is bounded

A query SHALL have a 1000 ms default deadline and a 2000 ms maximum. A raw attempt or simulation SHALL allow at most 32 requests and four simultaneous queries during one four-second phase. Form bodies SHALL be limited to 8 KiB and response bodies to 64 KiB. Correlia SHALL NOT merge requests. Outstanding DNS lookups SHALL be bounded across all rows and simulations in each process.

#### Scenario: Query and row budgets are independent
- **WHEN** an in-progress query reaches its own deadline before the query-phase deadline, or the phase reaches its time or request limit
- **THEN** the timed-out query cannot apply a later result, and no further outbound work starts after the phase limit; eligible non-query work continues within the separate matcher evaluation budget

#### Scenario: Oversized request or response does not stage a patch
- **WHEN** the encoded request would exceed 8 KiB or the upstream body exceeds 64 KiB
- **THEN** the first is rejected before sending and the second is aborted; neither query stages a label, and both report a fixed bounded error

#### Scenario: Slow DNS across simulations and workers
- **WHEN** outstanding name lookups fill the shared limit and another simulation or raw attempt needs a hostname
- **THEN** it starts no extra lookup, reports a fixed query failure, and a timed-out lookup holds its slot until the underlying operation settles
