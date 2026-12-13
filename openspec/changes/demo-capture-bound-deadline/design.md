## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The demo checks a rule in the pipeline's retained JetStream event and separately in the simulator CLI (`correlia_server/tool/demo/enrichment_demo.dart:347,384-391`). |
| T2 State | No | The rule and verifier change; the demo still publishes its existing private revisions. |
| T3 Concurrency | Yes | Two `--check` processes overlap, and the original failing rule waits for an isolate reply (`correlia_server/test/support/enrichment_demo_process.py:300-312`, `correlia_server/lib/src/matcher/matcher_regex_worker.dart:143-153`). |
| T4 Boundaries | No | No wire format, shared interface or configuration key changes. |
| T5 Volume | No | The failed patch adds a fixed number of links. |
| T6 Risk | No | The change uses the same synthetic demo inputs and the same private resources. |

TIER: FULL

## Context

The Alertmanager rule stages a label before extracting a capture (`correlia_server/tool/demo/inputs.dart:245-260`). The worker sets a deadline of at most 20 ms and checks elapsed time again after receiving the reply (`correlia_server/lib/src/matcher/matcher_regex_worker.dart:143-153,217-224`). The demo checks the exact labels and links, then demands `too_long` (`correlia_server/tool/demo/evidence.dart:357-395`). This makes a rollback check depend on whether the reply arrives before the production deadline.

Each canonical event can hold 16 links (`correlia_server/lib/src/event_generated/correlia/event/v1/event_bounds.dart:148-152`). Link actions append to the current event. The canonical decoder rejects a count over the bound with `invalid_count`, and the matcher reports the crossing link in its action trace (`correlia_server/lib/src/matcher/matcher_evaluation.dart:352-354,421-431,437-466`; `correlia_server/lib/src/event/canonical_event.dart:1108-1112,1385-1388`).

## Decisions

### D1: Keep rollback in the demo; check the capture at the matcher layer

- **Choice:** Use a local patch that stages a label and 16 distinct dashboard links after the successful checkout rule adds its runbook. The demo must still fail if any staged action leaks or if the failed rule is not reported. The simulator must report the same failure and identify its last link as the first one over the bound. This replaces archived enrichment-demo decision D9 (`openspec/changes/archive/2026-12-02-enrichment-demo/design.md:92-98`). The oversized capture needs a time-limited regex step, so a slow machine can make it report `regex_timeout` instead of `too_long`.
- **Capture proof:** Extend the existing direct matcher test, which already uses an injected clock and the real isolate (`correlia_server/test/unit/matcher/actions_test.dart:110-149,251-252`). Run the 1,024 and 1,025 cases through both direct `MatcherBatch` and `MatcherStaging` with `MatcherBatch.staged`. The staged path stores a span and reconstructs the value at commit (`correlia_server/lib/src/matcher/matcher_staging.dart:97-101,157-163`). Assert the exact label at 1,024; at 1,025 assert `too_long`, no label or route from the failed rule, and the later rule's label. Assert the exact `too_long` code in the existing simulator rollback test as well (`correlia_server/test/unit/simulator/rule_simulation_test.dart:715-749`).
- **Rejected:** Keep the visible capture by adding private timing controls, or remove the failed rule from the demo and lose proof that the retained delivery and CLI both report a rejected patch without losing other effects.
- **Reversal cost:** Low. Only synthetic configuration, evidence checks and tests change.
- **Important:** Yes. This changes behavior users see in the demo.
- **Chosen by:** user. On 2026-12-13, item 404: "Yes, use too many links".

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Capture check only; open #115 for the query and webhook | Private timing controls across runtime components | Low | Yes | user |
| S2 | Normal runtime | Keep existing deadlines, clocks and failure policy | Change the regex time budget | Medium | Yes | user |
| D1 | Rollback evidence | Link count in the demo; exact capture bound on direct and staged matcher paths | Private timing controls or remove demo rollback | Low | Yes | user |

## Assumptions

- **A1:** The temporary fault holds the oversized capture reply for 35 ms. This is not a permanent source change the reviewer can inspect. Both old stacks produced `regex_timeout` in the local reproduction; replay the same fault after the fix to settle the green half of the regression proof. Depends on it: the regression proof for D1.

## Carried constraints

