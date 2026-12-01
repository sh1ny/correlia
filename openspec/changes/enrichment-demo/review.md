# Review

## Metadata

- **Round:** 12 (follow-up re-check of the required changes)
- **Prior round:** Round 12 returned APPROVE_WITH_CHANGES on amendment D20. It had three Moderate findings: A9 was unrecorded, the Windows evidence had no artifact or failure path, and the old-asset and runner-IPv4 regressions had no named tests. It listed four required edits.
- **Reviewer:** cross-model CLI (Claude route, `claude-opus-5-5`), selected by the owner on item 224, event `e6613`
- **Reviewed:** `openspec/schemas/specwright/templates/review.md`; the design review instruction in `openspec/schemas/specwright/schema.yaml`; `openspec/changes/enrichment-demo/review.md` (round 12); `proposal.md:14`; `design.md` (D20 `:186-192`, decision summary `:220`, Assumptions A8–A9 `:243-244`, Owned Serverpod and browser paths `:390-404`); `specs/workspace-tooling/spec.md:64-114` (Interactive console check, Private demo Serverpod settings); `tasks.md` (test map `:21-29`, sections 6 and 8 `:102-119`, Workflow follow-up `:121-135`). This was a plan-only re-check. Implementation was not reviewed.

<!-- This verdict covers only the contents reviewed. Editing proposal, specs or design afterward (other than applying Required Changes, or an edit confined to the proposal's `## Release Notes` section) voids it. -->

## Findings

### Critical (blocking)

None.

The plan still addresses the reported cause:
- **Cause.** The old asset told the browser to call `127.0.0.1:8080`, and Windows reached the WSL relay only on `::1`. D20 (`design.md:188`) and `design.md:402` now write `http://localhost:<api-port>/` into each attempt's asset and print a `localhost` URL.
- **Runner traffic.** Runner traffic stays on verified `127.0.0.1` sockets with the accepted-socket proof (`design.md:396-398`, `spec.md:77`, `spec.md:101`).
- **Retry and normal app.** Port retry and ordinary app behavior are unchanged: the asset is written per attempt and matched exactly, and D20 leaves the normal client, listener bindings and default bundle alone.
- **Owner task.** Task 6.5 is still `[ ]`, `[user]`, and separate from 8.1 (`tasks.md:108`, `tasks.md:118`, `design.md:404`).
- **CI.** The only workflow change is the owner's 60→90 minute timeout plus a link to issue #95 (`tasks.md:119`, `tasks.md:133`). There is no workflow-redesign requirement.
- **Scope.** Nothing goes beyond D19.

### Moderate

All three round-12 Moderate findings are resolved.

1. **A9 was unrecorded — resolved.** `design.md:244` adds A9. It covers:
   - the `::1` relay reaching the private Serverpod listeners;
   - Serverpod seeing a loopback peer, so the loopback-only read API and wake-up stream answer (`operator-console/spec.md:72-79` is cited);
   - qualification through the Windows browser check;
   - on failure, reporting it without relaxing the loopback rule or changing the bindings;
   - `Depends on D20`.

   The wording differs slightly from the required text ("report it" instead of "stop and report"), but the content is the same. `design.md:404` now qualifies "D20 and A9" explicitly.

2. **The Windows evidence had no artifact or failure path — resolved.** `design.md:404` now defines what to record in the PR:
   - the old asset's IPv4 failure;
   - the new asset's `apiUrl`;
   - the successful snapshot and a WebSocket upgrade to `localhost:<api-port>`;
   - the four rows clearing on the same page after Enter.

   The evidence must come from the browser's own network and navigation events and its rendered rows. That rules out using a screenshot of the rows alone. There is a defined failure path: ask the owner separately and leave 8.1 unchecked. The section also says the check does not replace 6.5. Task 8.1 (`tasks.md:118`) repeats the PR-description requirement, and test-map row `tasks.md:23` names the PR evidence as its artifact. The text omits the literal "status 101", but "WebSocket upgrade" taken from network events means the same thing, so this is acceptable.

3. **The old-asset and runner-IPv4 regressions had no named tests — resolved.** Test-map row `tasks.md:23` now names:
   - `enrichment_demo_server_test.dart`;
   - `owned_http_test.dart`;
   - the Chrome test.

   Its test names are "Readiness rejects the old IPv4 literal on the correct port" and "runner requests retain verified IPv4 destinations". Task 8.1 requires the same: reject the old asset even on the correct port, and check that runner HTTP keeps the verified IPv4 destinations. Both are deterministic Linux checks that fail on the exact old-bundle shape, even though `127.0.0.1` works on Linux. The Chrome row covers `localhost` after retry and recovery without navigation (`design.md:402`).

   "Runner requests" is broader than the destinations the required text listed (readiness, asset, webhook, simulator CLI, queue RPC). The spec requirement it tests (`spec.md:101`) already lists those destination classes, so the coverage holds.

### Suggestions

1. *(Carried from round 12, optional.)* The Linux Chrome test cannot reproduce Windows' IPv6-only loopback, because `localhost` reaches the server over both address families on Linux. If the pinned listener accepts `::1`, an extra run with `--host-resolver-rules="MAP localhost [::1]"` would reproduce the Windows condition. This is not a requirement.
2. Round-12 Suggestion 2 was applied: the D20 decision-summary "Rejected" cell (`design.md:220`) now matches `design.md:189`. It is a wording alignment with no change in substance, so it does not void this verdict.
3. While implementing, check that "PR #93" in `tasks.md:23` is the PR that will carry the evidence.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. In `design.md` `## Assumptions`, add A9 after A8. It must state that Windows `localhost`/`::1` reaches the private Serverpod listener through the WSL relay with a loopback peer, cite `operator-console/spec.md:72-79`, require qualification through the Windows browser check with a stop-and-report failure path, and depend on D20. *(Applied at `design.md:244`.)*
2. In `design.md` Owned Serverpod and browser paths, define the Windows evidence: `apiUrl`, snapshot, WebSocket upgrade to `localhost:<api-port>`, four rows clearing after Enter with no navigation, and the old asset's IPv4 failure. Record it in the PR, ask the owner if the browser cannot be driven, don't tick 8.1 without it, and don't replace 6.5. *(Applied at `design.md:404`.)*
3. In `tasks.md`, replace test-map row 23 so it names the server, owned-HTTP and Chrome tests plus the PR evidence, covering:
   - rejection of a `127.0.0.1` asset;
   - verified IPv4 runner destinations;
   - Chrome using `localhost` after retry;
   - the Windows WebSocket, four rows and live recovery.

   *(Applied at `tasks.md:23`.)*
4. In `tasks.md` task 8.1, add the readiness rejection of a `127.0.0.1` asset, the runner-destination assertions and the Windows evidence recorded in the PR description. *(Applied at `tasks.md:118`.)*

CHANGES_APPLIED: yes

## Rebuttals