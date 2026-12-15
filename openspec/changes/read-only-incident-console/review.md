# Review

## Metadata

- **Round:** 2 (round 2 recheck, Required Changes only; not a new design round)
- **Prior round:** Round 1 returned REVISE. Its one Critical was that the member continuation fence rejected pages on every new join in the hot group. It also raised 13 Moderate findings and 5 Suggestions. The first round 2 pass returned APPROVE_WITH_CHANGES with three Required Changes outstanding.
- **Reviewer:** Claude session (claude-opus-5-5), read-only, for this recheck. The first round 2 pass was a fresh-context Claude session (claude-opus-5-5), also read-only. Neither pass ran tests, queries or benchmarks, and neither had a shell. This change folder is untracked, so the recheck compared the current text with the Required Changes and not with a diff.
- **Reviewed:**
  - **Round 2 recheck:**
    - the current `review.md`, `design.md`, `specs/change-feed/spec.md` and `specs/operator-console/spec.md`
    - the review template
    - `correlia_server/lib/src/incident/incident_store.dart:320-451`
    - `correlia_server/lib/src/incident/incident_operator_writer.dart:140-489`
    - `correlia_server/lib/src/incident/incident_batch.dart:170-359`
  - **First round 2 pass, change artifacts:** `proposal.md`, `design.md`, `specs/change-feed/spec.md`, `specs/operator-console/spec.md`, the round 1 `review.md` and `.openspec.yaml`.
  - **First round 2 pass, project docs:** main specs for `change-feed` and `operator-console`; `openspec/schemas/specwright/schema.yaml` and the review template; `openspec/specwright.yaml` (release settings and decision mode); ADR 0042, plus the ADR index, which has no existing 0043.
  - **First round 2 pass, source:**
    - `correlia_server/lib/src/feed/feed_reader.dart`
    - `correlia_server/lib/src/incident/incident_batch.dart:170-359`
    - `correlia_server/lib/src/incident/incident_operator_writer.dart:140-489`
    - `correlia_server/lib/src/incident/incident_store.dart:160-451`
    - `correlia_server/lib/src/incident/incident_writer.dart:493-517`
    - `correlia_server/lib/src/incident/incident_decider.dart:236-320`
    - `correlia_server/lib/src/pipeline/pipeline.dart:490-512`
    - schema steps 0007 (line 21), 0023, 0024 (lines 1-40) and 0025
    - `correlia_server/test/load/incident_hot_group_test.dart:30-59,180-209`
    - `correlia_flutter/lib/src/alert_feed_controller.dart` (search only)
    - `maxRequestSize` in `correlia_server/config/*.yaml`
  - **First round 2 pass, skills:** the ten project skills named in that request.

## Findings

### Round 2 recheck: disposition of Required Changes

| Required Change | Disposition | Evidence |
|---|---|---|
| 1. A merge back is a rejoin that trips the member fence (Moderate 1) | **Applied** | `design.md:233` makes a move onto a departed destination row a rejoin. It preserves first join and first placement, including NULL, and clears the departure fields. It sets the row's last reorder and the destination's watermark to the move version. Insert or rejoin is decided in the write's conflict branch, not from the in-memory replacement, and the write returns the reorder version so the watermark advances in the same transaction. This fits the existing `ON CONFLICT(incident_id,alert_id) DO UPDATE` at `incident_store.dart:446-451`. CF28 is at `specs/change-feed/spec.md:123-125` and has all three required outcomes. |
| 2. Name and schedule the read that refreshes an open panel's Related list (Moderate 2) | **Applied, reworded** | `design.md:229` reads Related on the first member page and lets the batched refresh request it, even with no member IDs. It queues that refresh on each safety pull, on an eligibility change of a known related ID, and on a visible link effect naming the expanded incident. The safety pull covers successor links that do not advance the predecessor's version (`incident_batch.dart:328-336`). `design.md:243` applies the result through the panel's generation. CF27 (`specs/change-feed/spec.md:70-72`) and UI12 (`specs/operator-console/spec.md:71`) cover the expanded case. |
| 3. State which run the drain limit is measured against (Moderate 3) | **Applied through D9** | `design.md:100` limits both new-server medians, with and without readers, to one second above the `4bd68004` median without readers. It requires zero charged retries in every run. D8 (`design.md:92`) defers to D9, and the final benchmark (`design.md:364`) uses that comparison over at least three rotated rounds. The summary has a separate D9 row (`design.md:122`). |

