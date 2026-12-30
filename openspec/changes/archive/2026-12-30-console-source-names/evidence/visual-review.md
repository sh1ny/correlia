# Visual review

I compared the build with Revision 2 of the drawing on 2026-12-30. The pictures show commit `ad5d62a8` in headless Chromium 161. A preview page supplied the made-up data of the drawing. No server or real data was involved. The pictures stay outside the repository.

## Files

| Path | SHA-256 |
|---|---|
| Drawing, `/mnt/f/Dev/study/correlia-source-names/shots.sha256` | `dc93abc088a948b61cf67cc5737455043c2a6c3bf6f46e64a5e32d45d627b6be` |
| Pairs, `/mnt/f/Dev/study/correlia-source-names-build/pictures.sha256` | `5b4f6e9416fa7105d99ccfdc24b95af0f5234e7a366fddfb2ce7e8f512050f27` |
| Overview, `/mnt/f/Dev/study/correlia-source-names-build/overview.png` | `e1fbadbfb74b014f5714c58feddcea7b5d59e9ecbea106cc1409d36fa2b40886` |
| List of differences, `/mnt/f/Dev/study/correlia-source-names-build/differences.md` | `411a7644f708c6b29a174e2d52fa1feb7a217531d10b9386cfabc74cab56257a` |

All 35 drawing files listed in `design.md` and all 264 pictures of the drawing match their hashes. No drawing changed.

## Pairs

`drawing-and-build` holds 312 pairs, with the drawing on the left and the build on the right. `pictures.sha256` has the hash of each one.

| Pairs | Content |
|---|---|
| 128 | All 32 states at 1440 and 390 px, in both themes |
| 160 | Ten states at 320, 699, 700, 759, 760, 900, 901, 915, 916, 975, 976, 1216, 1217, 1366, 1399 and 1400 px |
| 24 | Six states with 200% text at 1440 and 390 px, in both themes |

Each pair has the same window size and matching data. Pictures taller than 6,000 px show the first 6,000 px. I looked at a selection that covers every state, not at each of the 312 pairs at full size. I measured clipping at all widths separately.

## Differences fixed

- Between 700 and 1,000 px an ID that needs two lines goes below the name, not beside it.
- The line about groups below their threshold has the drawn height.
- "Cleared" on a phone has no extra space above it.
- "Collapse incident" has the drawn 12 px above it.
- "Joined" and "Unknown" are grey on alerts that no longer fire.
- Phone rows and the opening sentence have the drawn height and width.

## Differences left

`differences.md`, beside the pictures, describes each one and names a picture. The owner accepted all twelve on 2026-12-30, on item 757: "Correlia source names: accept the twelve small differences from the drawing? → Accept all 12". Any other visible difference needs a new question. This does not approve the merge.

1. A name of 64 letters without a hyphen starts right after "source".
2. The tooltip sits about 4 px lower.
3. A selected ID has the pale selection colour.
4. In windows of about 700 to 976 px, many full IDs need one more line.
5. In two-line rows with a source on a third line, the other values stay close together.
6. An unnamed source in the opening sentence keeps today's tooltip.
7. "Not acknowledged" on an ended incident takes two lines at 1217 px.
8. Shortened shared values can show one or two letters less.
9. A new row has no coloured background.
10. "New" sits 1 px higher.
11. The line with the link to a split incident on a phone has normal height.
12. "Also in" and "Moved to" lines on a phone are about 3 px taller.

Numbers 7 to 12 are the same on `main`. The owner accepted finer letters, text-only growth at 200%, the 44 px menu button and taller phone link lines for the change before this one.
