# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| incident-list-query → Share the incident criteria without widening them | IQ5 Canonical address | `correlia_flutter/test/console_shell_test.dart` | `IQ5 Canonical address` | green |
| incident-list-query → Share the incident criteria without widening them | IQ6 No partial parse | `correlia_flutter/test/console_shell_test.dart` | `IQ6 No partial parse` | red |
| incident-list-query → Share the incident criteria without widening them | SG1 A link keeps its meaning | `correlia_flutter/test/console_shell_test.dart` | `SG1 A link keeps its meaning` | green |
| incident-list-query → Share the incident criteria without widening them | SG1-G Grouped links and bad choices | `correlia_flutter/test/console_shell_test.dart` | `SG1-G Grouped links and bad choices` | red |
| incident-list-query → Group the selected open rows without changing the cut | SG5 One assignment per incident | `correlia_server/test/db/incident_console_feed_test.dart`, `correlia_flutter/test/incident_console_test.dart` | `SG5 One assignment per incident` | red |
| incident-list-query → Group the selected open rows without changing the cut | SG6 Groups across the cut | `correlia_server/test/db/incident_console_feed_test.dart`, `correlia_flutter/test/incident_console_test.dart` | `SG6 Groups across the cut` | red |
| change-feed → Return grouping facts only for the readable open window | SG7-G Quiet or concurrent changes | `correlia_server/test/db/incident_console_feed_test.dart` | `SG7-G Quiet or concurrent changes` | red |
| change-feed → Return grouping facts only for the readable open window | SG8-G Invisible competitors | `correlia_server/test/db/incident_console_feed_test.dart`, `correlia_server/test/e2e/call_access_e2e_test.dart` | `SG8-G Invisible competitors` | red |
| change-feed → Return grouping facts only for the readable open window | SG9-G Wire choices | `correlia_server/test/e2e/call_access_e2e_test.dart` | `SG9-G Wire choices` | red |
| change-feed → Return grouping facts only for the readable open window | SG10-G Mixed responses | `correlia_server/test/e2e/call_access_e2e_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SG10-G Mixed responses` | red |
| change-feed → Return grouping facts only for the readable open window | SG11-G Quiet and busy grouped reads | `correlia_server/test/db/incident_console_read_budget_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SG11-G Quiet and busy grouped reads` | red |
| operator-console → Choose grouping without applying drafts | SG12-G Choose and clear | `correlia_flutter/test/console_shell_test.dart` | `SG12-G Choose and clear` | red |
| operator-console → Choose grouping without applying drafts | SG15-G Reach the menu across folds | `correlia_flutter/test/incident_console_test.dart` | `SG15-G Reach the menu across folds` | red |
| operator-console → Explain the group and the omissions | SG16-G Names and counts | `correlia_flutter/test/incident_console_test.dart` | `SG16-G Names and counts` | red |
| operator-console → Explain the group and the omissions | SG16-L Partial and absent groups | `correlia_flutter/test/incident_console_test.dart` | `SG16-L Partial and absent groups` | red |
| operator-console → Hold grouped positions until the reader is ready | SG17 Groups change while reading | `correlia_flutter/test/incident_console_test.dart` | `SG17 Groups change while reading` | red |
| operator-console → Hold grouped positions until the reader is ready | SG18-G Recovery and replacement | `correlia_flutter/test/console_shell_test.dart`, `correlia_flutter/test/incident_feed_controller_test.dart` | `SG18-G Recovery and replacement` | red |

This is the coordinator's requested task draft before independent review. Do not apply until the coordinator records the review outcome and the owner approves this plan and authorizes the build. No earlier approval applies. Green means unchanged archived coverage to rerun. Start changed cases red, check the intended failure, then turn the row green after all named suites pass. Use AGENTS.md, mise, isolated fixtures, barriers, explicit zones and injected clocks. Never read prose in tests. Commit each group only when all its tasks are ticked. Recount against the base at every group and enforce the design limits.

## 1. Answer grouped reads within the existing scope

