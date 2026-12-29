# Proposal

## Why

Both Real Chrome tests failed in [#188](https://github.com/sh1ny/correlia/issues/188), one before server readiness and one without saying how far the demo got. These checks support M4's signed-in console coverage (SEC-4), not the owner's outage exercise.

## What Changes

- Wait for readiness and browser observations in both tests. Keep a generous hang guard and the demo command's current defaults.
- Report the pending step and demo output on failure. Stop waiting on an error or unexpected exit, even during browser work.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `workspace-tooling`: specify how the headless demo checks wait and report failures.

## Impact

Only the two checks in `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart` and their test-only path through `enrichment_demo.dart`. No new dependencies, CI settings or release notes.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Limit the fix to #188

- **Choice:** Protect these tests against slow work, missing progress and early failure. Keep the real browser and all assertions.
- **Rejected:** Changing the console, public demo limits, other tests or #154 helpers would change unrelated behaviour. Exclude #190, #191, #194, new features, releases and `VERSION`.
- **Reversal cost:** low
- **Important:** no. The scope leaves user behaviour unchanged.
- **Chosen by:** user
