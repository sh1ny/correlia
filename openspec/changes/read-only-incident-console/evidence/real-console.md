# Console comparison against real traffic

The browser ran the Flutter web build from `mise run build:web` against a
Serverpod `all` process in test mode and its isolated embedded PostgreSQL.
The browser called the generated Serverpod client. An Alertmanager webhook
fixture sent 92 firing alerts, including 65 in one incident across five
severities. Twelve incidents were open and five other groups were below
threshold. The fixture generated real times and IDs, so the screenshot
values differ from the mockups. No database rows were seeded for these
browser checks.

The final captures use the shipped Atkinson Hyperlegible Next font in the
lists, details and column headers. The browser loaded
`AtkinsonHyperlegibleNext.ttf`; the font test checks the styles used to
render both lists and the expanded member table. The long fixture alert
and group name check wrapping and truncation in the chosen font.

| Browser check | Captures and observations |
| --- | --- |
| Layout A at 1,440 and 390 px, light and dark; 820 px and the folding breakpoints | `1440-live-*`, `1440-source-short-incidents-*`, `390-source-incidents-*`, `820-source-incidents-light`, and the numbered breakpoint captures. The console folds columns and keeps the expanded incident in the list. At 1,000 px both lists put the full ID below the summary. At 1,001 px both use a Source column. |
| Source IDs in both lists | `1440-source-short-alerts-*` and `1440-source-full-*` show the suffix and the full form. The keyboard activated the incident control and the Alerts tab still showed full IDs. `1001-source-collision-*` shows the two IDs that end in `4e5c91d7`, in full even though Show full is still available. Two separate Alertmanager source instances opened the two incidents. The accessibility snapshots include the suffix in the Alerts row label and the whole ID when two sources collide. |
| Opening namespace on look-alike incidents | `INC61-short-*` and `INC61-collision-*` show incidents 1 and 93 with the same rule, group and site. The wide list gives a unique suffix after the values. At 820 and 390 px it sits on its own line, and the expanded explanation gives the full ID. When their endings collide, both folded rows and both explanations show the full IDs. Other incidents do not get a label. The browser tree names the opening source and the scope of matching new alerts. |
| Folded rows and expanded facts | `INC61-breakpoint-*` shows incidents 1 and 93 at 1,239, 1,240, 1,280, 1,366, 1,439 and 1,440 px. The row and headers change at 1,440 px. Short labels stay beside the values where there is room. At 1,440 px the row cuts the values before the label and the full values are available on hover. Accessible row names stay unchanged. The facts switch to two columns at 1,240 px. The member table has all its columns at both 1,239 and 1,240 px. |
| Merge from another source | `INC63-merge-*` shows incident 1 after the real operator endpoint merged incident 93 into it. The explanation qualifies “put these alerts together” with “except those merged in”, and Related identifies incident 93. The receiving and merged rows retain different source labels. |
| Split after a merge | `INC62-split-*` shows the split child (incident 3) in a second replay with threshold one, after real merge and split requests. The folded child has no source label. Its expansion names the grouping inherited from incident 1, and its sole member's Source identifies the other source. The phone member capture scrolls far enough to show that ID. |
| Incident links and ended rows | `INC15-source-*`, `INC16-receiver-*`, `INC17-open-split-*`, `INC17-closed-split-*`, and `INC18-examples-*` show the real merge, split, manual close, manual link and age-limit successor at 1,440, 820 and 390 px in both themes. Links use the sentence font and weight. A merge target, open split origin and open age-limit successor appear in Status without a repeat in Related. A closed split shows its origin only in Related. The merged row has outlined bars beside None, plain rule text and a bold peak word in its column. The age-limit snapshot reads the link between the two parts of the sentence. |
| Native 200% page zoom | `zoom-200-percent` and `zoom-200-percent-expanded`. Edge set the tab zoom to 2; 708 CSS px with DPR 2 and visual viewport scale 1. The first run exposed shared values crossing a row divider. UI29 reproduced it, and the recapture shows rows grow to fit the text. |
| Keyboard and accessibility | `1440-accessibility-expanded.txt`: Tab moved from the Incidents tab to a row; Enter expanded it. The browser tree names the incident region and member table and marks the row button expanded. |
| Live updates and member arrivals | `1440-live-update`, `1440-accepted-joins`: five observations joined two members, cleared one, brought an uncrossed group into the list and moved a different group from the hidden open line to the hidden resolved line. The member total updated without inserting the two rows until Show them. |
| Member paging | `1440-member-page`, `1440-page-complete-tail`, `1440-complete-member-list`: 52 of 67 shown after Show them. The keyboard activated Show 200 more. The remaining members appeared, including the last alert, and the pager disappeared. |
| Partial and frozen | `1440-frozen`, `1440-partial-window`: webhook traffic resolved the remaining members of the expansion, then crossed 520 other groups. The expansion froze. After those 520 resolved, the status showed 500 of 534 with all 13 open incidents included. |
| Connection and error | `1440-offline`: the list stayed in place during browser offline mode and caught up on reconnect. `1440-server-error`: an exclusive lock in the proof fixture triggered the read deadline without simulating a disconnection. Releasing the lock restored the live list. |

