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
| R3 | AE11 The owner changes while reading | `F/incident_console_test.dart`, `F/console_shell_test.dart` | `Live owner and removal replace an open row`, `sign-out discards both list states even on Back` | red |
| R3 | AE12 Not every reference is an email | `F/incident_console_test.dart` | `Old and missing actors keep their meanings` | red |
| R3 | AE13 The reader compares the screens | Owner comparison | 3.3 | user |

Count each named case once. Eight new tests, one database, one end-to-end and six widgets. Six extensions, one database, two end-to-end and three widgets. Six unchanged controls below. Total 20 automated cases and one owner comparison. Keep existing coverage when adding inputs. If a widget or denial already behaves as required with the new input, record that baseline. Do not manufacture a failure.

Only self-contained fixtures or shipped executable inputs. Never read a README, prose, drawing or screenshot as test input. Use the existing `withServerpod` db tag, one injected clock across reads, writes and SQL, isolated resources and explicit events. Wait for order, completion and exit, never runner speed. No sleeps, elapsed-time pass limits or retries. Use generous outer hang guards. Fix a failed test or its cause before running it again. Each end-to-end case starts independently of its shard and earlier cases.

## 1. Record the approved boundary

- [ ] 1.1 Record C1 in the next free ADR, update `openspec/architecture.md` and check its index link. Verify the approved roles and removal rule against the owner's answers and ADRs 0046 to 0048. Keep stored IDs and admission unchanged. Check C2 against AE3 before coding.

## 2. Resolve actors on current reads

- [ ] 2.1 Write AE3 and extend AE4 first. Seed known, absent, malformed, uppercase and unknown references, a bare UUID machine colliding with a real person, repeated and distinct actors and a hidden incident. In the 501-row fixture verify the replacement and departing update. Count the extra SQL calls for a full snapshot and feed against the same shape with no people. Expect one per page with people and zero without, not one per row. Count at `IncidentReadSql.query` in the admitted session, not on the outer request. Use a test-only counter if needed. Keep the existing db `readable` watermark barrier. Verify the new assertions detect unresolved people.
- [ ] 2.2 Write AE1, AE2 and AE6 in one isolated `withOperatorProcess` case. Reuse `TestPeople`, crossed incident fixtures and real actions by distinct people. Include a false actor claim, a hand close, a merged source and a split child. Check all three reader roles, unrelated invitees absent and no extra splitter address after the child ends. Read as someone else after an acknowledgement. First await `readableFeed` from `S/support/readable_feed.dart` on the signed-in client and pre-action cursor. It reads the alert feed and waits for the shared watermark, not the incident result. Then check `incidentConsole.feed` from the original cursor, including `entries`, `updates` and `window`, and compare with `snapshot`. Remove the actor, invite a different address, then reinvite the original with a new role. Verify labels change on quiet reads and the exact IDs and stored records do not. Use the storage comparison in `The person takes responsibility` as the pattern. Verify the baseline still returns person IDs.
- [ ] 2.3 Extend AE5 and AE7 with real attributed rows. Check both refused reads, a successful control and a sanitized failure. Assert the synthetic actor email is absent from errors, stopped child output and Serverpod session, query, message and application logs as in `S/e2e/code_sign_in_test.dart`. Compare events, activity, notes, receipts, incident rows and outbox before and after the reads. Check no address entered metrics, exports or recorded demo data. Trace the existing outputs, not the private mailbox, and keep the demo sign-in address distinct from the actor fixture. Verify the positive control actually received the actor's address.
- [ ] 2.4 Implement D1 and D2 in `IncidentConsoleReader` inside the existing read budget. Keep C2 in the feed delta. Explain the three display fields, permission, update timing and ID compatibility in `docs/console-feed.md` and `docs/sign-in.md`. Run AE1 to AE7 and the five server controls below. Verify no new endpoint, generated protocol change, write or persistent email copy.

Server controls under `S`:

| File | Existing case to run |
|---|---|
| `db/people_test.dart` | `reinvite restores no previous proof` |
| `e2e/incident_operator_e2e_test.dart` | `The person takes responsibility`, `People and machines never share receipts` |
| `e2e/incident_operator_delivery_e2e_test.dart` | `A message-only consumer sees a manual close` |
| `e2e/enrichment_demo_e2e_test.dart` | `demo checks sign in without leaking proof` |

## 3. Check every place a reader sees the actor

- [ ] 3.1 Add AE8 to AE12 before changing any widgets. Use the shipped theme, distinct people, similar long addresses up to 254 characters, complete semantics, kept time and link targets, removed and unowned states. Check linked and unavailable peers and independent ownership. Drive the fake wake-up, then the safety timer with no entries and the same version. Verify the open panel, row and accessible name update without reordering. Check clearance on sign-out and Back. Run the existing `F/incident_console_test.dart` case `ui8_an_expanded_row_falls_outside_the_current_window` as the sixth control. Make only the approved visual changes in `incident_widgets.dart` and `incident_words.dart` if needed. Run the mapped widgets. If the drawing requires new behavior, stop and settle it before implementing it.
- [ ] 3.2 [evidence] Before the owner walk or PR, capture all the design's changed places and states with synthetic people and real signed-in calls. Put planned left and built right, one pair per state, same viewport and comparable data, light and dark on desktop and phone. Include Claude's file and revision or hashes, the comparison links, keyboard and screen-reader results, enlarged text, the narrow columns and every visible difference by name. Fix and recapture or ask for individual acceptance. If the reference must change, stop for an approved replacement. → evidence/visual-review.md
- [ ] 3.3 [user] Check AE13 against the pairs in 3.2. Accept or reject each remaining difference by name. Only the owner ticks this task. No PR before the answer and resolution of every rejection.
- [ ] 3.4 Recount the actual diff by category and tests by name. Run `mise exec -- openspec validate console-actor-emails --strict` and the affected checks. Confirm the final test map, comparison evidence and owner answer agree. Send the size and evidence locations to the coordinator. Stop at the proposal's size limits.

## Workflow follow-up

- The builder is a new Opus 5.6 worker. Use `AGENTS.md` and the named Dart, Serverpod and Flutter skills for each group. Run the gaming check before heavy work. Wait on exit 1. Never overlap heavy suites, touch another lane's resources, use privileged containers or open visible windows. Run the repository's required pre-push gate only at the authorized shipping step.
- Astra reviews code, never Claude. At most three rounds. For sh1ny/specwright#392, do not rely on `--prompt-file` for pre-ship. Supply the actual instructions through the reviewer's direct input, for example a coordinator-dispatched Astra review with the full prompt. Capture the prompt actually sent, verify the model, head, scope, rules and accessible picture pairs before counting round one. A code-only review cannot pass. Preserve the required Specwright review result and validation. If the route cannot prove these, stop for the coordinator.
- Include the relevant text of `simplest-first.md`, `libraries-first.md`, `review-scope.md`, `plan-size.md`, `design-fidelity.md`, `test-inputs.md` and `windows-ci-tests.md` in that prompt. Include the threat model and exclusions. Require concrete steps for a broken requirement, in-scope harm or regression. Other findings are notes once. No new machinery without an owner decision. Later rounds check fixes and their effects only. At the cap return all remaining blockers together.
- Never start a Specwright PR watch. `pr.merge: agent` would merge automatically. The owner merges. After authorized publication, find all eight new tests by exact name in the CI logs for the final commit, across both end-to-end shards, Database tests and Check gate. Report each job and passing result. A missing, skipped or unproven case is not a pass. Fix failures, never rerun for luck.
