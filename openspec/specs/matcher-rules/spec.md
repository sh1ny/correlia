# matcher-rules Specification

## Purpose
Lets operators enrich normalized events with declarative rules and publish or restore those rules without changing work already pinned to an earlier configuration.

## Requirements

### Requirement: Declarative matcher enrichment

The system SHALL parse matcher documents against a typed field catalog and persist their language and format version. Conditions SHALL support equals, not_equals, regex, in, cidr, exists and glob with all, any and not. Rules SHALL support labels and tags, severity mapping, owner/team, runbook and dashboard links, hostname/CIDR tables and bounded regex extraction without changing identity.

#### Scenario: Match and enrich a normalized event
- **WHEN** a rule matches an event and sets metadata, maps severity, looks up site/environment and extracts a captured value
- **THEN** the resulting event carries the configured enrichment and keeps its event ID, fingerprint and observation identity

#### Scenario: Enrichment cannot alter alert state or reconciliation
- **WHEN** a matcher maps a retained event's severity, and the same mapping would make an otherwise-confirming observation appear to diverge
- **THEN** the retained event and its delivery payloads carry the mapped severity, live alert state keeps the original severity, and the confirming observation remains a confirmation without creating a retained event or delivery

#### Scenario: Rules do not chain or replace source routes
- **WHEN** an early rule changes a field, later conditions or extraction read that field, and several successful rules add the same output
- **THEN** conditions and extraction read the original normalized event, successful writes apply in document order with later scalar or key writes winning and links appended, and output routes are the deduplicated union of source and successful-rule routes

#### Scenario: Matcher routes follow source delivery eligibility
- **WHEN** a deliverable stale webhook and a stale Icinga stream event each match an additive route
- **THEN** the webhook gets both source and matcher routes; the Icinga stream event gets neither

#### Scenario: Reject invalid operands before activation
- **WHEN** a rule uses an unknown field, an invalid label or annotation key, or an operand incompatible with its field type
- **THEN** validation rejects the document with a field error and the active snapshot is unchanged

#### Scenario: Matcher language and version survive publication
- **WHEN** an operator publishes a supported matcher document and a worker reads it by its pinned snapshot
- **THEN** the persisted document identifies the same language and version; attempts to activate unsupported or missing discriminators leave the active snapshot unchanged

#### Scenario: Reject nonportable regex syntax
- **WHEN** a matcher or extraction uses backreferences, lookaround, inline flags, engine-specific escapes, a counted repeat greater than 255, or a pattern whose expanded PostgreSQL form exceeds the shared limit, including the alternatives and groups added by SQL lowering
- **THEN** the shared parser rejects the pattern before either engine compiles it or the configuration activates

### Requirement: Stored and in-memory condition parity

The system SHALL evaluate the same typed condition tree in memory and against stored events, with matching results for missing fields, nulls, case, severity order and wildcard values. SQL expressions SHALL come from the field catalog and bind all rule values; only declared glob syntax SHALL act as a wildcard.

For `exists`, an empty string SHALL count as present. A missing field or JSON null SHALL count as absent and SHALL NOT satisfy any leaf condition.

#### Scenario: RUL-6 condition corpus agrees in both evaluators
- **WHEN** the same corpus of events and conditions is evaluated in memory and filtered from PostgreSQL
- **THEN** the matching event IDs agree, including for missing and null values, case and wildcard characters, and both evaluators order severity as critical > error > warning > unknown > info

#### Scenario: Historical text with NUL stays distinct
- **WHEN** the corpus contains pre-change stored events with U+0000, U+0001, literal escape text, and reserved punctuation
- **THEN** both evaluators agree for literal, membership, wildcard and regex matching without conflating them or changing stored payloads

#### Scenario: A page with no matches still advances
- **WHEN** the first candidate page contains no matches, the next page contains a matching row, and several candidates share the same observed time
- **THEN** the first page returns a continuation and the matching row appears exactly once across the pages

#### Scenario: SEC-2 SQL-shaped input is only data
- **WHEN** a rule filter uses SQL fragments or SQL wildcard characters as a literal operand
- **THEN** only events matching that literal are returned and the filter does not change query structure or stored data

#### Scenario: Stored filter budget expiry is not a negative match
- **WHEN** PostgreSQL cancels a matcher filter that reaches its statement budget
- **THEN** the caller receives a filter error, not an empty or partial result

### Requirement: Offline upgrade

Operators SHALL drain pending inbox work and the outbox and stop all old processes before starting the new release. Mixed-version operation is not supported.

#### Scenario: Enable matchers after an offline upgrade
- **WHEN** the operator has drained pending work, stopped all old processes and upgraded every role
- **THEN** the operator can publish matcher configuration through normal guarded publication

### Requirement: Atomic matcher publication and restore

Ingest SHALL accept matcher rules in JSON or YAML, with separate secrets. A matcher change SHALL require an expected active ID. The publisher SHALL compare that ID under the publication lock and reject any supplied mismatch before atomic activation. Rollback SHALL republish earlier rules in the current configuration at a higher revision. An identical restart SHALL accept the original expectation without publishing again. Activation SHALL NOT rewrite pins.

