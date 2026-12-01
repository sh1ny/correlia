# Review

## Metadata

- **Round:** 4, FULL-tier design review, targeted confirmation for `enrichment-demo`
- **Prior round:** APPROVE_WITH_CHANGES, with no Critical findings and three Required Changes.
- **Reviewer:** Codex, independent read-only review
- **Reviewed:** `enrichment-demo/review.md`, `design.md`, and `specs/workspace-tooling/spec.md`. Checked the Specwright review template and schema lines 539–546, the tracked `identity.dart`, `admission.dart`, and `query_client.dart` references, and the NATS pins in `tool/natsdev/go.mod`.
- **Evidence limits:** This confirms the design and spec amendments. Runtime qualifications remain pending. No files were written, project code executed, or services contacted.

## Findings

### Critical (blocking)

None in the three items rechecked.

### Moderate

All three Required Changes are confirmed below.

### Suggestions

None.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. Amend the query fixture design to require an independent accepted-receipt lookup keyed to the exact Thanos source and firing request. Require the retained event’s `observedAt` and both outbound `time` values to equal that receipt. The wrong-time scenario must fail even when the query and retained event agree with each other.

   **Confirmed.** One parameterized read-only transaction on the verified private database socket is bounded to two seconds and must return exactly one row. It matches the Thanos source UUID, the v1 transport key derived from the submitted `Idempotency-Key`, and the independently computed body SHA-256. It joins the transport receipt to the private raw row by receipt time, raw ID, and source. The tracked admission code writes the transport and raw records together before worker decoding. The design independently compares the retained event’s `observedAt`, the worker’s query `time`, and the simulator CLI’s query `time` to the raw receipt. The negative scenario fails when a query and the retained event share the same wrong time despite a correct query result. [Design](design.md#demo-phases-and-expected-results) · [Workspace spec](specs/workspace-tooling/spec.md#scenario-an-instant-query-sends-the-wrong-observation-time)

2. Amend the helper guard, escalation, and A4 text to require race-free signal targeting. Specify the stable handle or unreaped-child rule for each escalation path. Cover descendant exit between discovery and escalation, and preserve the run whenever a writer’s stop cannot be proved.

   **Confirmed.** The two-way private-pipe handshake requires the direct launch shim to echo the attempt token after pidfd acquisition. Every runner escalation uses that pidfd. The subreaper guard signals only its own unreaped direct children, including adopted orphans. A single wait owner observes without reaping and retains ownership through signalling, so an exit between discovery and escalation cannot expose a reused PID. The design authorizes neither process-group nor name-based targeting. A4 covers the exit race and withholds stop proof when targeting or reaping is unproven. The workspace spec preserves the run in that case. [Launch and guard design](design.md#build-start-and-stop) · [A4](design.md#assumptions) · [Workspace spec](specs/workspace-tooling/spec.md#scenario-a-descendant-exits-before-escalation)

3. Amend A6 and the snapshot algorithm to distinguish the captured sequence ceiling from the last retained row. Specify how the pinned broker’s metadata establishes completeness and require successful reads of pre-existing interior and tail gaps, plus failure when a captured row is deleted after capture.

   **Confirmed.** `State.Msgs` supplies the exact retained count. Emitted stream sequences must strictly increase and stay at or below captured `State.LastSeq`. Reaching the count completes the read even when the final emitted sequence is below the ceiling. A6 and the workspace scenarios cover successful reads after pre-capture interior and tail deletions and failure after loss of a captured row. Later publications have sequences above the ceiling and cannot make up the shortfall. A6 requires real-broker qualification against the tracked pins, `nats-server` 2.15.3 and `nats.go` 1.55.0. [Snapshot design](design.md#nats-inspection-and-stream-setup) · [A6](design.md#assumptions) · [Workspace spec](specs/workspace-tooling/spec.md#scenario-the-captured-snapshot-has-earlier-deletions)

CHANGES_APPLIED: yes

## Rebuttals

The prior dispositions carry forward. Round 3 closed connected-socket verification, private Serverpod configuration, delivery commit evidence, interrupted retirement, and stalled consume output in the design. It accepted the expected-result and simulator checks apart from receipt independence. This round confirms that remaining item, the helper signal-targeting rule, and count-free snapshot completeness. The round 1 and change-6 handoff closures, item 224 decisions, owner-only manual check, and pending runtime qualifications retain their recorded dispositions.