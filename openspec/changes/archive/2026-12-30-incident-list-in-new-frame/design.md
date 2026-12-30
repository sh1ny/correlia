# Two live lists in the signed-in frame

## Triage

Baseline `3e7dbd70`. F means `correlia_flutter/lib`, S means `F/src`, W means `correlia_flutter/test`.

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Router, session, frame and both lists, F/main.dart:117-155,320-375,572-584. |
| T2 State | Yes | The route and list epoch outlive menu state, F/main.dart:122-142,342-366. |
| T3 Concurrency | Yes | Both readers start together. A late stamp can replace both, F/main.dart:329-355. |
| T4 Boundaries | No | Keep the existing paths, session and list calls, F/main.dart:87-114,309-328. |
| T5 Volume | No | Navigation has two active list links. Keep existing list bounds, S/alert_feed_controller.dart:31-39 and docs/console-feed.md:188-191. |
| T6 Risk | Yes | Sign out and account confirmation protect the person at the keyboard, F/main.dart:771-799 and openspec/specs/operator-console/spec.md:380-418. |

TIER: FULL

## Context

Round two requested the B1 text corrections below. On 2026-12-29 the owner approved the corrected plan and the build of part A once the three B1 passages pass a word-for-word check. This does not approve a merge. Parts B to F each need their own plan and approval.

"Correlia new incident list: approve the plan with today's rules in those five places, and build the first pull request?" "Yes, fix the plan and build"

The parser maps `/` to Alerts. Sign-in success opens Incidents. Public forms have their own route (F/main.dart:87-114,145-189). The horizontal bar chooses one phase, renders both totals and moves the account above the phone tabs (F/main.dart:395-444,505-583). Keep that phase and those data sources, not the bar. The incident headers already name the nine data columns (S/incident_widgets.dart:276-284). The incident minimum heights are 40, 56 and 128, with a 1440 single-line threshold and 1240 for facts (S/incident_widgets.dart:16-26). Enter and Space currently share a branch (S/incident_list_page.dart:534-550). Alerts filters only loaded rows and has a Source column above 1000 available pixels (S/alert_list_page.dart:60-76,197-217).

The existing system themes, tabular figures and bundled Atkinson faces cover most tokens. Small type currently uses 13/16, not the drawing's 13/18 (S/console_foundation.dart:12-49,70-90). The glyph painter scales with text (S/console_glyph.dart:23-45). No app delegates appear in F/main.dart:76-84. The lock already has `intl` 0.20.3 (pubspec.lock:565-572). No sign-in page redesign.

## Decisions

### D1: Add each destination with its page

- **Choice:** Show Watch with Incidents and Alerts. The roadmap adds each later heading with its first working entry. Use the confirmed email, installation role and Sign out. The coordinator chose Incidents for `/` to match sign-in and the brand. Map that path explicitly and keep `/alerts` and unknown-path handling separate.
- **Rejected:** Version A would show seven unavailable destinations. Do not query administration to invent a duty, name or team list.
- **Reversal cost:** low.
- **Important:** yes, affects the landing page and navigation.
- **Chosen by:** user for missing pages, "Leave them out until they work". The root path is a coordinator default for plan approval.

### D2: Keep the existing row interaction

- **Choice:** Enter, Space and click toggle the row. The number is plain text and the chevron belongs to the row button. Keep Escape, arrow keys, Home, End, selection, child controls, related links and all member pages. Change 4 brings Enter to the incident page.
- **Rejected:** A temporary open-only key would change twice. A four-alert preview would lose existing evidence.
- **Reversal cost:** low.
- **Important:** yes, visible behavior.
- **Chosen by:** user, "Opens and closes the row, as today".

### D3: Keep every fact when the rail takes space

- **Choice:** Measure the shell on the effective window. Measure rows, headers, skeletons, member columns and expanded facts on the space left for the list using the existing text scaling once. Apply B with Keep and the count correction below.
- **Rejected:** Drop hides Peak and Opened on a 1366 px laptop. The December grid also overflows at 1001 to 1093 px. Applying main's 1440 threshold after the rail would require a 1656 px window.
- **Reversal cost:** medium.
- **Important:** yes, replaces UI29's old thresholds.
- **Chosen by:** user, "Two lines, nothing hidden". The coordinator confirmed the 760 px switch, Alerts filter order and ended-row correction for plan approval.

