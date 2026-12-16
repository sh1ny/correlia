# Build approval

On 2026-12-15 the owner approved the reviewed design and the build through opening a pull request: “Yes, build it.” Ormy relayed the approval. The owner did not approve merging.

The owner also accepted:

- **D7:** At most two incident database reads at once per API process. Retry when busy. A read that exceeds two seconds returns an error, never partial counts.
- **Upgrade:** Stop every Correlia process before applying step 0026. Refuse writes from older processing and operator binaries after the upgrade.
- **D9:** With and without console reads, the new server's median drain time must be no more than one second above `4bd68004` without readers. Keep the approved repeated, interleaved benchmark outside CI.

This records approval of the design in commit `f51acd1493`; it does not change the reviewed contract.

## D10 Source display approval

The owner answered “Yes, as described” on 2026-12-15. The question named these points for both Alerts and Incidents:

- Wide screens show the last 8 characters of the source ID, with one “Show full” button beside the column header.
- Narrow screens and phones show the full ID on its own line under the alert text.
- Two sources with the same 8 characters both show the full ID.
- When the display switches between short and full, the reader stays on the row they were reading.
- No server change. Source names are a separate later change.

The designer settled the widths, labels, tooltip and screen-reader wording.

## D11 Grouping namespace approval

The owner answered “Yes, as described” on 2026-12-15. Explain the recorded
source or namespace when an incident is expanded. Show it on folded rows
only if incidents with the same rule and shared-value text have different
namespaces. Folded source IDs stay short unless they collide. Expanded IDs
use the existing Source display mode. No server change or new control.
The designer settled the sentences, placement and accessible labels.

The owner separately approved the split, received-merge and narrow-row
wording on 2026-12-15: “Yes, as described.” A split names the incident
whose grouping it keeps and takes precedence over the received-merge
sentence. A receiver with several alerts and a known incoming merge
qualifies its explanation. Split rows do not show or cause folded labels.
Above 1,000 px the short label moves below the values if keeping it on
their line would leave them less than 80 px or their full width, whichever
is less. Accessible names and status sentences are unchanged by placement.

On 2026-12-15 the owner chose “1440 px, as proposed” for one-line
incident rows and their headers. The two-line layout now runs from
1,001 to 1,439 px, and the layout at 1,000 px and below is unchanged.
The expansion is unchanged. Its facts still switch at 1,240 px, and
its member table already shows all columns above 1,000 px.
The existing 80 px source-label rule still applies.

## Pre-ship review rounds

After round four, the owner approved continuing the Claude review for this
change: “Yes, until nothing is left.” Ormy relayed the decision on 2026-12-16.
The exception applies to this change only. It waives no findings and does
not authorize merging.