- **C1:** The demo's deliberately rejected matcher patch must fail validation without a regex call. Kind: invariant. Destination: `doc comment: correlia_server/tool/demo/inputs.dart _matcher`.
- **C2:** A rule failure cannot leak an earlier staged label or the failed rule's links. The demo checks both the retained event and its simulator trace. Kind: invariant. Destination: `spec: specs/workspace-tooling/spec.md → Requirement: Enrichment and simulator evidence`.
- **C3:** The demo does not cover an over-limit capture. Keep the real isolate, injected clock and exact 1,024/1,025 boundary on both direct and staged matcher paths. Kind: deliberate gap. Destination: `doc comment: correlia_server/test/unit/matcher/actions_test.dart _worker`.

## Diagrams

T1, affected checks:

```mermaid
flowchart LR
  Rules[Private demo rules] --> Pipeline[Pipeline and JetStream]
  Rules --> Simulator[Stored-event simulator]
  Pipeline --> Verify[Demo evidence checks]
  Simulator --> Verify
```

T3, regression proof:

```mermaid
flowchart LR
  Delay[Delay the same capture reply] --> Old[Old concurrent demo rejects both runs]
  Delay --> New[New concurrent demo checks local rollback]
  Delay --> Unit[Controlled matcher clock admits the reply for label validation]
```

## State & Ownership

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Synthetic matcher rules | One demo run | Its existing private snapshots | Rebuilt for each run | Demo inputs |
| Rejected patch | Shared matcher | One rule attempt | Discarded on validation failure | No persistent copy |

## Failure & Visibility

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Pipeline matcher | The last link crosses the bound | Keep the prior patch and retain the matcher diagnostic | No retry added | The demo checks the delivered diagnostic and fields |
| Simulator | Same rule fails validation | Show failed action and no patch | No retry added | The demo checks rule, action and final fields |
| Demo checks | Delivery or trace differs | Preserve current cleanup and nonzero exit | No retry added | Demo operator or test runner |

## Resource Bounds

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Failed patch's links | 16 staged, plus one prior link | Last staged link exceeds the event bound | No regex dispatch; existing shared budgets remain | Each run has the same fixed input; no new queue or retained data |

## Flow & State Gaps

The first successful rule must run before the link-bound rule. Recoveries do not match the firing-only rule (`correlia_server/tool/demo/inputs.dart:200-206`). Keep the long description: it still checks that normalization preserves the description while shortening its annotation (`correlia_server/tool/demo/observations.dart:115-121`; `correlia_server/tool/demo/evidence.dart:246-250`). Keep the concurrency test's two stacks and cleanup checks.

The rollback check no longer depends on the 20 ms regex deadline. It still runs under the 5 s pipeline evaluation budget, the staged commit's optional budget and the 8 s simulator budget (`correlia_server/lib/src/pipeline/query_lease.dart:3`; `correlia_server/lib/src/pipeline/pipeline.dart:45-46,324-325`; `correlia_server/lib/src/simulator/rule_simulation.dart:43-46`). Exceeding one can report `matcher_cutoff` or leave the rule unattempted, and the demo fails (`correlia_server/lib/src/matcher/matcher_evaluation.dart:608-611,638-640,664-677`; `correlia_server/lib/src/simulator/rule_simulation.dart:356-358`). This change accepts that margin. It leaves the query and webhook reply deadlines to #115.

## Mechanism Ledger

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Synthetic link-count failure | Yes | Keeps a visible validation failure in both real paths without a regex reply | The canonical link limit or matcher link semantics change |
| Runtime clock override or timeout retry | No | The demo will not need a capture. The matcher test already controls its worker clock (`correlia_server/test/unit/matcher/actions_test.dart:251-252`). | A separately approved change to #115 or production deadline policy |

## Risks / Trade-offs

The demo will no longer show an oversized capture. The matcher test keeps the real isolate and exact boundary, and the simulator unit test keeps the failure trace. Replay the 35 ms fault against both paths and remove the temporary fault afterwards.

## ADRs

- **In force:** ADR 0032 (whole-patch failure and regex bounds), ADR 0034 (shared evaluator and read-only simulation), ADR 0036 (query staging and leases).
- **To record:** None.

## Review scope

Check whether the tests still prove what they proved before, what remains dependent on machine speed, and whether production behavior is unchanged.
