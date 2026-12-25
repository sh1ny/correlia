# Tasks

## Test map

**Draft only.** Wait for the coordinator's review and the owner's design approval, including both choices in design.md. A new Opus 5.6 worker builds the approved plan.

`operator-console` R1: Correct a rejected sign-in field without clicking. R2: Inline incident references follow the sentence.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| R1 | Correct a local error | `tool/evaluation/test/console_sign_in.mjs` | `Typing corrects only the rejected field` | red |
| R1 | Correct a refused code | `tool/evaluation/test/console_sign_in.mjs` | `Typing corrects only the rejected field` | red |
| R2 | Read expanded incident details | `correlia_flutter/test/incident_console_test.dart` | `Inline incident text matches its sentence` | red |

Two new named cases. Both failures were measured on main: lost typing or read-only Code in browsers, 25.35 beside 19.5 in the widget. Reuse 23 sign-in and 11 first-admin widget cases, which check Flutter state and miss the browser fault. Keep the existing held-token browser check and `ui12 phone Related keeps even lines and a full-width touch target` at normal scale. Both controls already work.

## 1. Keep typing in the right field

- [ ] 1.1 Add R1 first in the existing script. Use independent fresh pages and synthetic request fixtures, not a prior login. On both routes use click and Enter for bad address, five digits and refused six digits (held until disabled and immediate). Cover blank and long setup tokens, repeated mistakes and token then address. Keep refused address and token, advance and back as controls. Check request counts. After the error or step, cross two animation frames and one queued task twice. Without clicking or waiting for focus, require the right active writable input, type and check only its value changed. Confirm Chromium fails on main.
- [ ] 1.2 Implement D1 in `sign_in_pages.dart`. Keep the existing checks, field values, selection, hints and error association. Include the two-sentence rationale. Run R1 in all three engines plus `sign_in_page_test.dart`, `first_admin_page_test.dart` and `sign_in_layout_test.dart`. Verify C1 in the delta and turn both R1 rows green.

## 2. Match inline text

- [ ] 2.1 Write R2 first using the shipped theme, existing expanded fixture and enlarged scale. Compare the child paragraph's scaled font size times its transform into the enclosing paragraph with the sentence's scaled size. Include Related, compact departure and grouping ID. Check compact departure at 100% too. Confirm the mismatch, then implement D2 and the approved size rule in `incident_widgets.dart`. Run R2, the existing ui12 cases and source ID checks. Verify C2 in the delta and turn R2 green.
- [ ] 2.2 [evidence] Check the binding references in design.md. Before the PR pair main left and build right at matching 1440, 820 and 390 widths, both themes, 100%, 130% and 200%, with comparable data. Include approved drawing comparisons and all entries in the picture checklist, especially Moved to below 700 and To at 700–1000 at 100%. Name every difference in type, wrapping, line height, positions and hit areas. Verify keyboard and tap behavior. Link the pairs and send them to the coordinator and owner → evidence/visual-review.md
- [ ] 2.3 [user] Judge the pictures before the PR. Accept or reject each difference by name. Only the owner ticks this task. Fix and recapture any rejection first.

## Workflow follow-up

- Use only fixtures or shipped inputs, never prose. Isolate each case. Assert order and outcomes, inject clocks where needed, use generous hang guards only. No sleeps or retries. Fix failures before rerunning. Check gaming before heavy work, one headless browser and page at a time, no other heavy suite. Do not touch the production lane or shared volumes.
- Astra reviews code and the actual pairs, never Claude, at most three rounds. For sh1ny/specwright#392, `--prompt-file` is ignored for pre-ship. Supply the actual instructions through direct reviewer input. Capture the prompt actually sent and verify model, head, accessible pairs and applicable text from `Mastermind/rules/{simplest-first,libraries-first,review-scope,plan-size,design-fidelity,test-inputs,windows-ci-tests}.md` before round one counts. Keep Specwright result validation. Stop if this cannot be verified.
- Defend against lost or misdirected typing and double scaling. Preserve sign-in checks. Apply proposal exclusions. Require concrete steps showing a broken requirement, in-scope harm or regression. Other findings are notes once. Later rounds check fixes and their effects only. Stop for new machinery, 50% growth, over six tasks or about 250 handwritten product and test lines. Send remaining blockers together at the cap.
- After authorized publication, find every new CI test by name and verify it ran and passed in the final commit's logs. Report job and result. CI omits the browser script (`docs/sign-in.md:231-251`): run it on that commit in Chromium, Firefox and WebKit and report R1 separately. No skipped or missing case counts. Never start a Specwright PR watch: `pr.merge: agent` would merge automatically. The owner merges.
