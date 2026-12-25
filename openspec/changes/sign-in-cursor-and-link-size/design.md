# Design

## Triage

TIER: FULL

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | No | Two existing views, no new component. |
| T2 State | No | No persistent change or new step. Keys live with the form. |
| T3 Concurrency | Yes | Browser blur, error frames and replies can arrive in either order. |
| T4 Boundaries | No | No protocol, schema or public interface change. |
| T5 Volume | No | Three inputs, same inline spans. |
| T6 Risk | Yes | Sign-in UI. Keep every admission check and refusal unchanged. |

## Context

Paths below are relative to `correlia_flutter/lib/src`. The planner's measurements and the reviewer's trials are in `Mastermind/projects/correlia-sign-in-cursor-measurements-2.md` and `Mastermind/projects/correlia-sign-in-cursor-review-1.md` outside this repo.

### Two ways to lose typing

- Local checks call `_fail` and request focus after the frame (`sign_in_pages.dart:106-116,125-133,155-157`). Flutter 3.47.9 web semantics deactivates the editor on blur. Its queued `safeBlur` moves focus to the view **if the same input is active again**. Source-mapped mouse traces showed that transfer 8.7 and 18.2 ms after recovery. Enter can close the editor too. See cached engine `semantics/text_field.dart:90-113,303-324`, `view_embedder/flutter_view_manager.dart:127-131,171-184` and framework `widgets/editable_text.dart:3914-3987`.
- `_requestCode` clears focus before waiting. `_enterCode` does not. Disabling the submit button can focus Code while it is read-only. On refusal it can remain read-only in the browser (`sign_in_pages.dart:134-149,155-173,609-624`, engine `text_editing/text_editing.dart:1435-1445,2215-2220`).

On `8f8eba97`, Chromium passed 321 of 480 attempts, Firefox 458 and WebKit 470. Both routes and both steps failed. Local rejections lost focus 115 times. Refused codes left Code read-only 76 times.

- The planner replaced inputs only on local rejection and cleared focus before both calls. That version passed 1,440 of 1,440 attempts, 12 per cell.
- **Build the reviewer's version (D1).** It replaces inputs on every field rejection and clears focus before both calls. It passed 264 of 264 attempts (92 Chromium, 96 Firefox, 76 WebKit), covering all first-admin rejections and a subset on plain sign-in. All 60 existing sign-in widget tests passed.

### Where text grows twice

`WidgetSpan` scales layout, painting and hit testing. Its child `Text` also uses the media scale (Flutter `widgets/widget_span.dart:96-124,417-455`). At 130%, 15 became 25.35 instead of 19.5. At 200%, 60 instead of 30.

- `incident_widgets.dart:1452-1490,1575-1633,1675-1708`: Status (merge destination, split origin, age successor) and Related (merge, split, cap, closed, resolved and manual links, both directions).
- `incident_widgets.dart:1865-1889,1996-2035`: To, Moved to and single or multiple Also in, including mixed listed and unlisted references.
- `incident_widgets.dart:881-909`: opening grouping source suffix with tooltip and every full ID segment, including the final period. Plain namespaces, unlisted text and the Open source icon (`:1890-1907`) do not use this pattern. The only other console use, `sign_in_pages.dart:477-482`, already suppresses the second scale.

### Approved link size and tap areas

UI12 says that an incident link in Status or Related is "underlined at the sentence's size and weight" (`openspec/specs/operator-console/spec.md:166`). This change applies the same rule to the To, Moved to and Also in lines. Pass the line's optional font size through to the link. At 100% only Moved to below 700 px and To at 700–1000 px change, 15 → 14. Above 1000 neither changes. Breakpoints use effective width (`incident_list_page.dart:666`, `console_foundation.dart:214-215`, `incident_widgets.dart:1865-1889`).

