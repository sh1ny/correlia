# Spec Delta

## MODIFIED Requirements

### Requirement: Show the decisions without reading incident state

The preview SHALL report priority, condition and match, failure, missing group or not-attempted outcome per rule. It SHALL show each selected digest, display parts, policy and any distinct-host contribution or missing selector. It SHALL use the separate correlation regex allowance and explain retry for incomplete selection on eligible firings. It SHALL make no durable writes and state that it neither reads incident state nor predicts joins, crossings or openings.

For a local-only correlation preview of a firing with rules, optional matching SHALL stop at two seconds. Without incident reads, preview SHALL NOT infer historical membership. Query simulation SHALL retain its separate four-second query phase within eight seconds of matching. Preview SHALL explain why real row cutoffs and therefore groups can differ. Matcher-only requests SHALL remain unchanged.

#### Scenario: More than one rule selects a group
- **WHEN** two matching rules in a preview have all their group fields
- **THEN** both appear with their keys, threshold and cap settings in rule-priority order

#### Scenario: A group field is missing
- **WHEN** a condition matches and a group selector is absent from the simulated final event
- **THEN** its trace gives the missing selector and no group key, and later rules remain eligible

#### Scenario: Optional evaluation time expires during a preview
- **WHEN** the bounded evaluator runs out of preview time during a correlation rule
- **THEN** that rule does not select a group, later rules show not attempted, and earlier completed results remain in order

#### Scenario: The matcher stage spent the regex budget
- **WHEN** a matcher rule exhausts the simulation's regex budget and subsequent correlation rules include one with a regex condition and one without
- **THEN** both rules can still match using the independent correlation allowance

#### Scenario: The matcher stage stopped before correlation
- **WHEN** the route baseline already exceeds the fanout bound
- **THEN** every correlation rule shows `not attempted` and the result states why

#### Scenario: Distinct-host rule without a host value
- **WHEN** a distinct-host rule selects a group for an event lacking its configured host field
- **THEN** the trace shows the group and names the missing host selector as contributing no host

#### Scenario: Preview leaves durable state untouched
- **WHEN** an authorized client previews a stored event with a draft correlation rule that selects a group
- **THEN** the result contains the hypothetical group and the call creates no event, alert, delivery, snapshot, failure counter, activity or session-log writes

#### Scenario: Preview explains a missing patch
- **WHEN** a local-only preview of a firing with correlation rules reaches the two-second optional cutoff before a grouping label is accepted
- **THEN** the preview shows the failed patch and missing selector and explains that real row eligibility, historical memberships, staging and other items can change the time available

#### Scenario: Query preview states the difference
- **WHEN** a query-bearing correlation preview accepts a grouping label after two seconds but inside its query phase
- **THEN** the group appears with a warning that processing applies staged patches under a separate commit cutoff and may omit the label

#### Scenario: Optional enrichment ends first
- **WHEN** the matcher reaches its cutoff but the simulation still has correlation time
- **THEN** the preview selects on the last accepted event without applying the lost patch

#### Scenario: Incomplete correlation cannot predict a partial commit
- **WHEN** a correlation regex fails after another rule matched
- **THEN** the trace preserves the match and the fixed failure code and explains that an eligible firing would retry the whole row rather than apply just that match
