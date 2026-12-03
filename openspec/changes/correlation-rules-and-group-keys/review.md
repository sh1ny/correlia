I'm marking this recheck as **changes applied (yes)**. Both required edits are now in the files. RC1 (M1) was already correct and is unchanged at `specs/correlation-rules/spec.md:149-159`. RC2 (M2) is now fixed: C10 at `design.md:115` is the exact replacement text from the previous recheck, so it now requires the pipeline change to decide correlation's budget and requires the preview's outcomes to match the pipeline's. I wrote no files. The full updated review is below.

---

# Review

## Metadata

- **Round:** 2, second narrow recheck of the required changes
- **Prior round:** Round 1 returned REVISE. Its one Critical, F1, was that the correlation-rules delta specified incident lifecycle that S1 excludes. It also had eight Moderates (F2–F9) and six Suggestions.
- **Round 2 (initial):** APPROVE_WITH_CHANGES. Every round-1 Critical and Moderate was fixed. Two new Moderates, M1 and M2, each came with one exact required edit (RC1, RC2). The changes were not yet applied.
- **Round 2, first recheck:** RC1 was satisfied. RC2 was not: C10 had been reworded and lost the budget decision and the parity requirement. Exact replacement text for C10 was given, and the edits were recorded as not applied.
- **This recheck (second):** checks only whether RC1 still holds and whether RC2 is now applied. It is not a new full review. The findings, checks and Suggestions of round 2 are kept below as they were. Notes from the rechecks are marked.
- **Reviewer:** fresh-context Claude reviewer (claude-opus-5-5), fixed read-only tools, no authoring transcript
- **Reviewed in this recheck:**
  - `openspec/changes/correlation-rules-and-group-keys/review.md` (round 2 with the first recheck)
  - `openspec/changes/correlation-rules-and-group-keys/design.md` (amended; `## Carried constraints` at `:104-115` and the mechanism ledger at `:211`)
  - `openspec/changes/correlation-rules-and-group-keys/specs/correlation-rules/spec.md` (amended; `:125-159`)