The 192 captures are in the worker's gitignored
`.dart_tool/incident-console-evidence/verified/`. `png-dimensions.tsv`
records the decoded pixel width, height and SHA-256 for each capture.
The `INC61-breakpoint-*` series uses the final build and replaces the
earlier `INC61-rows-*` captures for responsive layout.
The 390, 699 and 820 px captures have the named widths, distinct from
the 1,440 px captures. The two zoom captures are 1,416 physical px wide.
The traffic script uses two local Alertmanager webhook credentials, a rule
that groups by `group` and `site` with threshold two, and batches of at
most 20 observations. It uses stable idempotency keys and honors the
server's `Retry-After` header. Neither source defines a namespace and the
rule does not group across namespaces. A read of the fixture database
confirmed incidents 1 and 93 had the same tenant, rule and config snapshot,
and different namespaces. A second isolated replay used a different
suffix for the second source to test short labels. The move captures used
the actual `incidentOperator.merge` and `incidentOperator.split` RPCs,
with a fixture credential and the current incident versions. A rule with
threshold one keeps the single-member split on the list. No incident or
membership was inserted by hand. The paired browser recorded window
widths and theme overrides. The native zoom check used a separate Edge
profile and the browser's tab zoom API.

The widget and API cases in `tasks.md` check the other state combinations,
unknown details, access denial, exact copying and the saved reading position.
The full “Open, split off”, “Open, reopened”, “Closed by hand” and
“Merged into 1038” labels fit from 700 to 1,439 px in the bundled font.
Compact headings stay on one line. Departed members show their last
severity in muted text and bars. The phone Related lines have equal
spacing, with touch targets that use the width of each line.

The 1,280 px light and dark captures were compared side by side with INC61.
The rule and shared values use two lines. Short labels stay on the values
line. Peak and the two times are stacked. The facts stay in two columns
and the member table has all its headers. The capture has more members,
longer alert text and wraps the timezone below each timestamp. Each
fixture alert supplies a URL, so the member rows also show a source link.

`INC61-count-*` shows a real incident after 9,935 additional Alertmanager
observations joined its 65 firing alerts. At 1,001 and 1,100 px, the full
“10,000 of 10,000 firing” and “Not acknowledged” wrap without losing text.
The series also checks 390, 1,101, 1,280, 1,439 and 1,440 px in both themes.
`INC63-dates-*` reopens the prior day's merge fixture. Joined times include
the date and UTC offset, with all text visible at 1,001, 1,100, 1,280 and
1,440 px and on the phone.

The comparison uses actual times, counts and identifiers, so text wraps
at different words. The focused row has an outline when the interaction
leaves it focused. The fixture shows a source link only when its webhook
supplies a URL. “Collapse incident” remains available below the alerts
so readers can close a long expansion without scrolling back to its row.

## Rendering a 500-row window

The same Orca browser tab and local PostgreSQL fixture served both release
builds. The browser displayed 500 of 534 open incidents. The expanded case
held 10,002 alerts and had loaded the first 50. For each case, the tab ran
12 viewport changes among 1,280, 1,439 and 1,440 CSS px at a height of 900 px.
The same probe recorded animation-frame intervals and Long Animation Frame
entries. The control was `5397d00440`. This is a resize comparison on one
desktop, not a bound for production clients or a CI assertion.

| Window | Control p95 frame interval | Virtualized p95 frame interval | Longest browser-reported long frame, control / virtualized |
|---|---:|---:|---:|
| Folded | 1,629.9 ms | 19.9 ms | 1,920.7 ms / 152.2 ms |
| Incident open | 1,639.9 ms | 30 ms | 1,835.7 ms / 129.2 ms |

The Flutter regression counted 500 mounted incident rows in the control
and requires fewer than 50 near the viewport. The browser still exposes
the same visible buttons and their full accessible labels.

`virtual-keys-*` shows focus entering and leaving both lists with Tab and
Shift+Tab. On Incidents, End reached incident 160, Up and Down moved
through the last rows, and Home returned to incident 93. Enter and Escape
kept its browser focus as its expanded state changed. The Alerts check
used the existing filter to show one alert with a source link. Tab and
Shift+Tab both returned to the tabs. With incidents 93 and 1 both open,
Escape from the source toggle in incident 1 closed only incident 1 and
returned focus to its row.

`virtual-reading-*` shows incident 1 with the two look-alike rows. “Show
full” kept the first member 138 CSS px below the pinned row. Scrolling
another 60 px left the pinned row at 125 px. Real incoming observations
created a held row and two new members. “Show changes” kept the
first visible member 78 px below the pinned row and gave incident 82
browser focus without moving the viewport. The expansion stayed open.
The browser's accessible names included the incident source ending, the
member's full source ID and the expanded state.

`refusal-focus-from-*` shows a fresh web build with the console open
against Serverpod. When Serverpod refused the next read, the browser
moved focus to the access heading from both a tab and an incident row.
