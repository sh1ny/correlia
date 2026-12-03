# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| `external-plugin-host`: Child lifetime and shutdown | Host is killed | `correlia_server/test/plugin/plugin_lifecycle_test.dart` | `host SIGKILL yields verified stdin-EOF child exit` | green |
| `external-plugin-host`: Child lifetime and shutdown | Exit evidence does not confirm the exact child | `correlia_server/test/plugin/plugin_host_death_observer_test.dart` | `rejects state X without a readable pidfd`, `rejects a reused PID in state X`, `rejects a live child in state R despite a readable pidfd` | green |
| `external-plugin-host`: Child lifetime and shutdown | Exit has no stdin-EOF evidence | `correlia_server/test/plugin/plugin_host_death_observer_test.dart` | `an exact exit without a valid stdin EOF marker fails proof` | green |
| `external-plugin-host`: Child lifetime and shutdown | Shutdown does not cooperate | `correlia_server/test/plugin/plugin_lifecycle_test.dart` | `uncooperative child is forcibly stopped and reaped` | green |

## 1. Verify exit by receipt

- [x] 1.1 Add the missing and invalid EOF marker regressions before changing the observer. Update the real lifecycle test to assert evidence with no elapsed threshold. Run the observer unit test and record the red result without waiting five seconds or inducing a slow runner.
- [x] 1.2 Require the exact child exit and EOF marker before teardown (C1). Implement D1's bounded waits and diagnostic elapsed time (C2). Adjust the lifecycle and gate runner timeouts to leave time for cleanup, retain the separate uncooperative shutdown assertion (C3), and correct the current guide under S2. Verify with `plugin_host_death_observer_test.dart`, `plugin_lifecycle_test.dart`, `plugin_gate_test.dart`, Dart analysis, and OpenSpec validation.

The PR feedback round adds two boundary checks in `plugin_host_death_observer_test.dart`: zero remaining proof time still accepts a readable exit, and a poll with no events fails with a named hang error. It also checks that the real-process callers still pass after giving cleanup waits separate guards.

## Workflow follow-up

- Run Claude pre-ship review. The PR closes #97 and names test rules 1 and 4.
- Wait for CI and both GitHub reviews of the code head. Archive and sync the spec on the PR branch. The owner merges.
