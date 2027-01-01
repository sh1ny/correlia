# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| call-access → Exact access list | AC1 Admitted calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC1 Admitted calls` | red |
| call-access → Exact access list | AC2 Refused calls | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC2 Refused calls` | green |
| call-access → Exact access list | AC3 Absent even for admins | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC3 Absent even for admins` | green |
| call-access → Exact access list | AC4 Installation boundary | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Exact access list | LP5 Production request | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC4 Installation boundary` | green |
| call-access → Exact access list | H15 No privilege from the site | `tool/evaluation/test/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |
| call-access → Exact access list | H16 Revoked live access | `tool/evaluation/test/https_access_test.dart` | `built console claims signs in reloads receives a live alert and signs out` | green |
| call-access → Exact access list | AC13 Team rights stop at the incident | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC13 Team rights stop at the incident` | green |
| call-access → Exact access list | AC15 Team administration is installation wide | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC16 All calls and streams` | green |
| call-access → Exact access list | AC16 All calls and streams | `correlia_server/test/e2e/call_access_e2e_test.dart` | `AC16 All calls and streams` | red |
| call-access → Exact access list | AC17 No resource bypass | `correlia_server/test/e2e/team_access_e2e_test.dart` | `AC17 No resource bypass` | green |
| call-access → Admission does not grant every row | TR5 Same session across a grant change | `correlia_server/test/e2e/team_access_e2e_test.dart` | `TR5 Same session across a grant change` | green |
| call-access → Admission does not grant every row | TR6 Refusing check | `correlia_server/test/e2e/team_access_e2e_test.dart` | `TR6 Refusing check` | green |
| call-access → Admission does not grant every row | TR7 Separate roles | `correlia_server/test/e2e/team_access_e2e_test.dart` | `TR7 Separate roles` | green |
| call-access → Admission does not grant every row | TR8 Active caller required | `correlia_server/test/db/incident_console_feed_test.dart` | `TR8 Active caller required` | green |
| call-access → Admission does not grant every row | LV1 One view per live read | `correlia_server/test/e2e/team_access_e2e_test.dart` | `TR5 Same session across a grant change` | green |
| call-access → Admission does not grant every row | LV2 No bypass for a live admin | `correlia_server/test/e2e/team_access_e2e_test.dart` | `TR6 Refusing check` | green |
| incident-list-query → Share the incident criteria without widening them | IQ5 Canonical address | `correlia_flutter/test/console_shell_test.dart` | `IQ5 Canonical address` | green |
| incident-list-query → Share the incident criteria without widening them | IQ6 No partial parse | `correlia_flutter/test/console_shell_test.dart` | `IQ6 No partial parse` | green |
| incident-list-query → Share the incident criteria without widening them | SG1 A link keeps its meaning | `correlia_flutter/test/console_shell_test.dart` | `SG1 A link keeps its meaning` | green |
| incident-list-query → Share the incident criteria without widening them | SG1-G Grouped links and bad choices | `correlia_flutter/test/console_shell_test.dart` | `SG1-G Grouped links and bad choices` | green |
| incident-list-query → Share the incident criteria without widening them | NF1 Share exact identities | `correlia_flutter/test/console_shell_test.dart` | `NF1 Share exact identities` | red |
| incident-list-query → Match exact choices before ranking | NF2 Validate decoded requests | `correlia_server/test/e2e/call_access_e2e_test.dart` | `NF2 Validate decoded requests` | red |
| incident-list-query → Match exact choices before ranking | NF3 Assignments and shortcuts | `correlia_server/test/db/incident_console_feed_test.dart` | `NF3 Assignments and shortcuts` | red |
| incident-list-query → Match exact choices before ranking | NF4 Rule and member identity | `correlia_server/test/db/incident_console_feed_test.dart` | `NF4 Rule and member identity` | red |
| incident-list-query → Match exact choices before ranking | NF5 Both paths and the cut | `correlia_server/test/db/incident_console_feed_test.dart` | `NF5 Both paths and the cut` | red |
| incident-list-query → Find names without downloading a directory | NF6 Beyond the first fifty | `correlia_server/test/db/incident_console_feed_test.dart` | `NF6 Beyond the first fifty` | red |
| incident-list-query → Find names without downloading a directory | NF7 Bound the request | `correlia_server/test/e2e/call_access_e2e_test.dart` | `NF7 Bound the request` | red |
| team-access → Scope names before disclosing a choice | NF8 Names are readable facts | `correlia_server/test/e2e/team_access_e2e_test.dart` | `NF8 Names are readable facts` | red |
| team-access → Scope names before disclosing a choice | NF9 No hidden competitors | `correlia_server/test/db/incident_console_feed_test.dart` | `NF9 No hidden competitors` | red |
| team-access → Scope names before disclosing a choice | NF10 A grant changes during a page | `correlia_server/test/db/incident_console_feed_test.dart` | `NF10 A grant changes during a page` | red |
| change-feed → Return evidence for exact filters | NF11 Quiet and empty windows | `correlia_server/test/db/incident_console_feed_test.dart` | `NF11 Quiet and empty windows` | red |
| change-feed → Return evidence for exact filters | NF12 Two places and one deadline | `correlia_server/test/db/incident_console_read_budget_test.dart` | `NF12 Two places and one deadline` | red |
| change-feed → Return evidence for exact filters | NF13 Mixed server answers | `correlia_flutter/test/incident_feed_controller_test.dart` | `NF13 Mixed server answers` | red |
| change-feed → Return evidence for exact filters | NF14 Old calls and new admission | `correlia_server/test/e2e/call_access_e2e_test.dart` | `NF14 Old calls and new admission` | red |
| operator-console → Choose grouping without applying drafts | SG12-G Choose and clear | `correlia_flutter/test/console_shell_test.dart` | `SG12-G Choose and clear` | green |
| operator-console → Choose grouping without applying drafts | SG15-G Reach the menu across folds | `correlia_flutter/test/incident_console_test.dart` | `SG15-G Reach the menu across folds` | red |
| operator-console → Choose one exact name at a time | NF15 Find and choose | `correlia_flutter/test/incident_console_test.dart` | `NF15 Find and choose` | red |
| operator-console → Choose one exact name at a time | NF16 Read and operate every state | `correlia_flutter/test/incident_console_test.dart` | `NF16 Read and operate every state` | red |
| operator-console → Choose one exact name at a time | NF17 Count and clear | `correlia_flutter/test/console_shell_test.dart` | `NF17 Count and clear` | red |
| operator-console → Keep lists and choices in the same session | NF18 Slow, empty or failed lookup | `correlia_flutter/test/incident_console_test.dart` | `NF18 Slow, empty or failed lookup` | red |
| operator-console → Keep lists and choices in the same session | NF19 Ignore obsolete pages | `correlia_flutter/test/incident_feed_controller_test.dart` | `NF19 Ignore obsolete pages` | red |
| operator-console → Keep lists and choices in the same session | NF20 Read through a change | `correlia_flutter/test/incident_console_test.dart` | `NF20 Read through a change` | red |
| operator-console → Keep lists and choices in the same session | NF21 Rights and recovery | `correlia_flutter/test/console_shell_test.dart` | `NF21 Rights and recovery` | red |