**Decision ownership for change 3:** The original edit asked for the owner's answer before changing D8. The revision instead keeps the baseline out of D8, which stores the owner's scale and load decisions. D9 records the baseline as an agent decision at the direction of Ormy, the coordinator. It says the owner did not choose it and can change it at design approval (`design.md:104,126`). This resolves the attribution concern, but it is not owner approval of the baseline. Present D9 explicitly at design approval.

The recheck found no new Critical or Moderate issue in the changed passages. The first-pass findings are kept below as written. All three Moderate findings are now closed, as is the remaining part of round 1 M8. The Suggestions were not rechecked and remain optional.

### Disposition of round 1 findings

| Round 1 | Disposition | Evidence in the revision |
|---|---|---|
| Critical 1, member paging stalls on new joins | **Fixed** | D4 and "Member writes and reads" now keep a placement sequence and a reorder version separately. A new placement never moves the reorder state, and the fence checks only rows inside the token's placement interval. A rebase skips the shown IDs in one bounded read. CF15 is limited to the cohort, and CF22 and CF24 were added. The COR-6 workload only adds firing joins: 2 × 20 alerts per wave, 250 waves, and no clears (`incident_hot_group_test.dart:41-43,187-196`). Under that workload the fence no longer fires at all. Even under continuous reorders, each rebase returns a coherent page of unseen rows, so paging always makes progress. Finding M1 below covers one write path the fence still misses. |
| M1, "Delayed" untrue on Incidents | **Fixed** | Incidents stays Live on successful reads. On Alerts a held-back episode starts only when no cursor advance, change or reload happens, and UI26 states this. |
| M2, resolved incident with a removed or edited rule | **Fixed** | INC13 has endings for edited and removed rules. UI10 covers both, including the precedence of "It does not reopen." The wording describes a necessary condition, which still holds under the cap check in `incident_decider.dart:297-316`. |
| M3, read limit refuses the console's own reads | **Fixed** | D7 adds a typed busy result, per-tab serialization and a 500 ms retry. CF25, CF26 and UI33 cover them. |
| M4, reopen evidence not indexed | **Fixed** | D2 adds a separate `reopened` index, and the Mechanism Ledger includes it in the benchmark. |
| M5, D2 misstates the starting index | **Fixed** | D2 now cites `0007_icinga2_reconcile.sql:21`, which matches the file. The planning note says the fixture lacked that index. |
| M6, `known` cache stamp | **Fixed** | The stamp is removed. Each read carries the full current window, and CF27 covers facts that change without a version step. CF27 is accurate: a `resolved` or `closed` predecessor link does not advance the predecessor's version (`incident_batch.dart:328-336`). Finding M2 below covers the expanded-panel side. |
| M7, reconnect replays the ledger | **Fixed** | The client takes a fresh snapshot on reconnect and when a page reports `more`. Open panels are refreshed rather than replayed. |
| M8, load check narrower than the shipped work | **Partly fixed** | Three runs, mixed read types and numeric limits for drain time and charged retries were added. The run that the drain limit is measured against is still ambiguous (M3 below). |
| M9, first load at 10x history | **Fixed** | D8 adds a pass/fail first load at 100,000 incidents during correlation, with an explicit ceiling chosen by the owner. |
| M10, unchanged requirement contradicted | **Fixed** | "Connection loss is visible and recovered" appears under MODIFIED, limited to transport loss, with both scenarios. |
| M11, missing scenarios | **Fixed** | CF16, CF23, CF24, UI34 and UI35 were added. The `known` and `through` inputs no longer exist. |
| M12, owner decisions pending | **Fixed** | D3, D4, D5, D7 and D8 are recorded as chosen by the user on 2026-12-14. The busy and deadline behavior and the load ceiling are now decisions. |
| M13, visibility rule for ledger kinds | **Fixed** | C8 was added, with ADR 0043 as its destination. |
| Suggestions 1–5 | **Fixed** | 1: the first page sets the cohort in one view. 2: UI32 and the diagram cover a first-load transport failure. 3: the ADRs section explains how ADR 0003 relates to D34. 4: the Risks section adds the processor and receipt fences. 5: Resource Bounds finds links in both directions. |

