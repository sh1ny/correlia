# Review

## Metadata

- **Round:** 3 (focused recheck)
- **Prior round:** round 2 in `review.md`, APPROVE with five optional suggestions (S1–S5)
- **Reviewer:** Claude (Opus 5.5), read-only. I ran no tests and made no edits.
- **Scope:** the owner's manual-close amendment (proposal S10) and round 2 suggestions S1–S5. I reopened nothing else from round 2.
- **Change files read:** `proposal.md`, `design.md`, `review.md`, `tasks.md` and all six spec deltas
- **Baseline specs read:** `incident-lifecycle`, `incident-output`, `output-delivery` and `incident-correlation`, compared only where this recheck touches them. I searched `integration-nats` for the subject contract.
- **Code read:**
  - In full: `incident_writer.dart`, `queue_intents.dart`, schema steps 0001, 0023 and 0024
  - In part: `incident_store.dart`, `incident_processing.dart`, `pipeline.dart`, schema step 0022, `plugins/output-nats/publish.go`, `incident_ledger_test.dart`
- **Docs read:** the subscriber, repair and delivery inspection sections of `docs/ingest-pipeline.md`, plus searches of ADRs 0037–0040 and `openspec/architecture.md`
- **Skills read:** all four listed
- **Limits:** I had no git command to confirm that cited files are tracked. I checked the owner's choice against your handoff and `proposal.md` S10, not the original message.

### Manual-close amendment

| Check | Result |
|---|---|
| Manual-close policy (D6) | Consistent. The baseline requirement is unchanged: firing members stay active and admission ends. T72 checks closes from both `open` and `resolved`, and that firing members stay attached. |
| Version and effect | Consistent. The writer already raises the version once and writes one `closed` entry (`incident_writer.dart:511-528`). D7 adds one snapshot at that version. A close cannot cross the threshold, so one message is the maximum. |
| Already closed | Consistent. The writer returns `alreadyClosed` before it checks the version (`incident_writer.dart:503-510`), and D4 checks status before versions. D7 reads capacity only after incident work, so a full queue cannot hide `already_closed`. T73 covers a new key with a stale version. |
| Idempotency | Consistent. The receipt is compared before state, storage refresh and capacity. A lost reply therefore returns the saved result, even when the queue is now full. A refusal rolls back the reservation, so the key stays usable. |
| Locks | Consistent. A close takes its bucket and one incident row, and no alert locks. It then follows the same outbox, registry, capacity and commitment order as merge and split. The pipeline takes the outbox relation, capacity and commitments in that order (`pipeline.dart:547-583`). |
| Rollback and capacity | Consistent. A full lane under either overflow policy, or a full retained budget, rolls back the incident, ledger, receipt and copies without counting a discard. The modified storage requirement names close alongside merge and split. T74 covers refusal and retry. |
| Message contract | Consistent. `cause_event_id` is null, `related_incident_id` is absent, and actor, notes, request key and member data are omitted. The NATS plugin already accepts `closed` and does not read the cause (`publish.go:54-63`). |
| Silent actions | Consistent across D7, the publish requirement and the lifecycle link rule. |
| Later changes to a closed incident | No conflict. Pipeline entries for members still attached continue to publish at higher versions with closed status. |

T72–T74 match their scenario titles and requirements exactly. Task 4.3 covers them before implementation in 4.5. Constraints C8 and C10 point to the renamed requirements.

### Round 2 suggestions

| Item | Result |
|---|---|
| S1 ledger scenario | Resolved. It now says "the following effects" and lists the 12 that the existing test covers. The new kinds have their own scenarios. |
| S2 action time | Resolved. Split opening is in the lifecycle delta, manual crossing is in the correlation delta, and task 1.1 carries both to ADR 0042. |
| S3 validation code | Resolved. The scenario reports `invalid_input`, its title now says "parameters", and T6 matches. |
| S4 citations | Resolved. `0023_incidents.sql:86-87` is the active-membership index. `incident_store.dart:286-303` is the flush that writes inactive rows before active ones. |
| S5 documentation | Resolved. The repair exclusions name both tables, correctly conditioned on step 0025. The query selects `COALESCE(message_id, event_id) AS message_id` and keeps `event_id`. |

On S5, `message_id` has existed since step 0024, so the query works today. It returns the event ID for alert copies, and the effect UUID for incident copies, including operator copies with a null event.

## Findings

### Critical

None.

### Moderate

None.

### Suggestion

None.

## Verdict

The manual-close amendment is consistent across the proposal, design, spec deltas, tasks and current code. All five round 2 suggestions are resolved. The subscriber guide still describes only pipeline messages, which is correct until the build. D7's documentation work and task 4.5 schedule that update. Build authorization remains a separate owner decision.

VERDICT: APPROVE
CHANGES_APPLIED: n/a

## Required Changes

None.

## Rebuttals

None. The author applied all five suggestions, and I have no disagreement with how they were applied.