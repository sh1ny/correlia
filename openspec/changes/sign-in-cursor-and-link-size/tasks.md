# Tasks

## Test map

**Draft only.** Wait for the final design review and the owner's approval, including the smaller tap areas in design.md. A new Opus 5.6 worker builds the approved plan.

`operator-console` R1: Correct a rejected sign-in field without clicking. R2: Inline incident references follow the sentence.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| R1 | Correct a local error | `tool/evaluation/test/console_sign_in.mjs` | `Typing corrects only the rejected field` | red |
| R1 | Correct a refused code | `tool/evaluation/test/console_sign_in.mjs` | `Typing corrects only the rejected field` | red |
| R1 | Correct a refused code | `correlia_flutter/test/sign_in_page_test.dart` | `Code stays unfocused until sign-in refuses it` | red |
| R2 | Read expanded incident details | `correlia_flutter/test/incident_console_test.dart` | `Inline incident text matches its sentence` | red |

Three new named cases. On main Chromium lost typing or left Code read-only by mouse. Enter is intermittent and the repeated-error sequence was not measured on main. The new CI widget catches premature Code focus, not the browser blur. The sizing widget found 25.35 beside 19.5. Keep the existing 60 sign-in widgets, held-token browser check and `ui12 phone Related keeps even lines and a full-width touch target` at normal scale. Those controls already work.

## 1. Keep typing in the right field

- [ ] 1.1 Add R1 first in the existing script. Use independent fresh pages and synthetic request fixtures, not a prior login. On `/first-admin` by mouse cover bad address, five digits, blank token and refused six digits (held until disabled and immediate). Also submit a blank token, then a bad address, then the same bad address again. On `/sign-in` cover bad address by mouse and Enter and an immediate refused code by mouse. Check request counts. After the error, cross two animation frames and one queued task twice. Without clicking or waiting for focus, require the right active writable input, type and check only its value changed. Demonstrate failure on main with Chromium and the mouse. Add a widget case in `sign_in_page_test.dart` that holds `signIn`, submits six digits with the button and requires that Code has no focus until the refusal arrives, then has it. It is red on main and runs in CI.
- [ ] 1.2 Implement D1 in `sign_in_pages.dart`. Keep the existing checks, field values, selection, hints and error association. Include the two-sentence rationale. Add “Typing after an error corrects only the rejected field” to the browser checks in `docs/sign-in.md:233`. Run R1 in all three engines plus `sign_in_page_test.dart`, `first_admin_page_test.dart` and `sign_in_layout_test.dart`. Verify C1 in the delta and turn all three R1 rows green.

## 2. Match inline text

- [ ] 2.1 Write R2 first using the shipped theme, existing expanded fixture and enlarged scale. Compare the child paragraph's scaled font size times its transform into the enclosing paragraph with the sentence's scaled size. Include Related, compact departure and grouping ID. Check compact departure at 100% too. At 130% and 1440, hover the short grouping ID and require that the full ID in its tooltip is still enlarged. This assertion passes on main and must keep passing. Confirm the inline mismatch, then implement D2 and UI12 in `incident_widgets.dart`. Run R2, the existing ui12 cases and source ID checks. Verify C2 in the delta and turn R2 green.
- [ ] 2.2 [evidence] Before the PR capture seven pairs with matching data, main left and build right. Light: 390 and 820 px at 100%, 390 and 1440 at 130%, 390 and 820 at 200%. Dark: 820 at 130%. Add one comparison with `removed.html` from design.md. No sign-in pictures. List every difference in type, wrapping, line height, positions and hit areas across the full design checklist, including sizes without pictures. Name Moved to below 700 and To at 700–1000 at 100% (15 → 14). Verify keyboard and tap behavior. Link the pairs and send them to the coordinator and owner → evidence/visual-review.md
- [ ] 2.3 [user] Judge the pictures before the PR. Accept or reject each difference by name. Only the owner ticks this task. Fix and recapture any rejection first.

## Workflow follow-up

- Use only fixtures or shipped inputs, never prose. Isolate each case. Assert order and outcomes, inject clocks where needed, use generous hang guards only. No sleeps or retries. Fix failures before rerunning. Check gaming before heavy work, one headless browser and page at a time, no other heavy suite. Do not touch the production lane or shared volumes.
- Astra reviews code and the actual pairs, never Claude, at most three rounds. For sh1ny/specwright#392, `--prompt-file` is ignored for pre-ship. Supply the actual instructions through direct reviewer input. Capture the prompt actually sent and verify model, head, accessible pairs and applicable text from `Mastermind/rules/{simplest-first,libraries-first,review-scope,plan-size,design-fidelity,test-inputs,windows-ci-tests}.md` before round one counts. Keep Specwright result validation. Stop if this cannot be verified.
- Defend against lost or misdirected typing and double scaling. Preserve sign-in checks. Apply proposal exclusions. Require concrete steps showing a broken requirement, in-scope harm or regression. Other findings are notes once. Later rounds check fixes and their effects only. Stop for new machinery, 50% growth, over six tasks or about 250 handwritten product and test lines. Send remaining blockers together at the cap.
- After authorized publication, find both new widgets by name and verify they ran and passed in the final commit's CI logs. Report job and result. CI omits the browser script (`docs/sign-in.md:231-251`): run the whole new browser case on that commit in Chromium, Firefox and WebKit and report it separately. No skipped or missing case counts. Never start a Specwright PR watch: `pr.merge: agent` would merge automatically. The owner merges.
