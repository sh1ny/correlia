# Tasks

## Test map

No delta specs. This maintenance change keeps the production contract. `correlia_server/test/db/icinga2_stream_stop_test.dart` covers shutdown of a live sweep and retains the unhooked lock-timeout check.

## 1. Order reclamation shutdown by events

- [x] 1.1 Isolate `stop_cancels_a_live_reclamation_pass` from HTTP and let its existing test-only hook own sweep timing. Record C1, C2 and C3 at their code destinations. Verify that the cutoff row is locked before stop, then available and rolled back before releasing the hook.
- [x] 1.2 Run the stop test file, including the unhooked sweep check. After the gaming check, repeat the target alone without retries and under CPU load if permitted.

## Workflow follow-up

- Record verification and sibling findings in the PR description.
- Pass the Claude pre-ship review, ship and watch the PR, and archive on the PR branch. The owner decides whether to merge.