Draft for the coordinator's independent review. Wait for the review record, drawing pins and owner approval of this plan and build. Never infer approval from C or D. Follow AGENTS.md and its named skills. Use mise and only the relevant test files. Red means prove the intended failure before implementation. Green carryovers rerun in their named group. Give each rule one proof: admission and decoding in raw calls, data facts and deadlines in PostgreSQL, response gates in the controller, navigation in the shell, control behavior and speech in widgets. Use the existing synthetic fixtures, hand-written fakes, held transactions, completers and injected clocks. No sleeps, elapsed correctness checks or tests reading prose. Each group must pass with all its tasks ticked before its commit. Recount against c2883077 after each group. Stop on projected limits. No push between groups.

## 1. Find eligible choices

- [ ] 1.1 Extend the raw role table and generated method inventory for AC1, AC16, NF7, NF8 and NF14. Start with a raw call that cannot succeed on main. Cover anonymous, removed, viewer, operator, outsider, conflicting grants, admin, denied admin and wrong dispatch. Check existing AC2 to AC4, AC13, AC15, AC17, LP5, H15 and H16 at their mapped boundaries. Keep teams.search private.
- [ ] 1.2 Add failing NF6, NF10 and NF12 cases. Use 2,000 teams and 20,000 people with a last eligible owner, exact and overfull pages, repeated names and literal prefixes. Hold one view across a grant change. Occupy both slots in either order and expire the injected deadline. Verify failure for the intended missing behavior, not a real-time deadline.
- [ ] 1.3 Add the generated enum, choice, page, endpoint method and explicit allowlist entry. Implement shared scoped candidates, validation, stable order and bounded lookahead. Generate clients and test helpers. Document the viewer call and sharing scope in docs/console-feed.md. Pass 1.1 and 1.2 including sign_in_registry_test.dart, TR5 through TR8 and LV1/2. Confirm no migration, directory, hidden lookahead, private log value or extra budget.

## 2. Narrow both incident reads