### Critical (blocking)

None.

### Moderate

1. **A merge back into an incident can reactivate a departed row without tripping the member fence ("Member writes and reads", D4, CF15).** *Round 2 recheck: closed by Required Change 1.*
   - **How it happens:** ADR 0042 lets an operator split a member out of D into child C, then merge C back into D, because both incidents are open and share a rule. The mover builds each destination row blindly as a new member with first join set to the action time (`incident_operator_writer.dart:438-450`). The shared upsert then keeps the stored `first_joined` but reactivates the row and overwrites its departure-time columns (`incident_store.dart:446-451`). In D, the alert's departed row therefore becomes firing again.
   - **Gap:** The design gives a merge "each incident's next move version" as its placement, and records a reorder only "when an already held row changes". It does not say that the operator mover must find out whether the destination row already existed. The current mover has no way to know.
   - **Consequence:** If the writer stamps a placement but no reorder, a reader holding a D continuation will:
     - silently miss or repeat that alert, because its row jumps from the departed section to the firing section;
     - or see it drop out of the cohort and be counted as a new member behind "Show them".

     CF22 and UI18 promise exactly the opposite.
   - **Fix:** In "Member writes and reads", state that a move onto an existing destination row is a rejoin. It keeps placement and first join, clears the departure fields, and stamps the move version as the row's last reorder and the destination's reorder watermark. Existence must come from the write itself (for example `RETURNING`), not from the in-memory replacement. Add a change-feed scenario for a split followed by a merge back while a D continuation is held.

2. **Nothing says which read refreshes an expanded incident's related list (Read contracts: Incident projection, "Members while reading"; CF27; UI12).** *Round 2 recheck: closed by Required Change 2.*
   - **Evidence:**
     - Related lists are read "lazily for open panels in the member read, not per summary on every pull".
     - Loaded-row refreshes are described for member and cross-membership changes, not for relations.
     - CF27 promises "the next current read" reports a new successor link or a linked peer crossing.
     - A new successor link is written as an effect on the successor, not the predecessor (`incident_batch.dart:328-336`). So nothing in the design wakes the predecessor's panel.
   - **Consequence:** An expanded resolved predecessor keeps a stale Related list until it is collapsed and reopened. A linked peer that has crossed stays plain text even though it is now listed. CF27 cannot be mapped to a definite test because the read it refers to is unspecified.
   - **Fix:** Name the read that returns an open panel's Related list. Refresh it at every safety pull, and whenever a list read changes the eligibility of a related ID or carries a link effect naming the expanded incident. Extend CF27 and UI12 to cover an expanded incident.

3. **The drain limit in D8 does not say which run it is measured against (D8, final benchmark).** *Round 2 recheck: closed by Required Change 3 through D9.*
   - **Evidence:** D8 allows drain to be "at most one second above control". The benchmark has two runs without readers: `4bd68004` and the new server without readers. It says only to "compare changed writer overhead separately".
   - **Consequence:** If the limit is measured against the new server without readers, the added writer cost has no pass criterion. That cost includes a new partial covering index and a new `reopened` index on every incident ledger insert (10,001 in COR-6), new membership columns, the reorder index and watermark updates. This was the gap in round 1's M8.
   - **Note:** D8 is `Chosen by: user`, so this change must go to the owner before it is applied. *Round 2 recheck: the baseline is now in D9, reserved for the owner's reconsideration at design approval.*

