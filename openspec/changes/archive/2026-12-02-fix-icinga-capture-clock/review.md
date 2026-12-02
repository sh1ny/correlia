# Review

## Metadata

- **Round:** 2
- **Prior round:** 1 (`APPROVE_WITH_CHANGES`, one required change)
- **Reviewer:** rechecking Claude reviewer (Claude Code, claude-opus-5-5)
- **Reviewed:** `openspec/changes/fix-icinga-capture-clock/review.md` (round 1); `openspec/changes/fix-icinga-capture-clock/design.md`; `correlia_server/lib/src/ingest/icinga2/stream/decoder.dart:170-344`. The git status at session start lists only the untracked change directory, so the decoder in the worktree matches the design's stated base, `ec2187c`.

## Findings

### Critical (blocking)

None.

### Moderate

**M1 (round 1): resolved.** The design's citation was too narrow. It did not reach the point where the top-level wire `timestamp` is read. The second bullet under `## Context` (design.md:21) now cites `decoder.dart:184,197,331`, which is exactly the replacement round 1 required. Each of those lines matches its role in the claim:

- **Wire read:** `decoder.dart:184` reads the top-level wire field: `final upstream = _time(document, 'timestamp', 'timestamp');`.
- **Pass to `_infoObservation`:** `decoder.dart:197` passes `upstream` into `_infoObservation` on the non-`StateChange` branch: `result = _infoObservation(type, document, request, receivedAt, upstream);`. That argument binds to the `StreamKeyTime timestamp` parameter at `decoder.dart:281`.
- **Use as source time:** `decoder.dart:331` uses it as source time: `sourceTime: timestamp.toTimestamp(),`. `AcknowledgementSet` reaches this return through the case at `decoder.dart:290-297`.

The cited lines now show a complete chain, from the field D1 rewrites to the `sourceTime` that the lateness classifier reads. A reader can check the D1 premise against the citation alone. Line 281 is not cited, but that does not weaken the chain: lines 197 and 331 together make the parameter binding plain.

The rest of the chain round 1 verified is unchanged and still correct. That covers the receipt stamp, the receipt used by `query_lease.dart:253-257`, and the 7-day horizon in `pipeline.dart:46-65`.

### Suggestions

Round 1's suggestions were non-blocking. Their state in the current design.md:

- **S1. Spell out the regression assertions.** Round 1 suggested a fixed far-future `T` as both sender time and receipt, the late/ready classifier assertions, an equality check on the replay's `sourceTime`, the "only `timestamp` differs" check, and microsecond tolerance or whole-second `T`. **Not adopted:** design.md:92 still says only that the regression "checks the real classifier at a far-future receipt". The suggestion is still non-blocking, but the tasks or the apply step should pick it up so the regression is sure to catch a helper that ignores its argument or uses the wall clock.
- **S2. Record the suite scan in the design.** **Not adopted:** design.md:7 is still uncited. Round 1's scan found no other capture user exposed to the live clock. It covered `icinga2_stream_pipeline_test.dart:541`, `icinga2_stream_backpressure_test.dart:56,167-173`, `decoder_dispatch_test.dart:271-273`, `icinga2_stream_pipeline.dart:123`, and the e2e tests at `:454,537,602`. That result still stands.
- **S3. Make the T3 triage wording precise.** **Not adopted:** design.md:9 still reads "No change to scheduling or event barriers." Round 1 found the reordered `services` assignment safe against the `releaseSync` barrier, so this is only a wording mismatch with the Flow section (design.md:81).
- **S4. Clarify "latest real `AcknowledgementSet`".** **Not adopted:** design.md:28 still uses that phrase. It is unambiguous today because `2.16.6/events.ndjson` has exactly one `AcknowledgementSet`, at line 8. Wording it as "from `streamCaptures.last`" would still help.

Round 1's "checked and sound" items need no recheck, because nothing they rely on has changed. They covered redaction and freshness coverage, the sender/receipt ordering, the absence of key collisions in the escaped case, and C1 having a single destination.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. (Round 1) Extend the decoder citation in design.md `## Context` to `correlia_server/lib/src/ingest/icinga2/stream/decoder.dart:184,197,331`. **Applied and verified** at design.md:21 against `decoder.dart:184`, `:197` and `:331`.

CHANGES_APPLIED: yes

## Rebuttals

None.