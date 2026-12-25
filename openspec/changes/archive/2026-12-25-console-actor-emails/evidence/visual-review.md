# Picture comparison (AE8 to AE13 and `04-refused-token`)

Captured on 2026-12-24 in Chromium 161. The owner accepted all nine differences below on 2026-12-24 (item 636). If a later fix changes how a screen looks, that screen needs new pairs and a new answer.

## Sources

All SHA-256 hashes in `design.md` were checked again before the pictures were taken and match. `04-refused-token` comes from `console.html` in the earlier sign-in drawing, `8786acd8e472e535fdfef4933de228e59629f20d13a91f6d6555f5bd8afcc8e7`, without its mockup bar and hint.

The built side is image `correlia-eval:fc76e149bdf3-NZd0sDfo` with the console source of this commit. Alerts came through the webhook and the correlation rules. Seven people signed in with emailed codes and acknowledged, merged, split and closed through the signed-in calls. An admin removed one of them. SQL then set the drawn times, peak severities and grouping text, the two old references and the cleared alerts of 1034. SQL also set the actors of `removed-merged`, `removed-split`, `longest` and `no-actor`. The reader was a viewer.

Incident pictures are 1,440 and 390 pixels wide, and `removed` also 1,050, 1,001 and 820. The first admin page is 1,280 by 900 and 390 by 844. The pictures stay outside Git in `/mnt/f/Dev/study/correlia-actor-emails-pairs/`, with two `overview-*.png` files and `differences.md` for the owner.

## Differences

| Difference | Where | Reason | Disposition |
|---|---|---|---|
| Some long addresses are cut one letter earlier | list rows | Flutter draws the letters slightly wider than the browser | Accepted by the owner |
| Some lines break one word earlier. The 254-character address takes one line more at 1,440 | open incident | Same reason | Accepted by the owner |
| `Person removed` fits on one line where the drawing wraps it | 1,001 and 1,050 | Same font, different rounding. Nothing is clipped, and the text may wrap | Accepted by the owner |
| `Related` and "except those merged in" on 1038 | `removed` | Shipped behaviour after a real merge and split. The drawing left it out | Accepted by the owner |
| "To 1051, 14:24" under the joined time | `removed` at 820 | Shipped behaviour. The drawing left it out | Accepted by the owner |
| Each alert is a few pixels taller | open incident at 390 | Shipped spacing | Accepted by the owner |
| Lighter outlined severity bars at 390, darker joined time of departed alerts at 1,440 | rows and alert table | Shipped look | Accepted by the owner |
| Alerts tab says 25 instead of 1, different source ID | everywhere | Test data | Accepted by the owner |
| The highlighted tab stays one line high when the top bar takes two | 820 | Shipped look. The same picture from `d23f8c2b` is identical | Accepted by the owner |
| Approved wording with one line more at 1,280, finer letters | `04-refused-token` | Accepted by the owner for the sign-in pages before | Nothing new to judge |

## Other checks

- **Enlarged text:** 130% at 390 and 820, and 200% at 390 and 1,440. Addresses and `Person removed` wrap. Nothing is clipped.
- **Keyboard:** Tab reaches the first row, five arrow presses reach 1038, Enter opens it and Escape closes it. Focus stays on the row.
- **Accessible names:** read from the browser for all 14 rows. Each has the full address once. A removed owner has "(since removed from Correlia)". No name has the cut address or `Person removed`.
- **Screen reader:** no real one was used, although task 4.2 asks for it. The owner accepted that. See below.

Found and left alone, because this change does not touch it: links to other incidents grow twice with enlarged text.

## Alignment fix after the pictures

With enlarged text, a wrapped address started on the left while `Person removed` below it was on the right. This happened in the layout for widths of 700 to 1,000 pixels. The console divides the window width by the text size, so at 130% that is a window of about 910 to 1,300 pixels. `0bf103ac` ends both on the right. The owner knew of this fix before it was made.

Both builds got the same data in the same way. At normal text size all six `removed` pictures at 820, 1,001 and 1,050 are identical byte for byte, and so are the four of the first admin page. At 1,200 pixels with 130% text only the addresses in the list moved. The [before and after picture](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/enlarged/enlarged-130-1200-before-after.png) shows the row.

## Row that scrolls away

With 200% text in a window of 2,048 pixels, a 254-character address made an open row taller than the list. The row stayed under the headers and covered its own details. Since `df279e07` a row that takes more than half of the list scrolls away. Every other row still stays, except on phones. The [before and after picture](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/enlarged/enlarged-200-2048-tall-row-before-after.png) shows it. The other pictures taken again after this fix are identical byte for byte.

## Owner answers

All three are on item 636.

| Question | Answer |
|---|---|
| "Do you accept these nine picture differences?" | "Accept all nine" |
| "Let a row that fills more than half of the list scroll away instead of staying pinned?" | "Yes, keep the fix" |
| "May the builder tick off your picture check, without a real screen reader test?" | "Yes, tick it" |

The nine are the first nine rows of the table above. The scrolling row is a separate yes. The third answer covers task 4.3 and the missing screen reader test.

## Pictures

| State | Pairs |
|---|---|
| `list` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/list-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/list-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/list-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/list-phone-light.png) |
| `closed` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/closed-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/closed-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/closed-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/closed-phone-light.png) |
| `merged` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/merged-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/merged-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/merged-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/merged-phone-light.png) |
| `split` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/split-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/split-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/split-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/split-phone-light.png) |
| `removed` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-desktop-light.png), [1001 dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-narrow1001-dark.png), [1001 light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-narrow1001-light.png), [1050 dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-narrow1050-dark.png), [1050 light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-narrow1050-light.png), [820 dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-narrow820-dark.png), [820 light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-narrow820-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-phone-light.png) |
| `removed-closed` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-closed-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-closed-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-closed-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-closed-phone-light.png) |
| `removed-merged` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-merged-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-merged-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-merged-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-merged-phone-light.png) |
| `removed-split` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-split-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-split-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-split-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/removed-split-phone-light.png) |
| `similar` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/similar-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/similar-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/similar-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/similar-phone-light.png) |
| `longest` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/longest-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/longest-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/longest-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/longest-phone-light.png) |
| `machine` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/machine-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/machine-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/machine-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/machine-phone-light.png) |
| `unknown` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/unknown-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/unknown-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/unknown-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/unknown-phone-light.png) |
| `nobody` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/nobody-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/nobody-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/nobody-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/nobody-phone-light.png) |
| `no-actor` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/no-actor-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/no-actor-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/no-actor-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/no-actor-phone-light.png) |
| `first-admin-04-refused-token` | [desktop dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/first-admin-04-refused-token-desktop-dark.png), [desktop light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/first-admin-04-refused-token-desktop-light.png), [phone dark](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/first-admin-04-refused-token-phone-dark.png), [phone light](file:///mnt/f/Dev/study/correlia-actor-emails-pairs/pairs/first-admin-04-refused-token-phone-light.png) |