### Suggestions

1. D7 says reads are serialized "within a tab", but Resource Bounds says "One incident RPC is in flight per browser". Separate tabs cannot coordinate without new machinery. Say "per tab" in both places.
2. The T2 diagram's `Live --> Delayed: missing read or held watermark` applies a held watermark to both lists. Label the held-watermark edge as Alerts only to match UI26.
3. State where the "Show them" count comes from. It can be derived as the projection's retained total minus the accepted cohort count, because rows are not deleted before M10. Also say how the count behaves for a frozen expansion, which has no projection.
4. `pipeline.dart:500-506` begins with an unrelated test hook. The processor marker is at lines 502-506. The fence it sets fires only when a raw row leaves `pending` (`0024_incident_pipeline.sql:22-23`). That is enough because incident writes share that transaction under ADR 0040. Say so next to the fence bump.
5. Full-window replies are sent on every pull, but Resource Bounds sets no byte bound for them. The benchmark records reply bytes. Add a ceiling there, or say the 300 ms p95 limit governs it.

**Test readiness of the planned INC scenarios (first round 2 pass, before CF28 was added):**
- Every scenario ID in the State coverage table exists: UI1–UI35 and CF1–CF27.
- Every INC1–INC60 state maps to at least one scenario.
- Every scenario has a trigger and an assertable outcome. Time-dependent ones (UI7, UI10, UI26, UI31) depend on the injected clock in "Time and tests".
- Ordering cases (CF8, CF13, CF21, CF26) depend on independent connections and barriers, which the design provides.
- UI29–UI31 can be tested in code: overflow checks at the breakpoints, semantics and focus tests, and a real-browser integration run. Only the comparison against private mockups is a judgment that needs a person. When tasks are written, keep it a `[user]` task separate from the scenario rows.

**Round 2 recheck addition:** CF28 has a definite trigger and three assertable outcomes. Include it when tasks are mapped to change-feed scenarios.

**Checks that held in the first round 2 pass:**
- The access policy still runs before input or database work.
- Note text, rule bodies, raw payloads and configuration IDs stay out of the browser contract.
- Request sizes for a 10,000-ID rebase fit within the configured `maxRequestSize` of 2,621,440 bytes in development and test.
- The upsert already keeps `first_joined` on conflict (`incident_store.dart:446-451`), so "First placement never changes" can be implemented as designed.
- Step 0026 and ADR 0043 are the next free numbers.
- Releases are off, so the proposal correctly has no Release Notes section.

## Verdict

This is the round 2 recheck. All three Required Changes are in place and no blocking or Moderate finding remains open. The passing recheck retains the round 2 verdict. It does not replace the owner's design approval, where the D9 baseline remains open to change.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **Applied.** In `design.md`, "Member writes and reads", define a move onto a departed destination row as a rejoin. It preserves first placement and first join, clears the departure facts, and stamps the row's last reorder and the destination's watermark with the move version. Existence is learned from the write itself. Add CF28 to `specs/change-feed/spec.md`.
2. **Applied.** In `design.md`, "Incident projection", refresh an open panel's related list at each safety pull, when a related ID's eligibility changes, and when a link effect names the expanded incident. Extend CF27 and UI12 to cover an expanded incident.
3. **Applied through D9.** Measure the one-second drain allowance against `4bd68004` without readers, for the new server both with and without readers, and require zero charged retries. Update D8, the final benchmark paragraph and the Decision summary. The baseline is recorded as the coordinator's choice and reserved for the owner's reconsideration at design approval.

CHANGES_APPLIED: yes

## Rebuttals

None. The author applied all three Required Changes and did not rebut any finding.