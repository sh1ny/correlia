# Tasks

Owner approval (2026-12-29): "Should I close the gap and then build the Chrome demo test fix?" The owner chose "Yes, fix it and build", described as "One short check of the new text comes first". The plan includes the RPC fix. Build only after that check passes. This does not authorize a merge.

## Test map

B is `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart`. All rows cover `workspace-tooling`.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Real Chrome demo waits | Slow work completes | B | Real Flutter app uses localhost after an API retry and clears a live alert | green |
| Real Chrome demo waits | Slow work completes | B | Late prompt and verification advance the viewer | green |
| Real Chrome demo waits | Progress stops | B | Guard names missing observation and shows both open pipes | green |
| Real Chrome demo waits | The demo fails first | B | Error or unexpected exit ends the active step | green |
| Real Chrome demo waits | The demo exhausts its own budget | B | Zero viewer budget names build-nats and exits with 1 | green |

## 1. Observe the demo

- [x] 1.1 Add the three small stream and guard cases in B. Confirm failure for missing progress, lost diagnostics and late detection. Cover all initial markers in one chunk, warnings, premature zero and nonzero exits, a held browser action and an error before EOF.
- [x] 1.2 Implement D2 and the manual guard input in B. Verify the cases without Chrome, real delays or credentials. Check normal stop, a late error and one cleanup. Mark those rows green.

## 2. Run both real paths

Fail immediately on `Demo failed:` and handle losing futures' errors. Arm `Verified` before Enter. Disable exit watches before planned server stops, Chrome close and final Ctrl-C.

- [x] 2.1 Demonstrate the old readiness timeout by overriding timers only during held port selection. Restore real timers and keep every browser assertion.
- [x] 2.2 Add the zero-duration viewer driver test first. Require `Demo failed: build-nats: deadline expected command completed, got expired` and exit 1. Apply D1 to both launches, the driver scenario, the broker, stream, HTTP and RPC limits. Recompute time left at each stage. Verify the zero case and mark its row green. Document C1 and preserve normal and `--check` defaults. Connect D2 through Chrome and teardown. Keep accessible names except while a code is visible.
- [x] 2.3 From `correlia_server`, run `mise exec -- dart test tool/demo/test/browser_enrichment_demo_test.dart` with headless Chrome. Require both real cases, release and all focused tests to pass. Mark the remaining row green.
