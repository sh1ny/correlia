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
