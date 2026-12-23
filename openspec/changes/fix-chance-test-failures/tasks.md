# Tasks

Read `AGENTS.md`, "Dart and Flutter code", before writing Dart. Skills for every code group: `dart-use-pattern-matching`, `dart-write-documentation`, `dart-run-static-analysis`, `dart-add-unit-test` and `serverpod-testing`. Run commands from `correlia_server/` through `mise exec --`. Run the gaming check before each heavy step, and run single test files, not the full suite.

How each proof works: force the failure on the old code and see the listed error, make the edit, then force it again and see the pass. Design section "Proof" has the conditions, and `experiments.md` has the delay library and the way to pause a server. Remove every forcing edit before the commit. Never remove or loosen an `expect`.

## Test map

The change has no spec scenarios (`skip_specs: true`). These rows are the tests it fixes. "Red" means the test fails under its forced condition.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Test 1 | 35 s pause | `test/db/icinga2_ingest_test.dart` | `delayed_notifications_in_any_order` | red |
| Test 2 | Server paused 65 s | `test/e2e/enrichment_demo_server_test.dart` | `Readiness retries an occupied web port without sending HTTP to it` | red |
| Test 3 | Server paused 65 s | `test/e2e/enrichment_demo_server_test.dart` | `Lost API port serves the final asset and the generated RPC uses that API` | red |
| Test 4 | Servers paused 65 s | `test/e2e/health_e2e_test.dart` | `livez readyz startupz answer 200 in each role` | red |
| Test 5 | Older transaction; slow stop | `test/e2e/live_feed_e2e_test.dart` | `stream_dropped_and_resumed` | red |
| Test 6 | Delayed log line; 35 s pause | `test/db/ingress_pressure_test.dart` | `two_apis_and_pull_contend_for_last_slot` | red |
| Exposed like test 5 | Older transaction | `test/e2e/live_feed_e2e_test.dart` | `local_development_access`, `server_restart` | red |
| Exposed like test 5 | Older transaction | `test/e2e/nats_demo_e2e_test.dart`, `test/e2e/secret_store_e2e_test.dart` | The test that waits for a wake-up in each file | red |
| Exposed like test 5 | Older transaction | `test/e2e/icinga2_stream_secrets_e2e_test.dart` | `basic_token_echoed_in_the_stream`, with a temporary "not empty" check | red |
| Exposed like test 5 | Older transaction | `test/db/change_feed_test.dart` | `page_limit` | red |

## 1. Test 6: the lock check

- [x] 1.1 Verify A1: run test 6 on the old code with the delay library. Verify: it fails with "to be waiting on", and a fresh `/tmp/chance-hits` has lines.
- [x] 1.2 In `test/support/postgres_lock_witness.dart`, delete `w.wait_event_type='Lock' AND` from `blockedBy` (D4). Write C1 in its doc comment. Verify: the whole of `ingress_pressure_test.dart` passes with the delay library and a fresh hit log. With the second `blockedBy` call given its own waiter as the blocker (temporary edit), it still throws.
- [x] 1.3 Force a 35 s pause before the pull starts and see test 6 fail. Then call `installStorageFixture(session, receipt)` first in the test (D5) and give the test a 5 min timeout. Verify: it passes with the pause, and all lock and outcome checks are still there.
- [x] 1.4 Run three more files that call `blockedBy`, without any forcing. Verify: they pass.
- [x] 1.5 [evidence] Record the forced runs of this group, old and new, with commands and the lines that show the result → evidence/test-6.md

## 2. Test 1 and the change feed: time limits in the database tests

- [x] 2.1 Force the 35 s pause in test 1, then give that test a 5 min timeout. Verify: it stops at 30 s before the edit and passes after it.
- [x] 2.2 Hold the older transaction for 35 s in `page_limit`, opened before the test writes. Then remove the 30 s limit from `_awaitReadable` and add a file-level 5 min timeout in `change_feed_test.dart`. Verify: it stops at 30 s before the edit and passes after it. The whole file passes unforced.
- [x] 2.3 [evidence] Record the forced runs of this group → evidence/database-limits.md

## 3. Test 5 and the other feed readers

