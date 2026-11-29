# 0036. Instant query matcher and leased processing

- Status: accepted (2026-11-29)
- Date: 2026-11-29
- Extends: [0032](0032-matcher-rules-and-versions.md), [0034](0034-rule-simulator-and-event-classification.md)
- Carried forward: the offline drain and all-process stop in [0033](0033-offline-matcher-upgrade.md).
- Chosen by: user (item 146 and the change 6 handoff).

## Context

Normalization and local matcher rules cannot look up an alert's observed value in Prometheus or Thanos. A remote lookup can outlast a short database operation. It must not hold a processing transaction or change which normalized evidence drives state and delivery eligibility.

## Decision

Add a `query` action to matcher version 1 and publish its named targets with the guarded matcher document. A query contributes one bounded numeric label from a scalar or single float vector sample. An empty vector does nothing. A failure discards the rule's whole patch. Substitute text from the original normalized event only into double-quoted exact label comparison operands and re-encode the entire literal. Evaluate at the earlier of the event's observed time and the start of its attempt's query phase. Rules cannot change kind, identity, alert state or delivery eligibility. The local simulator evaluates the same action against the active registry. Drafts cannot declare targets.

Use the webhook destination policy, a static allowed tenant header and verified HTTPS for bearer authentication. Store bearer bytes under keyed commitments. Compare both new and historical bearer bytes against bare-commitment evidence in both directions, independent of the reference name. A forward schema step preserves the reuse inventory and fences version 2 publishers under the publication lock. Run the offline drain and stop procedure from ADR 0033 before applying it.

Only a pin containing query actions uses a lease. The claim records a token and expiry before loading the body and matcher. Evaluate rules once outside a transaction and keep the results in memory. A fresh transaction verifies the live token after locking the raw row and applies staged results only to retained events. It accounts for kept baselines and accepted patches within the existing fanout bound. A staged patch still has to finish before the optional write reserve. Evaluation and commit have separate deadlines. An expired or superseded owner cannot commit effects, record a processing failure or defer outputs. Retries keep their original pin. Non-query snapshots keep the existing processing path.

## Alternatives and consequences

A separate enrichment stage would not share atomic rule patches. Querying while holding the raw lock would make transaction lifetime depend on the target. Leasing every snapshot would change the no-query path. Arbitrary response extraction, range queries, request coalescing and per-installation changes to the query phase limits are outside this contract.

A candidate can query before another worker wins observation or quarantine deduplication. The losing result has no durable effect. A failed processing commit can lead to another query on retry; Correlia promises one committed effect set, not exactly one upstream request. Correlia does not support mixed-version operation or downgrade after the cutover.
