# Tasks

## Test map

Pre-review draft requested by the coordinator. Do not apply. The coordinator runs the review gate in `review.md`. Reconcile this draft with the verdict, the two owner answers and the binding Claude drawings before seeking separate build approval. File status alone does not clear these gates.

`S` means `correlia_server/test`, `F` means `correlia_flutter/test`. R1 is `change-feed` → Resolve people only for signed-in incident views. R2 is `change-feed` → Keep actor emails out of stored and exported data. R3 is `operator-console` → Show who acted in incident rows and details. Red means proposed coverage, not an observed failure.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| R1 | AE1 Other people acted | `S/e2e/incident_console_e2e_test.dart` | `Incident readers see the people who acted` | red |
| R1 | AE2 The person leaves and an address returns | `S/e2e/incident_console_e2e_test.dart` | `Incident readers see the people who acted` | red |
| R1 | AE3 Old and unmatched references | `S/db/incident_console_feed_test.dart` | `Only exact person references resolve` | red |
| R1 | AE4 The window is full | `S/db/incident_console_feed_test.dart` | `cf10_boundary_replacements_need_no_client_guess` | red |
| R1 | AE5 The reader has no access | `S/e2e/incident_console_e2e_test.dart` | `cf2_denied_requests_do_not_inspect_incidents` | red |
| R2 | AE6 Authorship survives a read | `S/e2e/incident_console_e2e_test.dart` | `Incident readers see the people who acted` | red |
| R2 | AE7 A read fails | `S/e2e/incident_console_e2e_test.dart` | `cf3_sensitive_fields_stay_inside_their_boundaries` | red |
| R3 | AE8 A long address owns an incident | `F/incident_console_test.dart` | `Owner address at 1440 light`, `Owner address at 1440 dark`, `Owner address at 390 light`, `Owner address at 390 dark` | red |
| R3 | AE9 The incident ended by hand | `F/incident_console_test.dart` | `ui11_close_and_merge_explain_different_histories` | red |
| R3 | AE10 A split changes state | `F/incident_console_test.dart` | `ui12 split origin moves from Status to Related only when ended` | red |
| R3 | AE11 The owner changes while reading | `F/incident_console_test.dart`, `F/console_shell_test.dart` | `Live owner and removal replace an open row`, `ui7_show_changes_preserves_the_readers_place`, `sign-out discards both list states even on Back` | red |
| R3 | AE12 Not every reference is an email | `F/incident_console_test.dart` | `ui9_ownership_and_severity_are_separate_from_status` | red |
| R3 | AE13 The reader compares the screens | Owner comparison | 3.3 | user |

Seven new tests: one database, one end-to-end and five widgets. Eight extensions: one database, two end-to-end and five widgets. With six unchanged controls below, that makes 21 distinct automated cases and one owner comparison. Keep existing coverage. Record a passing baseline where applicable.

Only self-contained fixtures or shipped executable inputs. Never read a README, prose, drawing or screenshot as test input. Use the existing `withServerpod` db tag, one injected clock across reads, writes and SQL, isolated resources and explicit events. Wait for order, completion and exit, never runner speed. No sleeps, elapsed-time pass limits or retries. Use generous outer hang guards. Fix a failed test or its cause before running it again. Each end-to-end case starts independently of its shard and earlier cases.

## 1. Record the approved boundary

- [ ] 1.1 Record C1 in the next free ADR, update `openspec/architecture.md` and check its index link. Verify the approved roles and removal rule against the owner's answers and ADRs 0046 to 0048. Keep stored IDs and admission unchanged. Check C2 against AE3 before coding.

## 2. Resolve actors on current reads

- [ ] 2.1 Write AE3 and extend AE4 first. Seed known, absent, malformed, uppercase and unknown references, a bare UUID machine colliding with a real person, repeated and distinct actors and a hidden incident. In the 501-row fixture verify the replacement and departing update. Count the extra SQL calls for a full snapshot and feed against the same shape with no people. Expect one per page with people and zero without, not one per row. Count at `IncidentReadSql.query` in the admitted session, not on the outer request. Use a test-only counter if needed. Keep the existing db `readable` watermark barrier. Verify the new assertions detect unresolved people.
- [ ] 2.2 Write AE1, AE2 and AE6 in one isolated `withOperatorProcess` case. Reuse `TestPeople`, crossed incidents and actions by distinct people. Include a false actor claim, hand close, merge and split. Check all three reader roles, no unrelated invitees and no splitter email or true split flag after the child ends. Read as someone else after acknowledgement. After each event await `readableFeed` from `S/support/readable_feed.dart` on the signed-in client and pre-action cursor for the shared watermark. Check `incidentConsole.feed` from that cursor, including `entries`, `updates` and `window`, against `snapshot`. Remove the actor, invite a different address, then reinvite the original with a new role. Check the three flags independently on quiet reads. Addresses stay bare and IDs and stored records do not change. Follow `The person takes responsibility` for storage comparisons.
- [ ] 2.3 Extend AE5 and AE7 with attributed rows. Check both refused reads, a successful control and a sanitized failure. Assert the synthetic actor email and removal facts appear only on success, never in errors, stopped child output or Serverpod session, query, message and application logs as in `S/e2e/code_sign_in_test.dart`. Compare events, activity, notes, receipts, incident rows and outbox before and after reads. Check metrics, exports and recorded demo data. Keep the demo sign-in address distinct from the actor fixture.
- [ ] 2.4 Add D2's three default-false fields to `console_incident_view.spy.yaml` and regenerate both models. Implement D1 and D2 in `IncidentConsoleReader` within the read budget. Check the raw reply against D2, including false flags for AE3 and no removal text. Explain permissions, timing and mixed versions in `docs/console-feed.md` and `docs/sign-in.md`. Run AE1 to AE7 and the five server controls below. Verify no new endpoint, migration, write or generated changes beyond the two models.

