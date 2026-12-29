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

See proposal.md for scope. The coordinator runs the independent design review, at most twice. No review or approval is claimed here. The task map is a draft for that review, not permission to apply. Before build, record the owner's split, corrected drawings, accepted differences and build decision. Do not waive the review gate.

The parser maps `/` to Alerts. Sign-in success opens Incidents. Public forms have their own route (F/main.dart:87-114,145-189). The horizontal bar chooses one phase, renders both totals and moves the account above the phone tabs (F/main.dart:395-444,505-583). Keep that phase and those data sources, not the bar. The incident headers already name the nine data columns (S/incident_widgets.dart:276-284). The incident minimum heights are 40, 56 and 128, with a 1440 single-line threshold and 1240 for facts (S/incident_widgets.dart:16-26). Enter and Space currently share a branch (S/incident_list_page.dart:534-550). Alerts filters only loaded rows and has a Source column above 1000 available pixels (S/alert_list_page.dart:60-76,197-217).

The existing system themes, tabular figures and bundled Atkinson faces cover most tokens. Small type currently uses 13/16, not the drawing's 13/18 (S/console_foundation.dart:12-49,70-90). The glyph painter scales with text (S/console_glyph.dart:23-45). No app delegates appear in F/main.dart:76-84. The lock already has `intl` 0.20.3 (pubspec.lock:565-572). No sign-in page redesign.

## Decisions

### D1: Keep navigation honest

- **Choice:** Proposed for approval: preserve the drawn order, symbols and labels. Until the destinations exist, present Sources, Enrichment, Grouping rules, System, Plugins, People and access and Your sessions as unavailable text with a reason. No warning badges, anchors, hover affordance or keyboard actions there. Keep Sign out working. Put the confirmed email and installation role in the account area. No invented name, team list or duty status. Keep `/` on Alerts. The brand opens Incidents as in the mockup.
- **Rejected:** Empty links imply a working screen. Hiding every future destination also removes two required groups. Calling administration methods to fill the footer would violate access rules.
- **Reversal cost:** low.
- **Important:** yes, user-visible departures from the drawing.
- **Chosen by:** pending owner decision, not a decision from the December mockup.

### D2: Open existing details until change 4

- **Choice:** Proposed for approval: Enter and number activation open, never toggle. Keep focus on the row and its announced state. Space and row activation toggle, Escape closes. Preserve complete membership, verified explanations and related links. No invented four earliest failures, previous-match inference, unavailable actions or page link. Keep email, machine names, removed-person wording, split and namespace distinctions and all hidden-peer protections. Change 4 can move full details and Enter together.
- **Rejected:** A second read-only page duplicates change 4. A four-alert preview alone loses evidence people can read now. A disabled primary key would do nothing.
- **Reversal cost:** low.
- **Important:** yes, temporary visible behavior.
- **Chosen by:** pending owner decision.

### D3: Fit the actual drawing

- **Choice:** Follow the approved drawing and any owner corrections. Measure the viewport after text scaling for the shell and incident summary. Use remaining body width for Alerts, member columns and expanded facts. Preserve full facts in expansion and accessible text. Do not let the 216 px column silently turn a 1440 px desktop into a folded list. Seek a corrected drawing for tight intermediate widths before coding.
- **Rejected:** Applying the old 1440 breakpoint to the body would require a 1656 px window. Squashing labels or reducing text conflicts with UI29.
- **Reversal cost:** medium.
- **Important:** yes, replaces the old UI29 folds.
- **Chosen by:** user for binding fidelity in the brief, pending owner approval for intermediate widths and differences.

### D4: Keep one session and one pair of pages

- **Choice:** Keep `MaterialApp.router`, the session-owned list pair and a stable `IndexedStack` subtree. Use a single Scaffold with a fixed navigation child when wide and its modal drawer when narrow. Use the same navigation content and Flutter focus traversal, semantics, keyboard actions and existing glyph painter. Close an open drawer on route, width, epoch or identity replacement. Keep focus on the chosen link or return it to the menu button, except when the session moves focus to the refusal or form. Keep hidden pages out of focus and semantics. Route changes do not restart either reader.
- **Rejected:** A separate Navigator per destination or a new router would duplicate the existing history and ownership rules. Stock unstyled NavigationRail does not match grouped text, counts and account. Use Flutter layout and buttons rather than a menu dependency.
- **Reversal cost:** low.
- **Important:** no, local implementation behind existing contracts.
- **Chosen by:** agent.

### D5: Generate English messages