### D4: Keep one session and one pair of pages

- **Choice:** Keep `MaterialApp.router`, the session-owned list pair and a stable `IndexedStack` subtree. Use a single Scaffold with a fixed navigation child when wide and its modal drawer when narrow. Use the same navigation content and Flutter focus traversal, semantics, keyboard actions and existing glyph painter. Close an open drawer on route, width, epoch or identity replacement. Keep focus on the chosen link or return it to the menu button, except when the session moves focus to the refusal or form. Keep hidden pages out of focus and semantics. Route changes do not restart either reader.
- **Rejected:** A separate Navigator per destination or a new router would duplicate the existing history and ownership rules. Stock unstyled NavigationRail does not match grouped text, counts and account. Use Flutter layout and buttons rather than a menu dependency.
- **Reversal cost:** low.
- **Important:** no, local implementation behind existing contracts.
- **Chosen by:** agent.

### D5: Generate English messages

- **Choice:** Use [Flutter localization](https://docs.flutter.dev/ui/internationalization). Add SDK `flutter_localizations` and direct `intl` compatible with the SDK to correlia_flutter/pubspec.yaml. Enable `flutter: generate: true`, use `lib/l10n/app_en.arb` and generated `AppLocalizations` from the source directory, with its delegates and supported locales on `MaterialApp.router`. Use English only. Put new and changed frame labels, semantics, counts and announcements there, with typed placeholders and ICU plurals. Pass server text as data. Existing unrelated forms and unchanged list prose do not need a rewrite. Run generation before analysis on clean checkouts and check deterministic output. Avoid `l10n.yaml` if defaults suffice.
- **Rejected:** Hard-coded new messages do not provide the requested setup. A manual map, third-party translation loader or runtime network service would duplicate Flutter's generator. The pinned Flutter 3.47.9 SDK package uses Flutter, path and intl ^0.20.3. The Dart team's [intl 0.20.3](https://pub.dev/packages/intl) shipped June 25, 2026, uses clock, meta and path and had no [listed advisories](https://pub.dev/api/packages/intl/advisories) at planning. Retain the BSD notices. Use both unmodified. Check generation and fallback on the pinned SDK before relying on them.
- **Reversal cost:** low.
- **Important:** no, standard SDK implementation of explicit English-only scope.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | First merge | Both lists and English frame | Nine parts | medium | yes | user |
| S2 | Scope | Leave later pages and issues out | Build them early | high | yes | user |
| D1 | Navigation | Watch only, Incidents first and at root | Grey entries, Alerts at root | low | yes | user for entries, coordinator for root |
| D2 | Enter | Keep toggle | Temporary open-only key | low | yes | user |
| D3 | Width | Keep all facts | Drop columns | medium | yes | user for Keep, coordinator for corrections |
| D4 | Ownership | Existing router and list pair | Parallel navigators | low | no | agent |
| D5 | English | SDK generator | Runtime loader | low | no | agent |

## Assumptions

- **A1:** Flutter may measure the same fonts differently from Chromium. Groups 2 to 4 must check the actual boundaries, long cells and 200% text before accepting D3. Stop for a corrected reference rather than dropping a fact.

## Carried constraints

- **C1:** A destination becomes actionable only with its page. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Navigate in the signed-in frame
- **C2:** A closed incident can still have firing members. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Navigate in the signed-in frame
- **C3:** The incident row follows available list width. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Keep the approved layout accessible at every width

## Binding references and evidence

Use `/mnt/f/Dev/study/correlia-incident-frame/` version B with Keep for part A. Follow `notes.md`, `overview.png`, `index.html`, `console.html` and the matching `shots/` files. Exclude version A and Drop. The coordinator's ended-row correction below takes precedence over the first pictures. The December 17 and 18 foundation at `/mnt/f/Dev/study/correlia-overall-design/final` against `7ee53b5c` governs unchanged details. Layout, dimensions, spacing, colors, weights, type, icons, controls and wording bind the build. Only font rasterization and individually approved differences are exempt. Do not copy mockup code or ship mock controls, hash routes or simulated data. `alert-*` shows history. `sessions-*` and `list-filtered-*` also belong to later changes.

Use the December palettes and tabular Next and Mono, 15/20 body, 13/18 small, 22/28 title, 16 px symbols, 2 px focus, 24/16 px edge and 32/44 px controls. Above 900 px use a 216 px rail with 8 px padding, 48 px brand, 34 px links and 10 px gaps. Place connection beside the title. Through 900 use a 48 px bar with menu, brand and connection. The menu takes 75%, with 8 px top space and 44 px links. Use a warning triangle for Offline, Error, Delayed and No access, a dot otherwise. Keep real status messages and retry times, the filled Show changes button on its tinted line for Incidents only, and Try now on failure, not on the status line.

Name the navigation Main. Mark the current page. Speak counts with their units and wait for each first read separately. Retain the last count offline, never after refusal. Put the full email above Viewer, Operator or Admin and Sign out. Allow breaks before @, + and dots, and scroll the rail on short screens. Preserve the signed-in accessible name. Checking, failed identity check and signing out show only the brand in the rail. Refusal keeps both entries without counts or account and moves focus to the heading. Keep public forms separate. Use heading level one for the page and two for blank states. Keep column labels out of duplicate speech, name row buttons with all facts and announce changed warnings and status under UI31.

At normal scale the one-line row starts at 1184 list pixels, a 1400 px window with rail. Use the drawn ten cells in order, chevron, severity now, peak, status, number, rule and values, owner, alerts, opened and last change. Use 22 by 12 severity marks and 96 px for Last change instead of 90. Keep the 84 px status short. Put Reopened, Split off, Into 1023 or By hand beside the rule only when `incidentStatus` gives that fact. A concealed merge stays Closed. Retain New, removed actors, machine names and namespace distinctions. Use main's full status for speech and narrower rows. At normal scale an owner email stays on one line and ends with an ellipsis when it does not fit, in the 138 px cell and on phones (AE8). The full address is on hover, in the details and in the accessible name. Wrap 9,640 of 10,000 firing after “of” in the 104 px cell. Let height grow with wrapping and labels. Keep scroll estimates and anchors in step with actual heights.

Use two lines below 1184 list pixels, compact columns through 1100, number under status and owner under alerts through 1000. Below 760 use the phone row with peak after severity, including None. Main switches below 700. The new switch fits host-down-cascade. This means phone rows in windows through 759 and again at 901 to 975 beside the rail. At 760 to 900 and 976 to 1399 use two lines. Keep two-column facts from 1184 instead of 1240 and full member columns above 1000. Retain the full grouping sentence, lifecycle, related facts, member table, threshold lines, omitted counts and frozen details. No actions, What failed first or Open incident.

Main always gives the current firing count and Not acknowledged (S/incident_widgets.dart:458-479). Manual close retains active members under incident-lifecycle D6. Use current `row.firing`, not `firingAtClose`. Show “2 of 6 firing” whenever two are firing, even after closure. Only an ended row at zero uses “6 alerts” or “1 alert”. Speech always gives the full count. Show Not acknowledged on all unowned rows, muted when ended. This coordinator correction replaces Nobody and the missing firing counts in the first drawing.

Alerts keeps the firing list, selection, loaded-match wording, source IDs, age, last observation and generator links. Move the existing 380 px filter above status after a successful read (S/alert_list_page.dart:108-151). Use full available width on phones. Give Open source 112 px on wide screens and its named symbol in the compact table through 1000 list pixels, a 1216 px window with rail. Follow the phone picture for the labelled link. No history, cleared rows or new selectors.

The pictures disagree with scenarios that stay in force. The scenarios win, and the owner accepts these differences with the plan. When no member is firing, draw the outlined bars up to the peak beside None (UI9). Use regular weight for the rule ID of an ended row (UI9). Show New before the last-change time, not as a tag beside the rule (UI7). Shorten a long owner email on phones as on desktop (AE8). Show the Alerts filter only after the first successful read, not disabled while loading (UI2).

The coordinator decided these details. In windows of 901 to 915 px, the list is 685 to 699 px wide. Use the phone layout for alerts in an expanded row and a 16 px edge. While Alerts loads, show the drawn skeleton rows and table header without the filter. Mute the status icon and word on ended rows as drawn. If a scenario still in force says otherwise, it wins.

Compare every applicable B/Keep state in `index.html` in both themes at 1440 and 390, menu on narrow screens only. Include merged and long rows, expanded ended via HTML, 10,000 members, independent first counts, no rules, empty, loading, first and later connection loss, delayed, partial, errors, retries, held and frozen rows, pending members, refusal, account changes, lost sign-out reply and offline menu. Add boundary widths, focus, short height, 254-character email and 200% text. Obtain missing references for removed owners, Also in and namespace labels. Use matching data, drawing left and build right. Keep pictures outside the repository. Commit the linked comparison record with dimensions, hashes and disposition before the owner walk or PR.

### Part A SHA-256

Revision 2 of `/mnt/f/Dev/study/correlia-incident-frame/` includes 45 states and 354 pictures, including comparison variants. Verify the files below from that directory and the picture manifest from `shots/`. The HTML alone does not identify this revision.

Use `incidents-closed` for 1027, Warning with peak Critical and two of six firing. Keep normal ink for firing counts and muted totals at zero on ended rows. Keep main's expanded sentences for resolved, merged and manually closed incidents (S/incident_words.dart:94-139). The expanded history reports the actor, time and verified count at close, even after the current count falls. Never copy the example's fixed Alerts total or infer history from live counts.

```text
6ec6d286e534e2e474d7b80e877007f785c1031c160ad074cf3f33f6c5a6f0b9  index.html
bb593277a02fac6b5b9182138dec4c28c3c8effb9d2e32fe507067ac0d6d2ada  console.html
b58fdfde50fbab4b64f710ef50a8ca71700d8ab8cb56a4469c349fbea1a5f4a3  overview.html
8ac5cd3098abe59feb47382245871470871c9910886648c3bdd30082cac87b5a  overview.png
f32460882eaecf7ca5657ba77e5ba9a3792a8dacb097d5f0efcbdaec1e8a0b9b  shots.sha256
fd3b2644fc30d967a912637e3a3751c870eb0c83e839a87f40943e3fe16b3565  assets/approved.css
ff54ce5eb0407bdf91431a5a83c8197c37dd543ed0471b2575f889bf1036833f  assets/console.js
aeb0ae661b04307ccffb064ecfaccdf8bd7db5695f64cf810c3bb2d3fb57ca49  assets/data.js
05327050630a640eb824c8fcb7de8b2e605600d8863e4f531ca7c348239916c6  assets/fonts/OFL-AtkinsonHyperlegibleMono.txt
474a034e99845062f661855caaa505880d0e9009deddc2727a92795eab374955  assets/fonts/OFL-AtkinsonHyperlegibleNext.txt
2706b1ee4f452e744ea91f7e4908cbde9c5d35521bf5ffffc71a382a2de89613  assets/fonts/atkinson-hyperlegible-mono-latin-wght-normal.woff2
7dae0c6c66af1aec82e096186aeb1f0e6fa36ab8061ed65422f2b7daf4dd93f3  assets/fonts/atkinson-hyperlegible-next-latin-ext-wght-normal.woff2
18b2a1a39a2fa298b0ba5390aca68462669826c90925656f1c1f6796e0e1bbaf  assets/fonts/atkinson-hyperlegible-next-latin-wght-normal.woff2
51696c4aa97181dfe600fa5b110d5d72251aa7cdbbec82de9f5c47a537dae7f2  assets/frame.css
0668b33fc45d8afb926daeabeddff8f27da96da2e077bd1d9c84528a56ee677c  assets/marks.js
```

### December SHA-256

```text
cf34e5e66cc6fb77060033376ddd0953859ade68a7f2eaa4cbf7f04e6639c09d  design.md
8786acd8e472e535fdfef4933de228e59629f20d13a91f6d6555f5bd8afcc8e7  console.html
73e2e3e8e6d7af40dc034e362a24c18c1ec23144f15b7cbe48f1b30926b407b7  foundation.html
f1b120e06ec36b760f8b1b17d784394a72c039b5fc645bd22ea076d07b96b2c5  map.html
0775d8457df34dd9cee461d269ae4bd4689f0acbb27842d60da0f2ec55c1d33e  assets/a.js
fd3b2644fc30d967a912637e3a3751c870eb0c83e839a87f40943e3fe16b3565  assets/app.css
28758ddf29353bd6d755b3c72a4aa2a7b34267ee75fbfa5805d71b0458ebb561  assets/core.js
981590a1f239bd2b1d4315009ee015077727bc994490813b9aeed579f63aae53  assets/data.js
86bce14403326231b8c3371711a4a08c5be64393e1f8367e73f7b4d764d6f68f  assets/doc.css
02bff13ad20b933487b4c63209504ad12522c512febc597cea24b7860460afc3  assets/doc.js
2e05fa0e53023729005337c57e3b347b5cd2b09c1d905213c7c9efc9f3a43900  assets/new.js
243159de603875dc49e50039b9a2da89772953045118a5d905de786df80ba2d9  assets/rec.js
2706b1ee4f452e744ea91f7e4908cbde9c5d35521bf5ffffc71a382a2de89613  assets/fonts/atkinson-hyperlegible-mono-latin-wght-normal.woff2
7dae0c6c66af1aec82e096186aeb1f0e6fa36ab8061ed65422f2b7daf4dd93f3  assets/fonts/atkinson-hyperlegible-next-latin-ext-wght-normal.woff2
18b2a1a39a2fa298b0ba5390aca68462669826c90925656f1c1f6796e0e1bbaf  assets/fonts/atkinson-hyperlegible-next-latin-wght-normal.woff2
ebc71f6148e93a74dcf330fcfd13795d73f0c5a951e7269efb6b1996dbf5727e  shots/alert-dark-390.png
b83b4fa1a6ec8f8a08ebab9652537709ec2bf6193354b66a0b7980fbc29b8a36  shots/alert-dark.png
3772af8503d6a3219175e53e088e8010b10b496de2b876905bcba57b73de071c  shots/alert-light-390.png
995df37ebbfe20520117ff380c020b8960fd88adb7b6f336fd5143c949638f66  shots/alert-light.png
4658bccc510153ae9c4c5a699abc13daae9772e956263f48f0b4862d0ba4b042  shots/list-dark-390.png
c1d1f3bd0bca4e2222d8c5667571fc9ef1f0d115cdd9019ee651eaffd4cf78da  shots/list-dark.png
d67a9e2e93bc18b28cbf1fed6828bbbe2ecc2ece7095e65cfbc97937dbec6fda  shots/list-end-of-open-dark-390.png
1650909d2ed82cb833b1519a249d7a1b2e07323002017166e45bc4706840dd4f  shots/list-end-of-open-dark.png
cd86e72eb2c78ce18d19c790b307642f671769c87b30c615eb297b9bad440ffd  shots/list-end-of-open-light-390.png
71f353bab802518ea16488788a597e0b97dbbe1ee83467446ac80ea38dbf27e7  shots/list-end-of-open-light.png
6a33116fad74d9172fe11aa69f89d969ba5f15ca71e5779dbcce9e6e86d538bd  shots/list-filtered-dark-390.png
e540ec8eb25d7e55a218f5e6b739102f8d1799455a68cd1a683a9cad671d7ffd  shots/list-filtered-dark.png
2fb78b8d0b4a791e8bdb8970cdf8d3d72ea1178e0eee6a85dae21f958d69f7fb  shots/list-filtered-light-390.png
4531eb5430f20ad823bfdb6a41397df9ebab4f46dabea1a090ab62403dfdb5c3  shots/list-filtered-light.png
154092bbbf8ddd6db0e90765e3334e1bb767f910aedce24b1afe83436a342473  shots/list-light-390.png
a80d56429fe9e0d6f4a07d308fbd1b3336528694753e7c667515afa90a32a575  shots/list-light.png
59fd4b1975b1a310e1c945b1f64bc92dfe58e98c9d420b468839eaf2569c3ed2  shots/sessions-dark-390.png
1b139be5b86a97d90ddbf889addbaba6c5d96eebbfc873562c0fa08a22731737  shots/sessions-dark.png
8b10e4536c4c6f8bd62c1c543299ad86d2c9987925055f0bdb9afb7c71a45961  shots/sessions-light-390.png
f00a1e2dbefd47fda6f88f20b2ea36ffef0ecc6793c5a4883323bb3c1ede7eba  shots/sessions-light.png
```

## Diagrams (FULL)

T1. The frame does not own list data.

```mermaid
flowchart LR
  Router --> Session
  Session --> Pair
  Pair --> Alerts
  Pair --> Incidents
  Pair --> Frame
  Frame --> Navigation
  Frame --> IndexedStack
```

T2. Only a narrow confirmed view can hold an open menu.

```mermaid
stateDiagram-v2
  [*] --> Outside
  Outside --> Closed: confirmed
  Closed --> Menu: narrow and requested
  Menu --> Closed: dismiss, select, resize or reset
  Menu --> Outside: session ends
  Closed --> Outside: session ends
```

T3. The first changed stamp wins.

```mermaid
sequenceDiagram
  participant A as Alerts
  participant P as List pair
  participant I as Incidents
  participant S as Session
  A->>P: New stamp
  P->>S: Replace current epoch
  S->>P: Dispose both and close menu
  I-->>P: Late reply ignored
  S->>P: Fresh pair on current route
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Path | Console router | History entry | Selection or browser navigation | Browser route |
| Confirmed person | Console session | Confirmed session | Recheck, refusal, sign-out | Server |
| Windows and positions | Existing controllers and list states respectively | List epoch | Replacement, not resize | Server reads and local anchors |
| Menu and focus | Frame | Current narrow route | Dismiss, resize, replacement | Local widget tree |
| English labels | Generated delegate | Locale | App rebuild | English ARB |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Initial session | No confirmed frame | Existing sign-in or retry | Read only | Reader |
| List | Its count unknown until first read, stale age after disconnection | Existing retries, stamp check before Live | Reads only | Active page and accessible status |
| Menu | Width or route changes while open | Dismiss once, restore valid focus | Yes | Keyboard and screen reader users |
| Sign out | Reply lost after local clear | Existing warning, explicit reload checks cookie | No automatic retry | Reader |
| Generation | Missing delegate | Fail build, regenerate from ARB | Yes | Builder |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Navigation | Two working destinations, one menu, one account | Scroll to account | None | No team or people list |
| Lists | Two existing 500-row windows plus existing held details | Keep lazy builders and omission messages | Existing controller deadlines | No new polls, sockets or copies |
| Labels | One bundled locale | English fallback | No fetch | Independent of row count |

## Flow & State Gaps (FULL)

Keep the same state keys when the rail appears. A modal overlay cannot retain the previous person after removal. Suppress stale focus callbacks after disposal. Opening the menu adds no history entry. Back changes the page and closes the menu. Escape and the outside button named Close navigation restore button focus. Selection closes the menu before pushing one route. Keep sign-out single-flight. Never infer success from dismissing the menu. Reload restores the route, not menu state. Preserve the shared stamp reset and offline recheck (F/main.dart:335-365, openspec/specs/operator-console/spec.md:538-560). No persisted navigation, alternate access decision or new API.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Shared navigation in SDK layout and drawer | Yes | Independent copies drift on counts and sign-out | Approved different menu |
| Generated English delegate | Yes | Framework fallback and plural rules | Scope change |
| Extra stream, session directory, new route or polling | No | Existing server answers everything shown | A later page and access contract |
| New fonts, icon library or theme setting | No | Existing assets, painter and system themes | Approved differing mark or palette |

## Risks / Trade-offs

- A premature heading implies a working destination. Add it with its first page.
- The grid can exceed the remaining width. Check every transition and enlarged text, not just snapshots at the ends.
- A drawer can leave stale semantics after sign-out. Test loss during navigation with controlled late completions.
- The coordinator's reviewer should ask what can be deleted. Block only a concrete scope violation, harm to a listed reader in today's installation or a regression on main. Report other notes once. No new machinery without an owner decision. Round two checks fixes and affected areas only.

## ADRs

- **In force, constraining this change:** 0003, 0046, 0048, 0055, 0057, 0058, 0059 and 0060. No permission, assignment, feed or sign-in rule changes.
- **To record during apply:** none. The temporary page boundary and presentation rules belong in operator-console.