- [ ] 1.1 Extend the feed, budget and raw access tables for SG5, SG6 and SG7-G through SG11-G. Start with request JSON against D1. Cover numeric ties, every rank, nulls, removed actors, renamed and duplicate teams, hidden competitors, shared alerts, 499/500/503, both SG6 fixtures, empty pages and concurrent commits. Include anonymous, removed, denied, newly granted, viewer and admin reads. Hold both slots and inject expiry.
- [ ] 1.2 Extend the query, snapshot and view YAML as proposed in D4. Generate both clients and server models with no migration. Pass SG9-G and the old request half of SG10-G through both calls. Verify equality and clearing through changed requests, no new method and no data on malformed values.
- [ ] 1.3 Count in each scoped open path and attach grouping facts only to selected opens. Pass the server rows above and IQ1 through IQ10, SG2 through SG11, TR5 through TR7 and the existing cursor and budget tests. Compare exact ID order, totals, reasons and independent updates. Document both calls, mixed versions, upgrade and rollback in docs/console-feed.md.

## 2. Carry the choice through links and recovery

- [ ] 2.1 Write failing SG1-G, IQ6, SG10-G, SG11-G and SG18-G cases in the shell and controller suites. Replace the obsolete bad `group=team` examples at console_shell_test.dart:2761 and 3345 with a genuinely invalid value. Keep both error-focus directions, Show all after a draft and pasted-offset blur. Exercise duplicate decoded names, sign-in, Alerts, history, offline edits, A/B/A, stale errors and stale panel work.
- [ ] 2.2 Extend readIncidentLink, incidentAddress and the existing response gate. Check absent maps with both older totals and reasons, malformed counts and pairs, no opens and Ended only. Pass IQ5/6, SG1, SG1-G, SG10-G, SG11-G, controller SG18-G, IQ14/15/17, SR1 through SR5 and SG14/18. Verify no poller, early badge, speech, cursor or retry effects. Update sharing examples in correlia_flutter/README.md and docs/sign-in.md.

## 3. Operate Group in both layouts

- [ ] 3.1 Start SG12-G and SG15-G red. Exercise direct and folded choices, menu dismissal across folds, draft preservation, reset, invalid time correction, combined restrictions, threshold lines, Ended only and all Clear notes. Use the existing keyboard, semantics and layout helpers at the design widths, scales, short heights and both themes.
- [ ] 3.2 Extend IncidentControls, the range fit calculation and English messages. Reuse the choice menu, disclosure and focus handling. Pass SG12-G, SG15-G, IQ11/13 and SG12 through SG15 including no-op, first read, blur and fold cases. Verify one history step, immediate panel reset and no change to the typed time precision.

## 4. Keep headings and live positions honest

- [ ] 4.1 Add failing widget cases for SG5/6, SG16-G, SG16-L, SG17 and shell SG18-G. Include long labels, real No team, duplicate keys in speech, both ends of partial lists, reversed blocks, same-index owner switch, reversal before apply, same-size ID swap, quiet rename, held reasons, frozen-only group, multiple freezes, re-entry and rights replacement while selected.
- [ ] 4.2 Partition the accepted opens and extend placed state and movement counting. Render the static headings, order remark, spoken row prefix and omission suffix. Preserve pinned details and the row-only keys. Pass the mapped widget cases plus UI3 through UI8, UI21 through UI24, IQ12/16/17 and SG16/18. Verify the draft and Show changes remain usable together.
- [ ] 4.3 Finish the operator guide and add the note to changes/0.2.0.md. Leave VERSION and 0.1.0 untouched. Run scoped formatting, analysis, generation checks and strict validation. Recount the modified requirement descriptions manually before archive.

## 5. Compare the complete build before a walk or PR

- [ ] 5.1 [evidence] Extend tool/evaluation/test/console_sign_in.mjs in headless Chromium, Firefox and WebKit. Check links, reload, Back, Forward, Tab and reverse Tab, menu and row keys, accessible names, folds, pasted times, lost access, offline recovery and sign-out. Adapt affected row-name selectors without weakening the assertions. Record observed outcomes without credentials → evidence/browser.md
- [ ] 5.2 [evidence] Measure both histories and scopes on the built calls under the fixed design protocol. Record isolated cost deltas, bytes, plans, all concurrent comparisons, lost answers under both branches, repeat decisions, cleanup and the final size. Report control failures separately. Update the documented limitations. No timing gate in CI → evidence/measurements.md
- [ ] 5.3 [evidence] Verify all drawing pins, including approved additions. Capture and inspect all 408 pairs and additional designer states outside Git, drawing left and build right. Include the D1 draft regression. Record hashes, dimensions, alignment, contrast, keyboard focus, speech, short windows, 200% and each difference. Have the reviewer inspect the pairs. Fix each new difference or obtain the owner's individual approval before a walk or PR → evidence/visual-review.md