- [ ] 3.1 On the old code, run each forced condition for this group from the design's proof table. Verify: each fails as listed.
- [ ] 3.2 Add `test/support/readable_feed.dart` with `readableFeed` (D3) and C2 in its doc comment. Use it for the two reads after a webhook in `live_feed_e2e_test.dart` (`:103`, `:184`) and in `icinga2_stream_secrets_e2e_test.dart` (`:238`).
- [ ] 3.3 Remove the short limits on the feed wake-up waits and on `delivered.future` in the files the design lists, and set the test timeouts it gives. Leave the other limits in those files alone.
- [ ] 3.4 Give `startOutputChild` an optional start limit and `withOutputProcess` an optional stop limit, with today's defaults. Pass 5 min and 2 min from test 5 only.
- [ ] 3.5 Verify: every forced condition of 3.1 now passes, and the runs with a held transaction saw at least one page with `heldBack` true. The four files pass unforced.
- [ ] 3.6 [evidence] Record the forced runs of this group → evidence/feed-readers.md

## 4. Tests 2, 3 and 4: server start limits

- [ ] 4.1 On the old code, pause the servers for 65 s, one test at a time. Verify: tests 2 and 3 fail with `Server readiness expired`, and test 4 fails with `not ready in 0:01:00`.
- [ ] 4.2 Add the optional `startupLimit` to `DemoServer.startReady` in `tool/demo/private_server.dart` (D2) and write C3 in its doc comment. Pass 5 min from tests 2 and 3 and set their timeouts to 8 min. Change nothing else in the tool: the owner approved only this edit. Verify: `git diff` shows that `enrichment_demo.dart` is untouched and the default is still 60 s.
- [ ] 4.3 In test 4, set the start, request, stop and test limits from the design. Leave the file's second test alone.
- [ ] 4.4 Verify: all three pass with the same pause, and both files pass unforced.
- [ ] 4.5 [evidence] Record the forced runs of this group → evidence/server-starts.md

## 5. Documentation

- [ ] 5.1 In `tool/evaluation/bundle/README.md`, after the first paragraph, add: "Correlia needs its own PostgreSQL server, and this bundle starts one. If other software shared that server and kept a write transaction open, new alerts and incidents would appear late in the live lists, though none would be lost." Verify by reading it. Add no test that reads the README.
- [ ] 5.2 In `AGENTS.md`, Testing, add: "An end-to-end test must not depend on an earlier test in its file: CI splits each file between two jobs." Verify by reading it.

## 6. Check the whole change

- [ ] 6.1 Run `mise run check`. Verify: it passes, and `git grep` finds no forcing code (`chance-hits`, `LD_PRELOAD`) outside `openspec/`.

## Workflow follow-up

- **Main moved.** Pull request 152 merged after this branch started. Merge `origin/main` into the branch before group 1. It touches none of the files listed here.
- **Pre-ship review.** Astra reviews with `--route omp` and model `openai-codex/gpt-6.3-astra`, at most three rounds before the pull request opens. The repository's cap is four, so stop earlier. `openspec/specwright.yaml` does not name the model: set `review.models.omp` in the working copy for the run and never commit it. A Claude model is never the reviewer of record.
- **Review rules in the prompt.** Specwright 0.39.1 silently ignores `--prompt-file` for a pre-ship review (sh1ny/specwright#392). Put the coordinator's `review-scope.md` rules and this change's scope in a file and pass it through `review.routes.omp.args` as `--append-system-prompt=<file>`, also uncommitted. Before accepting round 1, read the captured prompt or process arguments and confirm the rules are there. If they are missing, the round does not count.
- If a blocker is left after round 3, stop and ask the coordinator.
- **Pull request.** Push and open it only with the coordinator's agreement. Say which test rule each test broke (design, first table).
- **CI proof.** On the final commit, find the six tests by name in the CI logs and confirm that each one ran and passed. Tests 1 and 6 are in the database job. Tests 2 to 5 are in one of the two end-to-end jobs. Give the names and the run link in the report.
- **Merge.** `pr.merge` is `agent` in this repository, so a Specwright pull request watch would merge by itself. Start no watch before the coordinator passes on the owner's merge OK.
- Archive the change on its branch before the merge.