**Important: yes. Chosen by: user, item 657 on 2026-12-25.** UI29 requires phone targets of at least 44 pixels (`openspec/specs/operator-console/spec.md:294`). These links already fall short on main at normal size. Correcting enlarged text makes the targets smaller and puts some previously larger targets below 44. The owner accepted the smaller tap areas without padding and will judge the pictures before the PR. Leave UI29 unchanged.

The approved look and wording bind the build except for individually accepted differences. Compare incidents with `8f8eba97` and `/mnt/f/Dev/study/correlia-actor-emails/states/removed.html` (drawn against `d9494bfc`). The 820 px enlarged Related screenshot shows the bug, not the target. The unchanged sign-in pages keep the approved 2026-12-22 `console.html` forms, hashes and corrections in `openspec/changes/archive/2026-12-24-signed-in-console-access/tasks.md:131-137`.

### Picture and target checklist

Shipped font, light theme, main → one-rule trial, logical pixels. Each pair of heights is **130% / 200%**. Full-line tap widths stayed 358 at 390 and 788 at 820 enlarged for single links. Multiple links always have separate targets (`incident_widgets.dart:1663-1673,1996-2035`). Shorter paragraphs move later content up.

| Paragraph | 390 | 820 | 1440 | Individual box at 130% |
|---|---|---|---|---|
| Grouping ID | 146→130 / 520→280 | 60→52 / 240→120 | 34→26 / 120→80 | Short ID hover area 125.4×33.8 → 96.4×26. The pop-up stays enlarged. Full ID segments have no tooltip. |
| Status | 86→78 / 280→160 | 34→26 / 120→80 | 34→26 / 120→80 | 160.1×33.8 → 123.1×26 |
| Related | 60→52 / 240→120 | 34→26 / 120→40 | 34→26 / 80→40 | 163.6×33.8 → 125.9×26 |
| Moved to or To | 34→25 / 117→38 | 34→25 / 80→38 | 60→52 / 154→75 | Compact 64.1×33.8 → 46×24.7. Wide as below. |
| Also in, one | 34→26 / 80→40 | 34→26 / 80→40 | 34→26 / 80→40 | 64.1×33.8 → 49.3×26 |
| Also in, two | 34→26 / 160→40 | 34→26 / 80→40 | 34→26 / 80→40 | Same per link. At 390 and 200%, two lines become one. |

At 200% Status and Related stop wrapping inside the link at 390 (both 358×160 → 189.4×40 and 193.6×40 respectively). Elsewhere their old boxes were 378.8×80 and 387.2×80. Compact departures shrink from 151.7×80 to 70.8×38, Also in to 75.8×40.

**100% exception:** compact departure box 37.9×20 → 35.4×19. Moved to line 20 → 19 at 390, To 39 → 38 at 700, 820 and 1000, unchanged at 1001. **Old finding, outside scope:** at 390 on main Status is 358×40, Related, Moved to and single Also in are each 358×20, and separate Also in links are 37.9×20 each. All already fall below 44. Show further reductions and newly sub-44 targets explicitly.

## Decisions

### D1: Replace the rejected field

- **Choice:** In `_fail`, give the named `_SignInField` a fresh `UniqueKey`, stored by field, for local and server rejections alike. Keep the existing controllers, nodes and post-frame request. Unfocus before the valid code RPC as for the address. Comment: “A rejection can refocus the same input before its queued blur runs, so replace that input. Before a server call, clear focus so disabling the button cannot focus a read-only field.”
- **Rejected:** Distinguishing local from server errors adds four call-site changes and leaves fast replies dependent on blur order. Moving unfocus before validation still lost 12/12 mouse attempts for both plain email and setup code. A fresh key alone failed 4/4 refused codes by mouse in Chromium. No delay, retry or engine patch.
- **Reversal cost:** low.
- **Important:** no, local implementation of required recovery.
- **Chosen by:** agent.

### D2: Let Flutter scale each span once