- **Choice:** Use [Flutter localization](https://docs.flutter.dev/ui/internationalization). Add SDK `flutter_localizations` and direct `intl` compatible with the SDK to correlia_flutter/pubspec.yaml. Enable `flutter: generate: true`, use `lib/l10n/app_en.arb` and generated `AppLocalizations` from the source directory, with its delegates and supported locales on `MaterialApp.router`. Use English only. Put new and changed frame labels, semantics, counts, unavailable reasons and announcements there, with typed placeholders and ICU plurals. Pass server text as data. Existing unrelated forms and unchanged list prose do not need a rewrite. Run generation before analysis on clean checkouts and check deterministic output. Avoid `l10n.yaml` if defaults suffice.
- **Rejected:** Hard-coded new messages do not provide the requested setup. A manual map, third-party translation loader or runtime network service would duplicate Flutter's generator. The pinned Flutter 3.47.9 SDK package uses Flutter, path and intl ^0.20.3. The Dart team's [intl 0.20.3](https://pub.dev/packages/intl) shipped June 25, 2026, uses clock, meta and path and had no [listed advisories](https://pub.dev/api/packages/intl/advisories) at planning. Retain the BSD notices. Use both unmodified. Check generation and fallback on the pinned SDK before relying on them.
- **Reversal cost:** low.
- **Important:** no, standard SDK implementation of explicit English-only scope.
- **Chosen by:** agent.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | First merge | Both lists and English frame | All query work too | medium | yes | pending owner |
| S2 | Scope | Leave later pages and issues out | Build them early | high | yes | user |
| D1 | Missing destinations | Explain unavailability | Dead links or missing groups | low | yes | pending owner |
| D2 | Enter | Open full details here | Temporary page | low | yes | pending owner |
| D3 | Width | Drawn viewport folds | Old thresholds after rail | medium | yes | user for fidelity, corrections pending |
| D4 | Ownership | Existing router and list pair | Parallel navigators | low | no | agent |
| D5 | English | SDK generator | Runtime loader | low | no | agent |

## Assumptions

- **A1:** The approved interim drawings will cover the narrower grid and changed controls without dropping existing facts. Not checked because the drawings do not yet exist. Depends on it: D1 to D3, groups 2 to 4. Stop rather than invent a layout.

## Carried constraints

- **C1:** A destination becomes actionable only with its page. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Navigate in the signed-in frame
- **C2:** Until change 4, opening keeps all existing details. Kind: deliberate gap. Destination: spec: specs/operator-console/spec.md → Requirement: Open the shipped incident details without a page
- **C3:** The summary follows the effective viewport, not the narrowed body. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Keep the approved layout accessible at every width

## Binding references and evidence

`/mnt/f/Dev/study/correlia-overall-design/final` is the December 17 and 18 design against `7ee53b5c`. The hashes below identify the files, not a commit of the drawings. The roadmap supersedes earlier sequencing and provisional decisions. Layout, placement, spacing, sizes, colors, weights, mono versus sans, icons, marks, controls and wording bind the build. Only font rasterization and individually approved differences are exempt. Exclude the dark mockup tools, not the product header. Do not copy mockup code or implement its fake user, server or theme switches.

Use `console.html#/incidents`, `?moment=changes#/incidents`, `?moment=offline#/incidents`, expanded 1042, `#/alerts`, the open phone navigation and the relevant shots. `alert-*` shows a detail screen, not Alerts. `sessions-*` and `list-filtered-*` identify later work. Use list and list-end-of-open for the row and section comparison. No saved tabs, search or incident filter controls yet. Keep Alerts' actual firing list, loaded-match wording, source IDs, age, last observation and generator links instead of the mock's cleared rows, source and membership selectors, reason, history, newest ordering and Show all. Preserve both threshold lines, omitted counts, last read, busy holds, actual retry state and accessible failure messages. Keep all existing caller and stream checks.

`assets/app.css:5-39,123-132,181-190` specifies the palettes, tabular Next 15/20, small 13/18, title 22/28, 16 px symbols, 2 px focus, 24/16 px edge and 32/44 px controls. The 216 px side has 8 px outer padding, 48 px brand, 34 px links with 10 px gaps, selected fill and a bottom account. Above 900 the title has the current connection on its right. Through 900 the 48 px bar has menu, brand and connection and the menu covers 75% with 44 px links. Match the drawn ten-cell order, folded rows and phone order in UI29. Keep main's 1240 and 1000 detail thresholds on available space. Follow hierarchy, tabular alignment, labeled navigation, freshness, keyboard and reduced-motion rules. Do not add a palette, second status footer or side inspector: none is drawn. Filtering and role changes must actually hide ineligible rows, not dim them.

Before approval obtain the interim frame for both lists without later controls, unavailable entries, real account, longest email, full expansion and number, narrow grid around 901 and 1001, keyboard focus, 200% text and short height. Include loading, no rules, empty, partial, denied, retry, delayed, stale, held, frozen, sign-out pending and lost reply. For every affected screen and state at 1440 and 390 in both themes, capture comparable data and viewport, drawing left and build right. Add the transition widths and enlarged samples. Label new drawings separately. Keep pictures outside the repository with durable reviewer access. Commit a manifest with dimensions, hashes, links, observations and a disposition per difference before the owner walk or PR. No silent exceptions.

### SHA-256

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

Keep the same state keys when the rail appears. A modal overlay cannot retain the previous person after removal. Suppress stale focus callbacks after disposal. Back dismisses an open menu before leaving the underlying page. Selection closes it before pushing one route. Keep sign-out single-flight. Never infer server success from dismissing the menu. At reload restore the confirmed route, not menu state. Preserve the existing shared stamp reset and offline recheck (F/main.dart:335-365, openspec/specs/operator-console/spec.md:538-560). No persisted navigation, alternate access decision or new API.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Shared navigation in SDK layout and drawer | Yes | Independent copies drift on counts and sign-out | Approved different menu |
| Generated English delegate | Yes | Framework fallback and plural rules | Scope change |
| Extra stream, session directory, new route or polling | No | Existing server answers everything shown | A later page and access contract |
| New fonts, icon library or theme setting | No | Existing assets, painter and system themes | Approved differing mark or palette |

## Risks / Trade-offs

- An empty setup area can look broken. Require an approved unavailable state. Never invent product wording.
- The grid can exceed the remaining width. Check every transition and enlarged text, not just snapshots at the ends.
- A drawer can leave stale semantics after sign-out. Test loss during navigation with controlled late completions.
- The coordinator's reviewer should ask what can be deleted. Block only a concrete scope violation, harm to a listed reader in today's installation or a regression on main. Report other notes once. No new machinery without an owner decision. Round two checks fixes and affected areas only.

## ADRs

- **In force, constraining this change:** 0003, 0046, 0048, 0055, 0057, 0058, 0059 and 0060. No permission, assignment, feed or sign-in rule changes.
- **To record during apply:** none. The temporary page boundary and presentation rules belong in operator-console.
