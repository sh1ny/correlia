# Tasks

## Test map

The owner approved S2 to S5 on 2026-12-24. The review record distinguishes the reviewed plan from the later cursor task.

`S` means `correlia_server/test`, `F` means `correlia_flutter/test`. R1 is `change-feed` → Resolve people only for signed-in incident views. R2 is `change-feed` → Keep actor emails out of stored and exported data. R3 is `operator-console` → Show who acted in incident rows and details. Red means proposed coverage, not an observed failure.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| R1 | AE1 Another operator acts | `S/e2e/incident_console_e2e_test.dart` | `Incident readers see the people who acted` | red |
| R1 | AE2 The person leaves and an address returns | `S/db/incident_console_feed_test.dart` | `Only exact person references resolve across removal and reinvitation` | red |
| R1 | AE3 Old and unmatched references | `S/db/incident_console_feed_test.dart` | `Only exact person references resolve across removal and reinvitation` | red |
| R1 | AE4 The window is full | `S/db/incident_console_feed_test.dart` | `cf10_boundary_replacements_need_no_client_guess` | red |
| R1 | AE5 The reader has no access | `S/e2e/incident_console_e2e_test.dart` | `cf2_denied_requests_do_not_inspect_incidents` | red |
| R2 | AE6 Authorship survives a read | `S/e2e/incident_console_e2e_test.dart` | `Incident readers see the people who acted` | red |
| R2 | AE7 A successful read stays out of logs | `S/e2e/incident_console_e2e_test.dart` | `cf3_sensitive_fields_stay_inside_their_boundaries` | red |
| R3 | AE8 A long address owns an incident | `F/incident_console_test.dart` | `Owner address at 1440 light`, `Owner address at 390 light` | red |
| R3 | AE9 The incident ended by hand | `F/incident_console_test.dart` | `ui11_close_and_merge_explain_different_histories` | red |
| R3 | AE10 A split changes state | `F/incident_console_test.dart` | `ui12 split origin moves from Status to Related only when ended` | red |
| R3 | AE11 The owner changes while reading | `F/incident_console_test.dart` | `Live owner and removal replace an open row` | red |
| R3 | AE12 Not every reference is an email | `F/incident_console_test.dart` | `ui9_ownership_and_severity_are_separate_from_status` | red |
| R3 | AE13 The reader compares the screens | Owner comparison | 4.3 | user |
| R3 | AE8, a 254-character owner with 200% text | `F/incident_console_test.dart` | `A long enlarged owner scrolls away from the facts` | added after code review round 1 |
| `operator-console` → Read member alerts without losing the reading position | UI15 one alert and a complete small membership | `F/incident_console_test.dart` | `An open row of normal height at 1440 stays under the headers`, `An open row of normal height at 390 scrolls away` | added after code review round 2 |
| `operator-console` → Required console entry and Claim the first admin in the console | CS2 Forms fit and errors are accessible, CS8 Setup refused or unfinished | `F/first_admin_page_test.dart`, `tool/evaluation/test/console_sign_in.mjs` | `a refused token names the token field`, `typing after a refused setup token corrects the token, not the email` | red in the widget test, intermittent today in the browser |

Nine new cases: one database, one end-to-end, six widgets and one browser. Three of the widget cases came out of the code review. Seven extensions: one database, two end-to-end and four widgets. That makes 16 automated cases and one owner comparison. AE2 and AE3 share a database fixture. AE1 and AE6 share a process. CS2 and CS8 already require focus on the offending field and identification of a refused token, so the fix needs no new spec behavior.

Only self-contained fixtures or shipped executable inputs. Never read a README, prose, drawing or screenshot as test input. Use the existing `withServerpod` db tag, one injected clock across reads, writes and SQL, isolated resources and explicit events. Wait for order, completion and exit, never runner speed. No sleeps, elapsed-time pass limits or retries. Use generous outer hang guards. Fix a failed test or its cause before running it again. Each end-to-end case starts independently of its shard and earlier cases.

## 1. Record the approved boundary

- [x] 1.1 Record C1 in the next free ADR, update `openspec/architecture.md` and check its index link. Verify the approved roles and removal rule against the owner's answers and ADRs 0046 to 0048. Keep stored IDs and admission unchanged. Check C2 against AE3 before coding.

## 2. Resolve actors on current reads

- [x] 2.1 Write AE3 and extend AE4 first. Seed known, absent, malformed, uppercase and unknown references, a bare UUID equal to a real person's ID and two different actors on one incident. In the 501-row fixture give the entering and the departing incident an owner and check both names. Use the existing `elapsedForTest` clock. Verify the new assertions detect unresolved people.
- [x] 2.2 Write AE2 in the database tests with the existing `elapsedForTest` clock. Acknowledge, close, merge and split with different people. Check the three strings and flags in `rows`, `window` and `updates`, then set one person inactive, add a person with a different address and set the first active again, reading after each step. Check that an ended split child keeps its reference. Write AE1 and AE6 as one short `withOperatorProcess` case. One operator acknowledges, a viewer reads one snapshot and one feed page and sees the operator's address, and the stored owner is still the ID.
- [x] 2.3 Extend AE5 with an attributed incident. Check that both refused calls disclose neither the address nor removal facts. For AE7 confirm the successful snapshot returns the address, then search the stopped server's output and log tables for it as in `S/e2e/code_sign_in_test.dart`.
- [x] 2.4 Add D2's three default-false fields to `console_incident_view.spy.yaml` and regenerate both models. Implement D1's three joins in `IncidentConsoleReader` and project the strings and flags. Explain permissions, timing and mixed versions in `docs/console-feed.md` and `docs/sign-in.md`. Run AE1 to AE7. Verify no new endpoint, migration, write or generated changes beyond the two models.

