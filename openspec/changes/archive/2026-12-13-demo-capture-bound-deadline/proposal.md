## Why

On PR #113, two concurrent demo runs rejected an oversized capture as `regex_timeout` before canonical label validation could return `too_long` ([#114](https://github.com/sh1ny/correlia/issues/114)). This fixes a regression risk in the completed M2 enrichment demo before M3 change 4. It does not add an M3 exit criterion.

## What changes

- Use a link-count violation to keep the matcher rollback assertion in the demo and its simulator trace without a regex call.
- Verify the capture's exact `too_long` result and patch rollback in a matcher test with a controlled clock.
- Run both stacks and the matcher test with the same delayed isolate reply used to reproduce #114.

## Capabilities

### New capabilities

None.

### Modified capabilities

- `workspace-tooling`: The demo verifies the existing matcher rollback with a link-count violation instead of an oversized capture.

## Impact

Demo rules and evidence checks, plus matcher and simulator tests. No production code, operator configuration, migrations or dependencies change. The instant-query and webhook reply deadlines are tracked separately in [#115](https://github.com/sh1ny/correlia/issues/115).

Specwright found the Orca-created branch instead of a checkout of `main`. The pinned 0.39.1 binary was bootstrapped for this workspace. The manual branch gate found a clean `bugfix/demo-capture-bound-deadline` at `origin/main` (`9a5637a`) and no archived change of the same name.

## Decision Making

DECISION_MAKING: important
Source: setting

### S1: Scope

- **Choice:** Fix only the capture check before M3 change 4. Keep the two real concurrent stacks and rollback evidence. Track the instant-query and webhook reply timing in one issue. Leave #111 and #112 out.
- **Rejected:** Add private timing controls across the pipeline, simulator and durable output relay in this change.
- **Reversal cost:** Low.
- **Important:** Yes. This changes which failure the demo shows.
- **Chosen by:** user. On 2026-12-13: "Only the failing check, the other two in an issue".

### S2: Normal runtime

- **Choice:** Do not change production evaluation deadlines, their clocks or their failure policy.
- **Rejected:** Change the regex time budget as part of this fix.
- **Reversal cost:** Medium.
- **Important:** Yes. A change to production evaluation alters which patches apply.
- **Chosen by:** user.
