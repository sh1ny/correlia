# Rule simulator delta

## ADDED Requirements

### Requirement: Simulated queries use only published targets

The local simulator SHALL execute the pipeline's `query` action against the active target registry and commitments. Drafts SHALL NOT declare `query_targets`. The simulator SHALL give queries a fresh four-second phase within its eight-second matcher budget. Traces SHALL report labels, no-data outcomes and fixed failure codes without exposing the query, bearer, response body or transport details. Simulated queries SHALL NOT change durable Correlia state.

#### Scenario: Draft and pipeline use the same action
- **WHEN** a draft rule references an active target and a ready single-event raw row is processed with the same rule, target, evaluation time and query response, with neither run reaching a bound
- **THEN** the simulated and committed label values and origins agree, and the simulation writes no matcher counters, raw outcomes, events, activities, session logs or deliveries

#### Scenario: Reject a draft target override
- **WHEN** a draft declares `query_targets`, or a draft rule names an unpublished target
- **THEN** validation rejects the draft before executing any query, including one earlier in the document

#### Scenario: Empty or failed query in a simulation
- **WHEN** one query returns an empty vector and a second rule stages a label before its query fails
- **THEN** the trace reports the empty vector without changing the first label, reports a fixed failure code for the second rule and shows no applied effects from it, and no upstream diagnostic appears in the result

#### Scenario: Query phase ends before the simulator matcher cutoff
- **WHEN** a controlled clock advances to the four-second query-phase deadline while time remains before the eight-second matcher cutoff
- **THEN** affected queries report a fixed failure without applying a patch or starting more requests, and a later local rule still runs and applies its patch within the remaining matcher budget
