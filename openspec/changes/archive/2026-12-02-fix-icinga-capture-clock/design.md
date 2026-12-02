# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | No | The two existing feed replays are the only end-to-end inputs that change. |
| T2 State | No | No persistent state or state-machine change. |
| T3 Concurrency | No | No change to scheduling or event barriers. |
| T4 Boundaries | Yes | The tests rewrite a sender field in captured Icinga 2 wire JSON before sending it to the real consumer. |
| T5 Volume | No | Each affected test rewrites one acknowledgement. |
| T6 Risk | No | The redaction implementation and assertions stay as they are. |

TIER: FULL

## Context

See `proposal.md`. Source citations in this design refer to the branch base, `ec2187c`.

- Both tests send the last release's captured `AcknowledgementSet` after changing its comment. Neither changes the timestamp (`correlia_server/test/e2e/icinga2_stream_secrets_e2e_test.dart:503-512,559-574`). The capture's `timestamp` is `1795478087.151526` (`correlia_server/test/unit/ingest/fixtures/icinga2/2.16.6/stream/events.ndjson:8`).
- The decoder uses the wire timestamp as source time for the acknowledgement (`correlia_server/lib/src/ingest/icinga2/stream/decoder.dart:184,197,331`). The pipeline compares this time with the stream item's receipt, not its processing time (`correlia_server/lib/src/pipeline/query_lease.dart:253-257`). A source time more than seven days before receipt is late (`correlia_server/lib/src/pipeline/pipeline.dart:46-65`).
- The fixture waits for the child and the upstream subscription before `start` returns. The test controls when the upstream returns its services body (`correlia_server/test/e2e/icinga2_stream_secrets_e2e_test.dart:93-100,184-192`).

## Decisions

### D1: Set sender time on the replay copy

- **Choice:** Select the latest real `AcknowledgementSet` in a test helper and replace only its top-level `timestamp` with Unix seconds from a required `DateTime`. Each end-to-end test samples UTC once after the subscription is ready. The escaped-password case uses the same sample for its sync repair and prepares the body before releasing sync.
- **Rejected:** Freeze the child server's receipt clock. Stamping the sender at replay time keeps the real consumer and avoids adding a clock override to the child process. Replacing the capture with a later fixed date would only postpone the failure.
- **Reversal cost:** Low.
- **Important:** no
- **Chosen by:** agent

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Fix expiring replays and scan the rest of the suite | Change the lateness policy | Low | no | user |
| D1 | Sender time | Timestamp the in-memory replay copy | Freeze the child clock or use another fixed date | Low | no | agent |

## Assumptions

None.

## Carried constraints

- **C1:** A live replay uses the supplied sender time, not the capture date. The helper does not rewrite the capture file. Kind: invariant. Destination: `doc comment: correlia_server/test/support/icinga2_stream_decode_fixture.dart replayCapturedAcknowledgement`.

## Diagrams (FULL)

```mermaid
flowchart LR
  Capture[Stored capture] --> Copy[In-memory acknowledgement]
  Clock[Test sender time] --> Copy
  Copy --> Consumer[Real Icinga 2 consumer]
  Consumer --> Policy[Unchanged receipt-time classifier]
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Replay acknowledgement | Test that constructs it | One send | Decode the original capture again for the next test | Stored capture for all fields except the replay timestamp and scenario comment |
| Sender time | Test that samples it | One scenario | Sample after subscription readiness in each test | Caller-supplied UTC time |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Replay fixture | A missing or malformed acknowledgement fails the test | Fix the fixture or selection | No retry | Test runner |
| Consumer and pipeline | Existing event and redaction waits fail if work does not finish | Unchanged test teardown | No retry | Test runner |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Replay | One acknowledgement per test from the checked-in capture | No new queue or cache | Existing seven-minute hang guard (`correlia_server/test/e2e/icinga2_stream_secrets_e2e_test.dart:23`) | No increase in replays per test |

## Flow & State Gaps (FULL)

Sample the sender time after readiness, so startup delays do not age the replay. Processing delays cannot change its age at receipt. The escaped-password case sends the acknowledgement and releases sync with the same sender time, on separate test objects. No ordering, retry or restart behavior changes.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Replay helper and fixed-clock regression | Yes | The capture expires under a live receipt clock. Both tests need the same field rewritten. | None for these replays |
| Child-clock override | No | The tests exercise credential redaction, not the cutoff boundary. | A real-process test that needs exact cutoff control |

## Risks / Trade-offs

The replay is deliberately different from the capture in `timestamp` and the existing redaction input in `comment`. The regression decodes both the original and the replay and checks the real classifier at a far-future receipt. The unchanged end-to-end assertions then check storage, delivery and diagnostic redaction.

## ADRs

- **In force, constraining this change:** ADR 0014 for Linux test execution; ADRs 0017 and 0030 for the unchanged lateness policy.
- **To record during apply:** None.
