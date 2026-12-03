# Rule simulator delta

## ADDED Requirements

### Requirement: Preview correlation on the simulated final event

The existing simulator SHALL preview correlation on request. It SHALL use active correlation rules or a supplied draft correlation section, and evaluate them on the event produced by the matcher simulation. The result SHALL give a separate ordered correlation trace. A request without correlation opt-in or draft SHALL retain its existing behavior and output.

#### Scenario: An enrichment changes the correlation decision
- **WHEN** a caller requests a correlation preview and the matcher simulation adds a label that a correlation rule selects and groups by
- **THEN** the correlation trace shows the match and the key derived from the new label, not from the pre-enrichment event

#### Scenario: Stored event was enriched under a different snapshot
- **WHEN** a stored event's retained labels differ from the final labels produced by the current matcher simulation
- **THEN** correlation reads the simulated final labels and the result separately identifies the stored snapshot and its recorded labels

#### Scenario: No opt-in keeps the existing result
- **WHEN** an existing caller supplies neither `includeCorrelation` nor `draftCorrelation`
- **THEN** the simulator returns its matcher result with no correlation preview fields

#### Scenario: Draft validation rejects unknown or oversized input
- **WHEN** the caller supplies an unknown field, malformed JSON or a correlation draft beyond the draft bound
- **THEN** the simulator reports a field error before evaluating any rules or performing any matcher queries

#### Scenario: An empty active or draft section has no rules
- **WHEN** a preview requests correlation with no active correlation rules, or explicitly supplies an empty draft over active rules
- **THEN** the result identifies the requested rule source and has an empty correlation trace

### Requirement: Show the decisions without reading incident state

The preview SHALL report each rule's priority, condition outcome, and match, failure, missing grouping field or not-attempted outcome. A selected group SHALL show its digest, display parts and configured policy. For distinct hosts it SHALL show the host contribution or missing host selector. The preview SHALL state that it does not inspect incident state or predict joins, threshold crossings or new incidents. It SHALL make no durable writes.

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
- **THEN** the regex rule shows `failed: regex_budget` with no group and the regex-free rule still runs

#### Scenario: The matcher stage stopped before correlation
- **WHEN** the matcher reaches the optional cutoff or the route baseline already exceeds the fanout bound
- **THEN** every correlation rule shows `not attempted` and the result states why

#### Scenario: Distinct-host rule without a host value
- **WHEN** a distinct-host rule selects a group for an event lacking its configured host field
- **THEN** the trace shows the group and names the missing host selector as contributing no host

#### Scenario: Preview leaves durable state untouched
- **WHEN** an authorized client previews a stored event with a draft correlation rule that selects a group
- **THEN** the result contains the hypothetical group and the call creates no event, alert, delivery, snapshot, failure counter, activity or session-log writes

### Requirement: Expose correlation preview in the existing simulator CLI

The existing CLI SHALL support `--correlation` for active rules and `--draft-correlation` for a draft JSON file. The draft flag SHALL imply opt-in. The CLI SHALL show the same decisions in text and JSON, escape terminal controls in text, and report errors on stderr.

#### Scenario: Preview published or draft correlation from the CLI
- **WHEN** an operator uses `--correlation` or `--draft-correlation` with a valid event
- **THEN** the selected rule source and correlation trace appear in the requested format

#### Scenario: Oversized draft file fails before calling the server
- **WHEN** the draft correlation file exceeds the input bound
- **THEN** the CLI reports `too_large` on `draftCorrelation`, exits with its simulation error status, and makes no RPC