- **Choice:** Use `MediaQuery.withNoTextScaling` inside `_incidentLinkSpan`, as in `_LinkNote`, and directly around each source ID `Text` in the grouping explanation. Keep the `Tooltip` outside that wrapper, because its pop-up is drawn outside the sentence and must still follow the reader's text size. Keep baseline alignment, labels, link handlers and ID breakpoints. The enclosing paragraph still scales.
- **Rejected:** Dividing font sizes by a scale factor duplicates Flutter's work and assumes linear scaling.
- **Reversal cost:** low.
- **Important:** no, existing Flutter API.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Both forms and both inline builders | Two reported examples only | low | yes | user |
| D1 | Recovery | Replace the rejected input, unfocus before RPC | Early unfocus alone | low | no | agent |
| D2 | Scaling | Outer span only | Manual division | low | no | agent |

## Assumptions

None needed. The probes did not test a saved autofill profile or spoken output.

No real phone was tried. After a rejection the field has focus, but a phone browser may close its on-screen keyboard until the reader taps the field.

## Carried constraints

- **C1:** A rejected field must take the next key after settling. Kind: invariant. Destination: `spec: specs/operator-console/spec.md → Requirement: Correct a rejected sign-in field without clicking`.
- **C2:** Inline text follows its sentence. Kind: invariant. Destination: `spec: specs/operator-console/spec.md → Requirement: Inline incident references follow the sentence`.

## Diagrams (FULL)

```mermaid
sequenceDiagram
  participant F as Form
  participant B as Browser
  alt Local error
    F->>B: Replace rejected input and focus after frame
    B->>B: Pending blur can only match the old input
  else Server refusal
    F->>B: Clear focus before busy state
    F->>B: Restore editability, replace the input, then focus after frame
  end
```

## State & Ownership (FULL)

| State | Owner and authority | Lifetime and invalidation |
|---|---|---|
| Values, selections, focus nodes, keys, error | Form state (`sign_in_pages.dart:69-96,112-123,310-336`) | Each local or server rejection replaces the named field's key. Next error replaces the previous one. Dispose with form. |
| Inline size | Enclosing text style and media scaler | Recompute on rebuild, no stored size. |

## Failure & Visibility (FULL)

| Failure | Recovery and visibility | Retry |
|---|---|---|
| Local or server rejection | Reader sees the existing error on the editable field. | Reader corrects it, no automatic submission. |
| Lost reply or disposed form | Keep the existing unconfirmed path and mounted checks (`sign_in_pages.dart:139-173`). | No automatic retry. |

## Resource Bounds (FULL)

Three keys at most. Each rejection replaces one, never appends history. One existing focus request per transition. At 10× or 100× submissions the busy guard still rejects overlaps. No new queue, timeout, transfer or cache.

## Flow & State Gaps (FULL)

Repeated errors get distinct inputs even for identical messages. Correcting a token can expose an address error next. All 144 follow-up sequences in the planner's local-error trial preserved values, caret or selected range, and put the correct `aria-description` on each replacement. A reload starts with a new form. Immediate and held replies use the same path.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Reason | Reconsider when |
|---|---|---|---|
| Fresh key on every field rejection and pre-call unfocus | Yes, D1 | Stale blur and read-only input are different failures. | A pinned Flutter version passes the browser cases without them. |
| Custom editor or scaler | No | Flutter supplies both. | The measured behavior no longer holds. |

## Risks / Trade-offs

Replacing an input drops native undo history and can close an autofill popup, now also on server refusal. The controllers retain text and selection. Labels, error hints and autofill configuration rebuild (`sign_in_pages.dart:211-229,252-260,319-334,607-643`). Email kept `autocomplete=email`. Token stayed off. Code reported `off` even on main despite its one-time-code hint. Leave that separate finding alone. No change to authentication, messages or retry policy.

## ADRs

- In force: 0003, 0046, 0048 and 0050. No new or superseding ADR.
