# Tasks

Draft for the coordinator's design review. Do not apply before review and owner approval.

## Test map

B is `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart`. All rows cover `workspace-tooling`.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Real Chrome demo waits | Slow work completes | B | Real Flutter app uses localhost after an API retry and clears a live alert | red |
| Real Chrome demo waits | Slow work completes | B | Late prompt and verification advance the viewer | red |
| Real Chrome demo waits | Progress stops | B | Guard names missing observation and shows both open pipes | red |
| Real Chrome demo waits | The demo fails first | B | Error or unexpected exit ends the active step | red |

## 1. Observe the demo

- [ ] 1.1 Add the three small stream and guard cases in B. Confirm failure for missing progress, lost diagnostics and late detection. Cover split and batched lines, warnings, premature zero and nonzero exits, a held browser action and an error before EOF.
- [ ] 1.2 Implement D2 and the manual guard input in B. Verify the cases without Chrome, real delays or credentials. Check normal stop, a late error and one cleanup. Mark those rows green.

## 2. Run both real paths

- [ ] 2.1 Hold initial port selection as in Proof and demonstrate the old readiness timeout by advancing only the scoped timers. Keep every browser assertion.
- [ ] 2.2 Apply D1 to both launches and the demo's test path. Document C1 and check that normal interactive and check-mode defaults stay unchanged. Connect D2 through Chrome and teardown, including the verified retry and SIGINT.
- [ ] 2.3 From `correlia_server`, run `mise exec -- dart test tool/demo/test/browser_enrichment_demo_test.dart` with headless Chrome. Require both real cases, release and all focused tests to pass. Mark the remaining row green.