Server controls under `S`:

| File | Existing case to run |
|---|---|
| `db/people_test.dart` | `reinvite restores no previous proof` |
| `e2e/incident_operator_e2e_test.dart` | `The person takes responsibility`, `People and machines never share receipts` |
| `e2e/incident_operator_delivery_e2e_test.dart` | `A message-only consumer sees a manual close` |
| `e2e/enrichment_demo_e2e_test.dart` | `demo checks sign in without leaking proof` |

## 3. Check every place a reader sees the actor

- [ ] 3.1 Write AE8 to AE12 first using the checks below. Implement the approved row, accessible name and expanded facts in `incident_widgets.dart` and both new texts and Status sentences in `incident_words.dart`. Run the mapped widgets and `F/incident_console_test.dart` case `ui8_an_expanded_row_falls_outside_the_current_window` as the sixth control.
- [ ] 3.2 [evidence] Verify the approved hashes in [design.md](design.md#drawing-reference). Before the owner walk or PR capture each approved state with synthetic people and real signed-in calls. Pair planned left and built right at matching 1,440 and 390 widths in both themes with comparable data. Link the pairs. Also check 820, 1,050, enlarged text and 1,001 px where `Person removed` has 93 px and must wrap rather than clip. Record keyboard and real screen reader results, including the full name once before opening. Name every visible difference. Fix and recapture or seek individual acceptance. Stop for an approved replacement if the drawing must change. → evidence/visual-review.md
- [ ] 3.3 [user] Check AE13 against the pairs in 3.2. Accept or reject each remaining difference by name. Only the owner ticks this task. No PR before the answer and resolution of every rejection.
- [ ] 3.4 Recount the actual diff by category and tests by name. Run `mise exec -- openspec validate console-actor-emails --strict` and the affected checks. Confirm the final test map, comparison evidence and owner answer agree. Send the size and evidence locations to the coordinator. Stop at the proposal's size limits.

Widget checks for 3.1:

- AE8: shipped themes, similar addresses and a 254-character address. Check the visible second line under the removed owner, full expanded text with time and exact row name once, without the cut text or `Person removed` in semantics. Use AE8's wording.
- AE9 and AE10: extend ui11 and ui12 with the active and removed sentences verbatim. Vary owner independently of closer, merger and splitter. Keep linked and unavailable peers, counts, times and ended precedence.
- AE11: drive takeover by wake-up, then removal on the safety timer with no entries or version change. Check the open panel, row and name, then sign-out and Back in the shell test. In ui7, before the reorder, make a mounted row above the reader taller by removing its owner from Correlia. Verify growth and the reading anchor after layout. If it moves, reuse `_reading.preserve(_scroll)` in `incident_list_page.dart` on that change. If insufficient, stop and ask the coordinator. No new scroll handling.
- AE12: extend ui9 with a machine, unknown ID and missing actors. Decode an old reply fixture without the three keys. Check unchanged references, absence of both removal texts and the four existing fallbacks.

## Workflow follow-up

- The builder is a new Opus 5.6 worker. Use `AGENTS.md` and the named Dart, Serverpod and Flutter skills for each group. Run the gaming check before heavy work. Wait on exit 1. Never overlap heavy suites, touch another lane's resources, use privileged containers or open visible windows. Run the repository's required pre-push gate only at the authorized shipping step.
- Astra reviews code, never Claude. At most three rounds. For sh1ny/specwright#392, do not rely on `--prompt-file` for pre-ship. Supply the actual instructions through the reviewer's direct input, for example a coordinator-dispatched Astra review with the full prompt. Capture the prompt actually sent, verify the model, head, scope, rules and accessible picture pairs before counting round one. A code-only review cannot pass. Preserve the required Specwright review result and validation. If the route cannot prove these, stop for the coordinator.
- Include the relevant text of `simplest-first.md`, `libraries-first.md`, `review-scope.md`, `plan-size.md`, `design-fidelity.md`, `test-inputs.md` and `windows-ci-tests.md` in that prompt. Include the threat model and exclusions. Require concrete steps for a broken requirement, in-scope harm or regression. Other findings are notes once. No new machinery without an owner decision. Later rounds check fixes and their effects only. At the cap return all remaining blockers together.
- Never start a Specwright PR watch. `pr.merge: agent` would merge automatically. The owner merges. After authorized publication, find all seven new tests by exact name in the CI logs for the final commit, across both end-to-end shards, Database tests and Check gate. Report each job and passing result. A missing, skipped or unproven case is not a pass. Fix failures, never rerun for luck.
