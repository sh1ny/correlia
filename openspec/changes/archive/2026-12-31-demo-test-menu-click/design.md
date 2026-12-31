# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | no | One private helper in `_Chrome` |
| T2 State | no | No stored position or new state |
| T3 Concurrency | no | One awaited observation at a time through the existing poll loop, no new timer, worker or retry (T:523-529) |
| T4 Boundaries | no | Same DOM and DevTools calls (T:906-930) |
| T5 Volume | no | One button rectangle per poll |
| T6 Risk | no | No change to credentials or diagnostics redaction (T:856-862,932-935) |

TIER: LIGHT

## Context

T = `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart`. M = `correlia_flutter/lib/main.dart`. See [proposal](proposal.md).

`click` measures once before dispatch (T:887-898,901-921). Both the close strip after sign-in and the Alerts link move with the drawer (T:859-862,359-360; M:645-666,718-727). Seeing the account name proves identity, not position. The opener stays in the page header (M:942-976). The form switches children without a page transition (`correlia_flutter/lib/src/sign_in_pages.dart:196-208,228-238,260-278`; M:278-286). The accessibility control uses DOM click, not coordinates (T:823-833). No other click needs this wait.

## Decisions

### D1: Wait for the close strip at both openings

- **Choice:** `_Chrome.openMenu` clicks "Open navigation" once, then uses `_watch.until` and `_evaluate` to find the same named button as `_find` for "Close navigation". Return false for a missing or empty box. Require `Math.round(box.right) === window.innerWidth` in CSS pixels. Keep the existing identity check and clicks. Use `_evaluate`, not `send`, so the guard reports `Waiting for: the navigation menu to open fully` (T:506-520,729-734,924-930).
- **Rejected:** Two equal samples can come from one stalled frame. A second click hides a miss. Neither proves arrival, as PR 184 noted in `openspec/changes/archive/2026-12-27-fix-stuck-browser-test/design.md:44`.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user for the edge wait. The agent chose the rounding and diagnostic text.

At 800 pixels the menu takes 75% and the strip fills the rest (T:656-658; M:477-478,597-615,646-663). Flutter omits the closed drawer. Its right edge advances from the left to the full window width, so it cannot start at the target (SDK pinned at `mise.toml:12`, `package:flutter/src/material/drawer.dart:637-645,663-683,721-728`). Rounding accepts fractional coordinates at the end. At most half a pixel of travel remains, well inside the strip's 100-pixel margin around its centre. The existing 25-minute guard runs from test setup, not from each step (T:345-347,487-496).

**Build proof.** In a throwaway headless run, hold the measured click for 120 ms before dispatch (T:888-890). Compare a fixed batch of fresh openings with and without D1. Record the strip edge and aim at measurement, then check the actual outcome. Require an early aim outside the final strip and a missed close in the control. If none occurs, the comparison is inconclusive. With D1 every close must aim near x = 700, reopen successfully and reach Alerts on the viewer path. A single green run cannot show this. Remove the delay and tracing. A fake rectangle would not exercise Flutter's motion.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Both openings in the test | Console change | low | no | user |
| D1 | Readiness | Rounded strip edge | Stable samples or retries | low | no | user for edge, agent for details |

## Assumptions

- **A1:** The CI miss had the reported cause. The log lacks coordinates. No task depends on that attribution. The build checks the moving target directly.

## Carried constraints

- **C1:** A visible menu label can still move. Wait for the full-width drawer's trailing edge before measuring either target. Kind: invariant. Destination: doc comment: `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart` `_Chrome.openMenu`