#### Scenario: RUL-4 workers switch at a version boundary
- **WHEN** a new snapshot activates while work is pinned to the old one and an operator subsequently republishes the old matcher set at a higher revision
- **THEN** each worker uses one complete snapshot per claim boundary, later unpinned claims observe the newly active snapshot, and existing pins still refer to their original snapshots

#### Scenario: Concurrent publication invalidates a prepared restore
- **WHEN** a higher-revision rollback file expects A but B rotates a credential and removes an output before it acquires the publication lock, even if B happens to have the rollback's matcher content
- **THEN** publication rejects the file, B stays active, and neither the old credential nor the removed output returns

#### Scenario: A successful rollback restarts from the exact same file
- **WHEN** a publisher exits after a guarded rollback commits and the operator restarts using the exact normal file that published it
- **THEN** the same revision and snapshot remain active, with current credentials and unchanged pins, without creating another snapshot

#### Scenario: DUR-5 unknown output blocks activation
- **WHEN** a matcher configuration references an output absent from the candidate registry, including an empty registry
- **THEN** validation rejects activation, names the missing output and leaves the active snapshot unchanged

#### Scenario: A pending matcher pin retains its output material
- **WHEN** a publication imports a secret required solely by an output removed from the active registry, while a pending matcher pin can still reach that output and no intent exists yet
- **THEN** the import is checked against the historical commitment; correct material is accepted and the pending row can route by its pinned output definition, while different material is rejected

#### Scenario: Pending and live routes share the existing output capacity
- **WHEN** a first pin races a candidate publication and the candidate registry plus a removed route reachable from that pending pin would exceed 64 distinct output IDs
- **THEN** if pinning wins, publication rejects before the route becomes an intent; if publication wins, the newly pinned row sees only the new registry
- **AND** a candidate within the bound restarts identically after a pending route becomes a live intent

#### Scenario: NUL operands do not break existing snapshot readers
- **WHEN** a matcher with a literal U+0000 operand is published, a snapshot reader admits Icinga stream evidence, and a worker reads the pinned matcher
- **THEN** admission can read the snapshot and the worker distinguishes that literal from U+0001 and the literal escape text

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

### Requirement: Classify action

Matcher rules SHALL support a `classify` action that sets a noise class hint. It SHALL be validated with the rest of the document before activation, follow the existing patch, ordering and failure-isolation rules, and keep language `matcher`, version `1`.

#### Scenario: Existing documents stay valid
- **WHEN** a matcher document published before this change, with no write to `correlia.noise_class`, is published again
- **THEN** it activates with the same language, version and evaluation results

#### Scenario: New actions in one rule
- **WHEN** one matching rule has a `set_label`, a `link` and a `classify` action
- **THEN** the enriched event carries all three effects as one patch: the `set_label` label and the `classify` hint have origin `matcher`, and the link is added in the same patch (a link has no origin)

#### Scenario: A failing action discards the hint
- **WHEN** a rule's `classify` action is staged and its `extract` action then times out
- **THEN** neither the hint nor the extracted label is applied, and the failure is counted once for that rule

#### Scenario: Upgrade with a file that writes the reserved key
- **WHEN** after the upgrade an operator publishes edited matcher content that no stored snapshot has and that writes `correlia.noise_class` with `set_label` or `extract`
- **THEN** publication fails with a field error naming the reserved key and the fix, and the active snapshot is unchanged

#### Scenario: Exact restart with a pre-change file that writes the reserved key
- **WHEN** the active snapshot's matcher content writes `correlia.noise_class` with `set_label`, and the server restarts with the exact file that published it
- **THEN** startup succeeds and the same snapshot stays active without a new publication

#### Scenario: Rollback to pre-change content that writes the reserved key
- **WHEN** an operator publishes, at a higher revision, matcher content equal to an earlier stored snapshot's that writes `correlia.noise_class` with `set_label`
- **THEN** the guarded rollback succeeds as for any earlier content

#### Scenario: Pinned pre-change snapshot keeps running
- **WHEN** a raw row is pinned to a snapshot whose matcher writes `correlia.noise_class` with `set_label`
- **THEN** the row processes with that write applied as a label, and a simulation of the stored event shows it among the stored labels, apart from any hint the simulated rules set

#### Scenario: Malformed classify action
- **WHEN** a `classify` action has no value, or a value outside the closed set
- **THEN** activation fails with a field error and the active snapshot is unchanged

### Requirement: Short-circuit evaluation is preserved

Condition evaluation SHALL stop an `all` at its first false child and an `any` at its first true child, in the pipeline and the simulator alike, so that a skipped child never runs regex work or causes a rule failure. The pipeline SHALL NOT build a trace.

#### Scenario: A decisive any skips a slow regex
- **WHEN** an `any` condition's first child matches and its second child is a regex that would time out
- **THEN** the rule matches, no regex runs for the second child, and no failure is counted

#### Scenario: A decisive all skips a slow regex
- **WHEN** an `all` condition's first child does not match and its second child is a regex that would time out
- **THEN** the rule does not match, no regex runs, and no failure is counted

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
