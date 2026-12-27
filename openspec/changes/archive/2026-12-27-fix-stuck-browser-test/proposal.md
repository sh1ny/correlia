# Proposal

## Why

The browser test `built console claims signs in reloads receives a live alert and signs out` can hang until GitHub stops the job after an hour ([issue 183](https://github.com/sh1ny/correlia/issues/183)). Four CI and release jobs ended that way on 2026-12-27. This blocks release 0.1.0 and pull request 181.

The test measures where "Sign out" is and then clicks there. In between, the status changes from "Connecting" to "Live", which is a shorter word, and the button moves 49 pixels. The click misses, and the helper waits forever for a request that the page never sends. This was reproduced in 7 of 19 local runs. The GitHub logs do not name the step, so the same cause there is likely but not proven.

The work supports the release and advances no exit criterion of a milestone.

## What Changes

- The test waits for "Live" after each sign-in.
- Each browser step has a limit of two minutes. When it expires, the error names the step without the setup token or the code.
- The helper stops Chrome and exits when its input ends, also during a step. If it does not, the test stops the helper and Chrome together.
- `docs/systemd.md` and the Compose guide explain the log's database warning after a restart. It is expected and harmless if it lists only `Missing Column` and `Missing Index` entries. Any other entry is a real fault. In both cases the suggested repair is not to be run.
- `changes/0.1.0.md` gets one line about the same warning, with the same condition.

Not in this change: product code, including a fixed width for the status, `VERSION`, the CI workflows, retries, and any test that reads the guides or release notes.

We defend against a click that misses because the page still moves, and against a hang that hides its own error.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. No requirement changes, so `.openspec.yaml` sets `skip_specs: true`.

## Impact

Five files: `tool/evaluation/test/https_access_test.dart`, `tool/evaluation/test/https_browser.mjs`, `docs/systemd.md`, `tool/evaluation/bundle/README.md` and `changes/0.1.0.md`. About 50 changed lines outside this folder.

Pull request 181 also changes `changes/0.1.0.md`. It adds the first point of the list "Before you install", and this change adds the last one. It shares no other file.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Fix the test, not the console

- **Choice:** Wait for "Live" in the test. Leave the moving button as it is.
- **Rejected:** A fixed width for the status in the console. That is a product change for a later version. A user whose click misses can click again.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user (stated in the task, 2026-12-27)

### S2: Explain the database warning

- **Choice:** One short paragraph in each guide and one line in the release notes. They call the warning harmless only for the entries that Correlia causes itself (D5).
- **Rejected:** Only the systemd guide. The same server logs the same warning under Compose, as the logs of an earlier Compose installation show.
- **Reversal cost:** low
- **Important:** yes, users see it
- **Chosen by:** user (stated in the task, 2026-12-27, for the Compose guide on the condition that the warning appears there). The condition on "harmless" came from the design review. The owner approved it on 2026-12-27: "Use the corrected text about the database warning in the 0.1.0 release notes and guides? → Yes, use the new text (recommended)".
