# Visual review

I compared the built console with the approved drawing on 2026-12-29 and 30. The pictures show commit `a3d2fc80`. They come from headless Chrome 159. A preview page supplied the people, incidents and alerts of the drawing. No server or real data was involved. The pictures stay outside the repository.

## Files

| Path | SHA-256 |
|---|---|
| Drawing, `/mnt/f/Dev/study/correlia-incident-frame/shots.sha256` | `f32460882eaecf7ca5657ba77e5ba9a3792a8dacb097d5f0efcbdaec1e8a0b9b` |
| Pairs, `/mnt/f/Dev/study/correlia-incident-frame-build/pictures.sha256` | `c650ab01e120ecc46d1d10109be835b264a5dfb1bae41388f1c7cca57519e000` |
| Overview, `/mnt/f/Dev/study/correlia-incident-frame-build/overview.png` | `20fed7addf1e7fb7d43df8884d5be7801dcb7e2ebb299a2d8cfd1377dbf256ef` |
| List of differences, `/mnt/f/Dev/study/correlia-incident-frame-build/differences.md` | `c41642d5ceb6a39d804a7863f101f7692d95ffd5320221bffd6ffe5b33476ece` |

All 354 pictures of the drawing match their hashes. So do the 15 drawing files and the 35 files of the December drawing that `design.md` lists. No drawing changed.

## Pairs

| Folder | Pairs | Left | Content |
|---|---|---|---|
| `drawing-and-build` | 316 | Drawing, version B with Keep | Every state that applies to this change at 1440 by 900 and 390 by 844, in both themes. Also the boundary widths, focus, short windows, the 254-character email and 200% text. |
| `main-and-build` | 19 | `main` at `3e7dbd70` | Removed owners, "Also in" and the namespace label at 1440, 1100 and 390, in both themes, and "Also in" at 1700. |
| `emails-and-build` | 6 | The December drawing of removed people | Removed owners on a computer, at 1050 and on a phone, in both themes. |

Version A and Drop are left out, as the design says. Each pair has the same window size and the same sample data.

## Differences fixed

- The placeholders for alerts stay when the first connection is lost.
- The columns of the compact alert table have the drawn widths, so a source ID stays on one line.
- "Last update" is hidden while changes are held back.
- Alert rows on a phone, their margins and the placeholders match the drawing.
- The rule name of an open incident has the drawn weight of 700 in all three row layouts. It had 600.
- The severity of an alert that no longer fires has the drawn weight of 600. It had 400.
- On a phone, alerts without the Critical label have the drawn height. They were 1 px shorter.
- Tab no longer stops at an invisible place after "Alerts".

## Differences left

`differences.md`, beside the pictures, describes each one. The approved plan already decides six of them. On 2026-12-30 the owner was asked about these twelve by name and answered "Accept all 12":

1. Letters look slightly lighter, and link underlines sit about 2 px closer.
2. Long texts break at slightly different places.
3. At 200% only the text grows.
4. "Open" and the navigation show the new total while changes are held back.
5. "Related" appears once the alerts have loaded.
6. The email field has the focus ring after sign-out.
7. In windows of 701 to 900 px, "Correlia" sits about 12 px further right.
8. Two-line rows with 1,000 alerts or more are 3 to 4 px taller.
9. "Also in" sits under the alert text at 1440 px.
10. The source or namespace label takes its own line at more widths.
11. A removed or long owner on a phone lines up differently with the count.
12. Shared values in two-line rows take one shortened line. Main used two.

Any other visible difference needs a new question.
