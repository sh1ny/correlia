# Review

## Metadata

- **Round:** 2 of at most 2. Both rounds are done. A short check of the last edits followed and is not a third round.
- **Prior round:** Round 1 ended in REVISE with two blockers: a stuck step without a name, and short limits that #154 did not list.
- **Reviewer:** Opus 5.6, independent reviews arranged by the coordinator, with a different reviewer in each round. GPT Astra wrote the design.
- **Reviewed:** Round 1 read the whole plan at `c720d755` against main `f24de8be`. Round 2 read the changes up to `6995b2d3` and the code they point to: `enrichment_demo.dart`, `private_server.dart`, `owned_http.dart`, `run_directory.dart`, `operator.dart`, the demo driver, both Real Chrome tests, `tool/natsdev/main.go` and `serverpod_client` 4.1.0. The last check read only the lines changed between `6995b2d3` and `d501c6ef`.

Round 2 also ended in REVISE, with one blocker. The owner then approved its fix and the build after it, on 2026-12-29: "Should I close the gap and then build the Chrome demo test fix? → Yes, fix it and build". This review claims no other approval.

The last check covered these passages and found nothing else changed:

- D1 in the design has the RPC limit and the longer list of stages, word for word.
- Task 2.2 names the RPC limit, word for word.
- The last sentence of the requirement states the #154 limits as exempt, word for word.
- The top of the tasks quotes the owner's approval and says it does not authorize a merge.

## Findings

### Critical (blocking)

None open.

- Round 1: a demo stuck in a build or in the broker start did not name its step. Fixed in `6995b2d3`: the demo gets 20 minutes of its own and names the command when they run out.
- Round 1: short broker, stream and HTTP limits could still fail the tests. Fixed in `6995b2d3` for the broker and the stream, and in `d501c6ef` for HTTP. D3 lists the limits that stay.
- Round 2: the generated client still ended each RPC after 20 seconds. Fixed in `d501c6ef`.

### Moderate

None.

### Suggestions

- The driver reads `args.single`, and `enrichment_demo_process.py` passes one argument. Keep one argument valid.
- In the failing run of the zero-duration test, the old driver builds everything and waits for Enter. Fail on `Starting storage` or close its stdin.
- Go needs a unit in the limits, for example `1200s`.
- `natsdev serve` ignores a closed stdin until the broker is ready or the ready limit ends. Stopping a stuck broker start can therefore add `Could not stop JetStream`. Keep the first error first.
- No test proves that the broker, stream, HTTP and RPC limits are passed on. The code review should read those lines.

## Verdict

VERDICT: APPROVE

This verdict covers the plan at `d501c6ef`: the two review rounds and the short check of the lines changed since. The reviewers ran strict validation, but no tests, builds or containers.

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.