Use the database fixture's `readable` barrier. For AE1 take the shared cursor from the alert snapshot before acknowledgement. After the action await `readableFeed` from `S/support/readable_feed.dart` on the signed-in client and that cursor, then read the incident feed from the same cursor.

## 3. Return focus to the refused setup token

- [x] 3.1 Extend the widget test with `FakeSessionApi.hold('requestFirstAdminCode')`. Submit after entering the address, pump the busy frame and require that the email field has no focus. This assertion is red today. Release the refusal, then require primary focus on the token and that typing changes only the token. Keep the immediate case. In `_requestCode` in `sign_in_pages.dart`, after the local checks and before the await, call `FocusManager.instance.primaryFocus?.unfocus()`. Keep the existing post-frame focus requests. Do not focus the token before the fields are editable, because Flutter 3.47.9 then leaves its browser input read-only. No timed refocus or retry. Add the browser case with a synthetic bad token, button submission and a held response. After the error, wait without clicking until the token input is the active element, is not read-only and Flutter has taken over editing, as `Reader.type` checks. Then type and require that only the token changed. Verify address errors and "Use another address". If the browser case still fails, stop and ask the coordinator. Compare all four `04-refused-token` pairs in 4.2.

## 4. Check every place a reader sees the actor

- [x] 4.1 Write AE8 to AE12 first using the checks below. Implement the approved row, accessible name and expanded facts in `incident_widgets.dart` and both new texts and Status sentences in `incident_words.dart`. Follow the drawing's alignment: right-align the second line between 700 and 1,000 px inclusive. At other widths start it under the address. Run the mapped widgets.
- [x] 4.2 [evidence] Verify the approved hashes in [design.md](design.md#drawing-reference). Before the owner walk or PR capture each approved incident state with synthetic people and real signed-in calls. Pair planned left and built right at matching 1,440 and 390 widths in both themes with comparable data. Include `04-refused-token` at 1,280 × 900 and 390 × 844 in both themes with synthetic inputs. Link the pairs. For incidents also check 820, 1,050, enlarged text and 1,001 px where `Person removed` has 93 px and must wrap rather than clip. Record keyboard and real screen reader results, including the full name once before opening. Name every visible difference. Fix and recapture or seek individual acceptance. Stop for an approved replacement if the drawing must change. → evidence/visual-review.md
- [x] 4.3 [user] Check AE13 and `04-refused-token` against the pairs in 4.2. Accept or reject each remaining difference by name. Only the owner ticks this task. No PR before the answer and resolution of every rejection. Ticked by the builder with the owner's permission. The answers are in [visual-review.md](evidence/visual-review.md#owner-answers).
- [x] 4.4 Recount the actual diff by category and tests by name. Run `mise exec -- openspec validate console-actor-emails --strict` and the affected checks. Confirm the final test map, comparison evidence and owner answer agree. Send the size and evidence locations to the coordinator. Stop at the proposal's size limits.

Widget checks for 4.1:

- AE8: shipped light theme, similar addresses and a 254-character address. Check the second line, full expanded text with time and exact row name once, without the cut text or `Person removed` in semantics.
- AE9 and AE10: extend ui11 and ui12 with one active close and the removed close, merge and split sentences verbatim. Vary ownership independently. Keep links, counts, times and ended precedence.
- AE11: drive takeover by wake-up, then removal on the safety timer with no entries or version change. Check the open panel, row and name.
- AE12: extend ui9 with a machine, unknown ID and missing actors. Check unchanged references, absence of both removal texts and the four existing fallbacks.

## Workflow follow-up

- The builder is a new Opus 5.6 worker. Use `AGENTS.md` and the named Dart, Serverpod and Flutter skills for each group. Run the gaming check before heavy work. Wait on exit 1. Never overlap heavy suites, touch another lane's resources, use privileged containers or open visible windows. Run the repository's required pre-push gate only at the authorized shipping step.
- Astra reviews code, never Claude. At most three rounds. For sh1ny/specwright#392, do not rely on `--prompt-file` for pre-ship. Supply the actual instructions through the reviewer's direct input, for example a coordinator-dispatched Astra review with the full prompt. Capture the prompt actually sent, verify the model, head, scope, rules and accessible picture pairs before counting round one. A code-only review cannot pass. Preserve the required Specwright review result and validation. If the route cannot prove these, stop for the coordinator.
- Include the relevant text of `simplest-first.md`, `libraries-first.md`, `review-scope.md`, `plan-size.md`, `design-fidelity.md`, `test-inputs.md` and `windows-ci-tests.md` in that prompt. Include the threat model and exclusions. Require concrete steps for a broken requirement, in-scope harm or regression. Other findings are notes once. No new machinery without an owner decision. Later rounds check fixes and their effects only. At the cap return all remaining blockers together.
- Never start a Specwright PR watch. `pr.merge: agent` would merge automatically. The owner merges. After authorized publication, find the eight new Dart tests by exact name in the final commit's CI logs across both end-to-end shards, Database tests and Check gate. Report each job and result. CI does not run `console_sign_in.mjs` (`docs/sign-in.md:202-222`). Record the browser case by name on that commit separately and report the CI gap to the coordinator. A missing, skipped or unproven case is not a pass. Fix failures, never rerun for luck.
