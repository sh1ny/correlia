## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Enrichment and simulator evidence | Matcher and instant-query results agree with the demo table | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | `mise check verifies all eight delivered observations and releases its run` | green |
| Enrichment and simulator evidence | An instant query sends the wrong observation time | `correlia_server/test/unit/tool/enrichment_demo_evidence_test.dart` | `A shared wrong query and event time fails against the independent receipt` | green |
| Enrichment and simulator evidence | A capture exceeds the canonical label bound | `correlia_server/test/unit/matcher/actions_test.dart`; `correlia_server/test/unit/simulator/rule_simulation_test.dart` | `direct matcher capture of 1025 characters`; `staged matcher capture of 1025 characters`; `a_failing_action_discards_only_its_rule_s_patch` | green |
| Enrichment and simulator evidence | A local patch exceeds the canonical link-count bound | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | `concurrent mise checks use independent stacks` | green |
| Enrichment and simulator evidence | The simulator disagrees or fails | `correlia_server/test/unit/tool/enrichment_demo_evidence_test.dart` | `Simulator malformed JSON and altered matcher actions fail` | green |

## 1. Keep rollback and move capture proof

- [x] 1.1 Verify A1 before implementation. Apply a temporary 35 ms reply delay to the `(x+)` capture of 1,025 `x` characters. Run the existing concurrent demo test and observe `regex_timeout` instead of `too_long`. Remove the fault before applying the fix.
- [x] 1.2 Replace the failing demo capture with the local link-count failure (C1). Keep the retained-event checks, the simulator's full action trace and the two independent stacks (C2). Use the existing matcher test clock for both the direct and staged 1,024/1,025 cases and check exact `too_long` in the simulator rollback test (C3). Re-run the affected unit and end-to-end tests, including the carried scenarios.
- [x] 1.3 [evidence] Run the new concurrent demo test and the matcher boundary cases under the identical 35 ms fault. Record the red and green results, remove the fault, and verify the checked-in code without it → evidence/controlled-delay.md