- **Reviewed in round 2 (initial):**
  - **Change artifacts** (untracked in the session's snapshot; read as the review subject):
    - `openspec/changes/correlation-rules-and-group-keys/review.md` (round 1)
    - `proposal.md`
    - `design.md`
    - `specs/correlation-rules/spec.md`
    - `specs/rule-simulator/spec.md`
  - **Schema:** `openspec/schemas/specwright/schema.yaml` (review artifact), `openspec/schemas/specwright/templates/review.md`
  - **ADRs and planning:**
    - `docs/adr/0017-alert-and-incident-state-model.md:39-141`
    - `docs/adr/0034-rule-simulator-and-event-classification.md:20,55`
    - `docs/adr/0032-matcher-rules-and-versions.md:16-18`
    - Supersession lines of every ADR under `docs/adr/`
    - `openspec/architecture.md:77,269-303`
    - `docs/plan/acceptance-scenarios.md:45-50`
  - **Source:**
    - `correlia_server/lib/src/ingest/bootstrap.dart:185-230,272-295,709-716`
    - `correlia_server/lib/src/ingest/config_repository.dart:60-107,149-244`
    - `correlia_server/lib/src/ingest/ingest_startup.dart:95-140`
    - `correlia_server/lib/src/ingest/matcher_content_digest.dart:10`
    - `correlia_server/schema/0005_secret_reuse.sql:33-47`
    - `correlia_server/schema/0019_query_matcher.sql:1-19`
    - `correlia_server/lib/src/matcher/matcher_condition.dart:70-124,449-548`
    - `correlia_server/lib/src/matcher/matcher_document.dart:190-269,440-475`
    - `correlia_server/lib/src/matcher/matcher_regex.dart:1-35`
    - `correlia_server/lib/src/matcher/matcher_regex_worker.dart:160-199`
    - `correlia_server/lib/src/matcher/matcher_evaluation.dart:640-689`
    - `correlia_server/lib/src/event/identity.dart:19-25,120-145,240-285`
    - `correlia_server/lib/src/ingest/icinga2/mapper.dart:112-125`
    - `correlia_server/lib/src/ingest/icinga2/stream/decoder.dart:380-393`
    - `correlia_server/lib/src/ingest/alertmanager_decoder.dart:186-301`
    - `correlia_server/lib/src/simulator/rule_simulator.dart:1-240`
    - `correlia_server/lib/src/simulator/rule_simulation.dart:150-449`
    - `correlia_server/lib/src/endpoints/rule_simulator_endpoint.dart:1-45`
    - `correlia_server/tool/simulate_cli.dart:55-235`
  - **Searches:**
    - `publisher_version` usages
    - writers of `ingest_active_config`
    - deletions of `ingest_config_snapshot` in `lib/` (none)
    - `parseResolved` and `withoutImport` callers
    - `MatcherRegexUnavailable` handlers
  - **Tracked status:**
    - The author checked the round-1 citations with `git ls-files`.
    - Shell is not available to this reviewer, so `git ls-files` could not be run. The files opened for the first time in round 2 are `matcher_evaluation.dart`, `ingest_startup.dart`, `matcher_regex.dart`, `matcher_content_digest.dart`, the ADRs and `architecture.md`. The session's git-status snapshot lists none of them as untracked or ignored.
    - Neither recheck opened any new source files.
  - **Skills** (read for the testing, model and migration consequences only):
    - `dart-use-pattern-matching`
    - `dart-write-documentation`
    - `dart-run-static-analysis`
    - `dart-add-unit-test`
    - `dart-build-cli-app`
    - `serverpod-overview`
    - `serverpod-endpoints`
    - `serverpod-models`
    - `serverpod-database`
    - `serverpod-migrations`
    - `serverpod-testing`
  - **Out of scope by instruction:** `## Release Notes` without a version bump (`proposal.md:48-54`) is the user's explicit request and is intentional. The missing PR reference cannot be known yet, so it is not a finding.

## Findings

### Required-change recheck

| Required change | First recheck | This recheck | Evidence |
|---|---|---|---|
| RC1 (M1): requirement "Evaluate policy from the supplied rule version" | Satisfied | **Satisfied** (unchanged) | Still word for word right after "An optional cap limits admission of new members" (`specs/correlation-rules/spec.md:149-159`). |
| RC2 (M2): carried constraint C10 | Not satisfied | **Satisfied** | C10 at `design.md:115` now matches the replacement text from the first recheck exactly. Details below. |

**RC1 (M1): still satisfied.**

- **Requirement** (`spec.md:151`): it limits contribution, crossing and admission functions to the threshold unit, host selector, count and cap of the rule version the caller supplies. It forbids reading the active snapshot or any rule version they did not receive. This pins D7/C7 (`design.md:74-80,112`) at the pure policy boundary, the same way `:47` and `:53-55` already pin keys.
- **Scenario "Two versions of one rule give their own admission answers"** (`:153-155`):
  - The candidate is 301 s after opening against a 300 s cap. Under `:131` that is past the deadline, so `not_admitting` is correct. The uncapped version returns `admit`, which matches `:133-135`.
  - A policy resolved by rule ID from the active document would fail this scenario.
- **Scenario "An edited or removed rule's earlier version still answers"** (`:157-159`):
  - It covers both the edit and the removal half of C7.
  - Its THEN can be asserted: a crossing for 2→3 at threshold 3, which agrees with `:109-111`, and the same result whichever snapshot is active.
- **Format:** the requirement has a happy-path scenario and an edge scenario, and its description is under 500 characters.
- **Neighbouring text is unchanged:** the cap requirement (`:129-147`) is the same as in the first recheck.

**RC2 (M2): now satisfied.**

C10 now reads (`design.md:115`):

> **C10:** The preview treats correlation like optional matcher work: it shares the simulation's regex allowance and optional cutoff and reports `failed` or `not attempted` rule outcomes. In the pipeline a skipped or failed correlation rule for an applied firing alert loses incident membership with nobody finding out, so the change that runs correlation in the pipeline must decide its budget and failure handling (for example a separate bounded allowance with retry or parking, never a silent skip) and amend `specs/rule-simulator/spec.md` so the preview's outcomes match it. Kind: deliberate gap. Destination: `ADR 0037`.

This is the first recheck's replacement text word for word. Its two conditions are now met:

- **(a) The budget decision is carried.** C10 now says the pipeline change "must decide its budget and failure handling". The later change can no longer just reuse the matcher's optional cutoff for correlation; it has to state whether correlation gets its own allowance. This closes M2's first consequence.
- **(b) The parity requirement is carried.** C10 now requires amending the rule-simulator spec "so the preview's outcomes match it". The weaker "reflect the relationship" wording is gone. Documented preview-only behaviour, such as `regex_budget` or "not attempted", no longer meets C10, which matches the mechanism ledger's drift warning (`design.md:211`). This closes M2's second consequence.

**The format is correct:**

- C10 comes right after C9 (`:114`).
- It has a Kind (`deliberate gap`) and a Destination (`ADR 0037`), as `schema.yaml:529-534` requires for a carried deliberate gap.
- It does not reverse any `Chosen by: user` decision or add a new design decision.

### Round-2 findings

#### Critical (blocking)

None.

#### Moderate

**M1. D7/C7 ("the opening rule version governs threshold, host selector and cap") is not proven at the pure policy boundary. Keys are proven there; policy is not.** *(First recheck: resolved by RC1. Second recheck: still resolved.)*

- **Keys are pinned.** The delta requires keys to come "from the supplied rule's grouping, not from an active or stored rule it did not receive" (`specs/correlation-rules/spec.md:47`), and a scenario pins it (`:53-55`).
- **Policy is not pinned.** No requirement or scenario says the contribution, crossing or admission functions take their unit, host selector, count and cap from a rule version the caller supplies:
  - "Count threshold contributions per rule" (`:93-115`) says nothing on this.
  - "An optional cap limits admission of new members" (`:129-147`) says nothing on this.
- **Consequence:** an implementation could resolve policy by rule ID from the active correlation document and pass every scenario here. `incident-state-and-lifecycle` could then not honour D7, which is Chosen by user, with Important: yes and high reversal cost (`design.md:74-80`). For example, it could not keep an uncapped incident uncapped after a publication adds a cap. Detecting that would mean reworking a contract this change was meant to establish. This is the "protect rule policy across publication" invariant at the pure boundary.
- **Destination:** a new requirement in this change's delta spec. See RC1.

**M2. The preview treats correlation as optional, budgeted work. The pipeline consequence of that is not carried.** *(First recheck: partly resolved. C10 existed but did not carry the budget decision or the parity requirement. Second recheck: resolved. C10 at `design.md:115` is now the exact replacement text.)*

- **What the design decides:** correlation shares the simulation's regex allowance and optional cutoff. After the cutoff, correlation rules are "not attempted"; a sticky allowance makes later regex rules `failed: regex_budget` (`design.md:184,193,200`; rule-simulator delta `:41-51`). Its own ledger says execution/simulator drift "would let an operator approve the wrong rules" (`design.md:211`; cited as `:210` in round 2 before the C10 line was added).
- **Why the pipeline cannot copy it:** in the matcher, a skipped rule only drops an optional enrichment (`matcher_evaluation.dart:660-673`). In the pipeline, a correlation rule that is skipped or failed for an applied firing alert means a lost incident membership. Nobody would find out: no incident, no crossing, no notification. ADR 0017 requires the pipeline writer to compute "the groups the correlation rules compute for the event" (`0017:106-108`).
- **What is missing:**
  - Nothing in `## Carried constraints` (`design.md:104-114`) says correlation's budget and failure handling in the pipeline is undecided.
  - Nothing says the preview's outcomes must be revised to match that decision.
- **Consequence:** a later change could reuse the matcher's optional cutoff for correlation and silently drop memberships under load. Or it could give correlation its own allowance, and the specified `regex_budget` outcome would then be a preview-only artefact.
- **Process:** under `schema.yaml:529-534`, an uncarried deliberate gap is Moderate.
- **Destination:** ADR 0037. See RC2.

#### Round-1 status (from round 2)

| Round 1 | Status | Evidence |
|---|---|---|
| F1 (Critical): lifecycle in the delta spec | **Fixed** | The cap requirement is now pure policy (`specs/correlation-rules/spec.md:129-147`). Keys come from the supplied rule (`:47`, `:53-55`). Contribution scenarios are stated as function outputs (`:101-107`). C3 hands links and state to the later change (`design.md:108`). |
| F2: one admitting incident, irreversibility | **Fixed** | C3 (`design.md:108`): irreversible end of admission, a shared group lock, a persisted marker, and the unique index over admitting incidents. |
| F3: which policy version governs an open incident | **Fixed** | D7 (`design.md:74-80`, Chosen by user), its summary row (`:96`), and C7 (`:112`). |
| F4: unbounded successors and window | **Fixed** | Window defined (`spec.md:95`, `design.md:44`). C8 (`design.md:113`). |
| F5: canonical form | **Fixed** | D1 (`design.md:27`). Scenario "Explicit defaults canonicalize" (`spec.md:25-27`). |
| F6: regex isolation claim, 64 KiB citation, edge scenarios | **Fixed** | `design.md:184,191`. Rule-simulator delta `:45-51`. |
| F7: silent `distinct_hosts` | **Fixed** | Rule-simulator delta `:31,53-55`. `design.md:201`. |
| F8: partial re-fire while open | **Fixed** | C4 (`design.md:109`). Open Questions (`:233`). |
| F9: separate selector catalog | **Fixed** | C9 (`design.md:114`). Context reworded (`:19`). |
| S-a: test helpers set `'3'` | Open, a tasks concern | See S1 below. |
| S-b: Release Notes | Intentional per the user | Not a finding. |
| S-c: SHALL wording and re-crossing | Fixed | `spec.md:95,113-115` |
| S-d: truncation and empty-label scenarios | Fixed | `spec.md:61-63,81-83` |
| S-e: COR-1/COR-6 "uncapped" | Fixed | `docs/plan/acceptance-scenarios.md:45,50` |
| S-f: matcher changes stay additive | Fixed | `design.md:19` |

**Checks that passed in round 2:**

- **No stored-content reader breaks.**
  - The canonical snapshot omits empty sections (`bootstrap.dart:217-227`).
  - Matcher section compare and CAS (`config_repository.dart:190-215`).
  - Activation refuses stored content (`:216-230`).
  - The only active-config writer is the publication path (`config_repository.dart:350`).
  - The fence fires on snapshot and commitment inserts (`0005_secret_reuse.sql:42-47`).
  - Together these mean a v3 publisher cannot erase or re-activate around a correlation section.
- **D6 uses the real lock.** It names "the existing publication advisory lock", which `0019_query_matcher.sql:1` takes with the same key as `matcher_content_digest.dart:10`.
- **The shared, sticky regex allowance is real.** The design relies on it (`matcher_regex_worker.dart:172-197`). A matcher-stage regex failure does not stop later rules (`rule_simulation.dart:317-319`). The pipeline does the same (`matcher_evaluation.dart:663-665`), so the preview's final event matches the pipeline's within ADR 0034:55's stated limits.
- **Partial supersession has precedent.** ADR 0037 superseding only ADR 0017's one-open-incident rule follows ADR 0026 and ADR 0033 (`docs/adr/0026…:5`, `0033…:5`).
- **The tuple size bound is not reachable.** The tuple encoder's 1 MiB bound (`identity.dart:19,264-266`) is far above eight bounded group parts.
- **Requirement coverage.** Every requirement in both deltas has a happy-path scenario and a failure or edge scenario. Every THEN can be asserted. Descriptions are at most 500 characters. *(Both rechecks: still true with the RC1 requirement added.)*
- **Decision summary is complete.** It has one row for each of S1–S4 and D1–D7.

#### Suggestions

These are carried unchanged and were not rechecked. They are not required changes.

- **S1. Update the test helpers when the gate rises to 4 (carried from round 1, S-a).** These helpers set `'3'` and will fail once the gate is 4:
  - `test/db/decoder_dispatch_test.dart:205`
  - `test/db/matcher_reserved_label_test.dart:108`
  - `test/e2e/ingress_e2e_test.dart:287`
  - `test/e2e/secret_store_e2e_test.dart:176`
  - `test/plugin/fileless_worker_test.dart:202`

  The tasks should route them and `config_repository.dart:170` through one shared constant.
- **S2. Carry correlation through the runtime copy.** `IngestBootstrap._runtime`/`withoutImport()` rebuilds the configuration field by field (`bootstrap.dart:185-204`), and startup keeps that copy (`ingest_startup.dart:123`). The tasks should carry the correlation document through it, with a test that `withoutImport().snapshotId == snapshotId`. Otherwise the runtime copy silently drops the section from `publicJson` and `snapshotId` (`bootstrap.dart:217-230`).
- **S3. Name what ends admission in C3.** C3 (`design.md:108`) says admission ends irreversibly and a marker is persisted, but not what sets the marker. Round 1's text named the trigger. Suggest: "…the lifecycle writer sets a persisted admission-closed marker under that lock when it first opens a successor for a new member that the policy returned `not_admitting` for…".
- **S4. Add the group-by edit case to C4.** After a D30 group-by edit, an active member's next firing observation computes the new key. Under ADR 0017:106-108 it would also join the newly keyed incident, so one alert would be a member of two incidents of the same rule. That is consistent with S3 but sits uneasily with COR-5's "Re-sent firing observations do not roll an active alert into a new incident" (`acceptance-scenarios.md:49`). Suggest adding to C4: "…and whether an active member's observation after a group-by edit also joins the newly computed group."
- **S5. Cover the out-of-range cap.** The "Invalid cap" scenario (`spec.md:145-147`) omits the out-of-range value that `design.md:195` rejects. Suggest "a zero, negative, non-integer or above-2147483647 `max_open_seconds`".
- **S6. Fix the "No rules are active." note for opt-in previews.** With correlation opt-in, the existing note (`rule_simulation.dart:403-404,420-421`) is misleading when matcher rules are empty but correlation rules exist. The tasks could reword it for opt-in results only. Non-opt-in output must stay unchanged (rule-simulator delta `:17-19`).

## Verdict

- **Round 2 (initial):** every round-1 Critical and Moderate was fixed, and no Critical remained. Two new Moderates each had an exact, local edit: M1 adds one spec requirement for an existing user decision, and M2 adds one carried constraint. Neither reverses a `Chosen by: user` decision or adds a new design decision.
- **First recheck:** RC1 was applied exactly and closed M1. RC2 was only partly applied: the C10 paraphrase dropped the budget decision and weakened "match" to "reflect the relationship". The verdict stayed the same and RC2 stayed open with replacement text.
- **This recheck:**
  - RC1 is still applied exactly (`spec.md:149-159`). M1 stays closed.
  - RC2 is now applied exactly (`design.md:115`). C10 requires the pipeline change to decide correlation's budget and failure handling, and requires the preview's outcomes to match. M2 is closed.
  - No Critical or Moderate finding is open. Suggestions S1–S6 are still non-blocking and are mostly for the tasks.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **(M1) `specs/correlation-rules/spec.md`: insert this requirement after the requirement "An optional cap limits admission of new members" (after line 147).** *(First recheck: **satisfied**, inserted word for word at `spec.md:149-159`. Second recheck: **still satisfied**.)*
   ```
   ### Requirement: Evaluate policy from the supplied rule version

   Threshold contribution, crossing and admission functions SHALL use only the threshold unit, host selector, threshold count and cap of the rule version their caller supplies. They SHALL NOT read the active snapshot or any rule version they did not receive, so a later publication cannot change their result for a supplied version.

   #### Scenario: Two versions of one rule give their own admission answers
   - **WHEN** the same opening and candidate observed times are evaluated for a new member observed 301 seconds after opening, once with an uncapped version of a rule and once with a later version of the same rule ID capped at 300 seconds
   - **THEN** the uncapped version returns `admit` and the capped version returns `not_admitting`

   #### Scenario: An edited or removed rule's earlier version still answers
   - **WHEN** a publication changes a rule's threshold count from three to five, or removes the rule, and a caller then evaluates a count move from two to three with the earlier rule version
   - **THEN** the function reports a crossing, and its result is the same whichever snapshot is active
   ```

2. **(M2) `design.md`: carried constraint C10 after C9.** *(First recheck: **not satisfied**. The paraphrase dropped the budget decision and replaced "match" with "reflect the relationship". Second recheck: **satisfied**. C10 at `design.md:115` now matches the text below word for word and meets both conditions: (a) the pipeline change decides correlation's budget as well as its failure handling, and (b) the rule-simulator spec is amended so the preview's outcomes match the pipeline's.)*
   > - **C10:** The preview treats correlation like optional matcher work: it shares the simulation's regex allowance and optional cutoff and reports `failed` or `not attempted` rule outcomes. In the pipeline a skipped or failed correlation rule for an applied firing alert loses incident membership with nobody finding out, so the change that runs correlation in the pipeline must decide its budget and failure handling (for example a separate bounded allowance with retry or parking, never a silent skip) and amend `specs/rule-simulator/spec.md` so the preview's outcomes match it. Kind: deliberate gap. Destination: `ADR 0037`.

CHANGES_APPLIED: yes

## Rebuttals

- **Round 1:** no rebuttals. Every round-1 finding was handled by revising the artifacts, as the status table under Findings records.
- **Round 2:**
  - No rebuttals were recorded for M1 or M2.
  - First recheck: the C10 paraphrase was not recorded as a rebuttal, and the artifacts gave no reason for dropping the budget and parity wording.
  - Second recheck: the author replaced C10 with the required text instead of rebutting it. Nothing remains open for a rebuttal.