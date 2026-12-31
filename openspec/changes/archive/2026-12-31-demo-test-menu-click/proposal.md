# Proposal

## Why

The signed viewer test can miss "Close navigation" while the menu slides in. The open menu then hides the button the test needs next. This fits CI run 52980182612, which did not log the click coordinates. The fix protects M4's signed-in console checks (SEC-4), not a manual exit criterion.

## What Changes

Wait for the menu to reach the window edge before aiming at "Close navigation" or "Alerts". Name that wait if it fails.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. `workspace-tooling` already requires observation-based waits under "Real Chrome demo waits".

## Impact

Only `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart`, about 20 lines. No changes to the console, server, demo, limits, dependencies, other tests or release notes. Issues 154 and 197 stay separate.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Fix the two menu openings together

- **Choice:** One test helper for both clicks at risk.
- **Rejected:** Changing the console would change what users see to fix a test timing error.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user, item 782 on 2026-12-31. Approval covers planning and building, not merging.