- [ ] 2.1 Start NF2 through NF5, NF9 and NF11 red in the named tables. Use an old request and a raw new body to demonstrate ignored fields. Cover different owners with lookalike text, removed accounts, actual admin memberships, a key mine, an empty readable team, unknown and hidden IDs, inactive sources, missing alerts and shared and departed members. Compare results with and without hidden competitors.
- [ ] 2.2 Extend ConsoleIncidentQuery, ConsoleIncidentSnapshot and IncidentSearch, regenerate and implement exact matches in both reader paths. Pass NF2 through NF5 and NF9 with all orders, group counts, bounds, both statuses, summary on a different member, 499/500/501 and ties. Check IQ1 to IQ4, IQ9/10, SG2 through SG9 and SG6 grouped cut coverage. No new history work on unrestricted calls.
- [ ] 2.3 Return scoped selectedNames, including an empty collection for shortcuts alone or unavailable choices. Pass NF11 on empty and live windows, equal-version rename and loss, old clients, ledger invariance and independent updates. Recheck budget and projection tests. Document the optional fields, version order, error and rollback in docs/console-feed.md.

## 3. Preserve links and reject obsolete answers

- [ ] 3.1 Extend the existing fake window and FakeIncidentApi with missing versus empty selections and controlled menu completions. Start NF1, NF13 and NF19 red. Exercise direct links before sign-in, encoded delimiters, duplicate decoded terms, mine versus key:mine, bad time precedence, history, a late denial, old snapshots and old feed windows with both earlier maps.
- [ ] 3.2 Extend readIncidentLink, incidentAddress and the existing controller response gate. Pass NF1, NF13, IQ5/6, SG1, SG1-G and SG10 with all optional fields, empty and Ended only. Retain the invalid untagged team cases. Check no address, badge, cursor or speech effects on rejection. Update sharing examples and identifier disclosure in docs/sign-in.md and correlia_flutter/README.md.
- [ ] 3.3 Add the adapter and scoped menu request to IncidentFeedController. Pass NF19 for visit, edit, page, A/B/A, pending replacement and access precedence with fake completions. Run SR1 through SR5 and IQ14/15/17. Verify a busy lookup does not move a live retry and no obsolete call starts after disposal.

## 4. Operate the approved controls

- [ ] 4.1 Start NF15 through NF18 and SG15-G red. Exercise open, edit without request, Find, no hits, retry, paging in both directions, long and equal names, removed people, keyboard, touch and speech. Use the existing width helpers and every boundary in design.md. Test both themes at normal and double text, including short viewports. Start NF20 and NF21 with held 1039, quiet rename, lost grant and sign-out.
- [ ] 4.2 Reuse the menu frame, English messages and a single submitted picker. Implement the approved direct and folded placement and all lookup states. Pass NF15/16/18 and SG15-G, including local text keys, dismissal, checked options, no clipped text, full speech, focus across folds and no background typing requests.
- [ ] 4.3 Connect choices to the applied query, disclosure and Clear. Keep drafts and bounds intact. Pass NF17/20/21, SG12-G, IQ11 to IQ17 and SG12 through SG18 including stale labels, transport, selected text, badge, frozen count, empty and omitted states. Keep the two unrelated #207 observations out of scope.
- [ ] 4.4 Update docs/console-feed.md and changes/0.2.0.md for the new controls and limits. Leave VERSION and 0.1.0 alone. Check scoped analysis, formatting and generated output, run strict validation and manually count every MODIFIED description again before archive. Verify each mapped row has passed its assigned check.

## 5. Compare the complete build before a walk or PR

- [ ] 5.1 [evidence] Extend tool/evaluation/test/console_sign_in.mjs, including the forward and reverse Tab stops near line 522. Run headless Chromium, Firefox and WebKit. Record focus, accessible names, menu scroll and selection, links, reload, history, sign-out, offline, refusal, lost grant and retained drafts at the actual controls. Note any screen reader not exercised. Use no real identities → evidence/browser.md
- [ ] 5.2 [evidence] Run the fixed long-history protocol in design.md on a private copy under the 25-minute limit. Record fixture, driver changes, isolated costs, winners before live work, matched controls, menu costs, gaps, both verdict branches as applicable, losses, repeats, cleanup and size. An incomplete comparison is not a pass. Update documented limits → evidence/measurements.md
- [ ] 5.3 [evidence] Check approved pins and pair every E manifest entry using the written rule. Inspect drawing left and build right with the reviewer. Record external paths, hashes, dimensions, visible rows, colors, focus, speech, scrolling, 200% and every difference. Fix each or record individual owner acceptance before any walk or PR → evidence/visual-review.md
