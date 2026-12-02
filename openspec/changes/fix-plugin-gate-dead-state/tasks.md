# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| `external-plugin-host` → Child lifetime and shutdown | Host is killed | `correlia_server/test/plugin/plugin_lifecycle_test.dart`; `correlia_server/test/plugin/plugin_host_death_observer_test.dart` | `host SIGKILL yields verified stdin-EOF child exit`; `accepts a confirmed exact child in state X` | green |
| `external-plugin-host` → Child lifetime and shutdown | Exit evidence does not confirm the exact child | `correlia_server/test/plugin/plugin_host_death_observer_test.dart` | `rejects state X without a readable pidfd`; `rejects a reused PID in state X`; `rejects a live child in state S despite a readable pidfd` | green |
| `external-plugin-host` → Child lifetime and shutdown | Shutdown does not cooperate | `correlia_server/test/plugin/plugin_lifecycle_test.dart` | `uncooperative child is forcibly stopped and reaped` | green |

## 1. Confirm watched-child exit

- [x] 1.1 Feed fake `/proc` snapshots to the observer's exit check for `Z`, `X`, absent, live, reused PID, and missing `POLLIN`. Run the new unit tests against the extracted old predicate and confirm only the exact, confirmed `X` case fails.
- [x] 1.2 Accept `X` only with the exact identity and `POLLIN`. Apply that rule to teardown after each owned child's pidfd wait, preserve the proof failure message, and update the lifecycle state assertion. Run the new unit tests, `plugin_gate_test.dart`, and `plugin_lifecycle_test.dart` and mark the test map green.
- [x] 1.3 Record C1 in the delta and C2 in `observePluginHostDeath` documentation. Check both destinations and run strict OpenSpec validation.

## Workflow follow-up

- Run Claude pre-ship review. Open and watch the PR, link issue #97, then archive on the PR branch without merging.
