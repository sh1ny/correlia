## MODIFIED Requirements

### Requirement: Enrichment and simulator evidence

The demo SHALL verify enrichment from local matcher actions and a simulated instant query on the delivered events. It SHALL use the simulator CLI against a stored observation and compare the reported effects with expected results. A failed matcher patch SHALL be distinguishable from a failed ingest or delivery.

#### Scenario: Matcher and instant-query results agree with the demo table
- **WHEN** the demo submits a matching event and runs the simulator CLI on its stored key
- **THEN** the delivered event has the expected local enrichment and query result, and the CLI shows the expected rule outcomes, final labels and query action effect

#### Scenario: An instant query sends the wrong observation time
- **WHEN** a query returns the expected value and its request agrees with the delivered event's time, but both differ from the independently identified raw receipt
- **THEN** the demo reports the mismatched query request and does not pass

#### Scenario: A capture exceeds the canonical label bound
- **WHEN** direct or staged matcher evaluation extracts a capture longer than the canonical label value limit
- **THEN** the matcher reports `too_long`, discards the failed rule's label and route, and keeps the later rule's patch
- **AND** for an over-limit capture in the simulator, the trace reports `too_long` on that action and marks none of the failed rule's actions as applied

#### Scenario: A local patch exceeds the canonical link-count bound
- **WHEN** a demo matcher rule stages a label and more links than the matched event can hold
- **THEN** the event reaches JetStream with `invalid_count`, none of the failed rule's label or links, and the other rule's expected changes
- **AND** the simulator CLI reports `invalid_count` on the same rule, marks the link that crossed the bound as failed, and reports no action in the rule as applied

#### Scenario: The simulator disagrees or fails
- **WHEN** the simulator CLI returns a non-zero exit, invalid trace, or an unexpected rule or action outcome
- **THEN** the demo reports the failed simulator case, stops its children, and exits non-zero without a pass result
