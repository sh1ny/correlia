# Sign-in screens against the approved design (task 11.3)

## How the screens were taken

- **Server:** the real entry point (`bin/main.dart --mode development --apply-migrations`) on its embedded PostgreSQL, in a fresh scratch data root.
- **Console:** built with `mise run build:web` and served by the server's web port.
- **Mail:** a signInMail setting pointed at Mailpit v1.35.1, which ran in Docker on loopback.
- **Flow:** a headless Chrome typed the first-admin token from the server log, read the mailed code from Mailpit's API, and entered it. A second browser profile then opened the sign-in page as the new admin and asked for a code.

Each screen was taken at 1440 × 900 and 390 × 800, in light and dark. Chrome's `prefers-color-scheme` emulation set the theme. Afterwards the server and the Mailpit container were stopped and the scratch data root was deleted.

There are 20 screens:

- the sign-in page: the email step and the code step;
- the first-admin page: the token step and the code step;
- the signed-in bar, on the page the first admin lands on.

Each screen sits next to the matching screen of the approved design in an image kept outside the repository, because the design is private. The approved design has no image of the sign-in page, so its own page was rendered in the same browser at the same sizes and themes.

## Differences

### Fixed in this change

1. **Field height.** The built fields measured 24 px wide and 36 px narrow, against the design's 32 px and 44 px. The gap below each field measured 20 px, against the design's 12 px. The cause was Flutter's compact visual density on desktop, which removed 4 px of padding above and below the text. The minimum-height constraint then padded the box below the outline, so the outline was drawn short. The field now uses the standard density. The sign-in code field is now 44 px like the design's, and the email and token fields are 32 px wide and 44 px narrow. The layout test now checks that the text sits in the middle of the field's box. It failed first, 24 cases at every size and theme.
2. **The "Sign in" link on the first-admin page.** The design underlines links inside running text; the console drew it in the link colour only. It is now underlined. A test failed first: it read `TextDecoration.none`.
3. **First-admin code field** (owner, 2026-12-21). The design gives only the sign-in code step a large code field (20 px text, 44 px high). The first-admin code step uses a plain field, 32 px wide and 44 px narrow; the built page had used the large field. It now uses the plain one. A layout test failed first: it read 44 px where the design gives 32 px.
4. **Gap under the main button** (owner, 2026-12-21). "Use another address" was 4 px closer to the main button than in the design. Its button took a compact density, which made it 24 px high wide and 36 px narrow instead of one control height. It now uses the standard density and the design's 8 px side padding, so it sits 12 px under the main button at the design's control height. The same layout test failed first on that height.
5. **Signed-in bar at 390 px** (owner, 2026-12-21). The bar stacked on three lines. It now keeps one row, as the design's phone header does: the product name, the address and role, "Sign out", then "Live". An address too long for the row ends in an ellipsis; the role stays, and a screen reader still reads the whole address. The bar stacks only when even a short address cannot fit, such as at twice the text size on 320 px. A widget test checks the row at 390 px with a short and a long address.

### Left as built

6. **Top bar of the design file.** The design's pages carry a 36 px bar of design-file controls: overview, state picker, person, theme and two toggles. It is not part of the product, so the built pages have none, and their card sits 18 px higher in the same window.
7. **Design-file notes.** The design's cards end with a note that only explains the design file, such as "any six digits work". The built pages do not show it.
8. **Focus on arrival** (accepted by the owner, 2026-12-21). The built pages put keyboard focus in the first field, so it shows the 2 px focus outline in the link colour. The design shows every field unfocused.
9. **Hover colour in one shot.** In the narrow light first-admin code step, the "Create the admin" button shows its hover colour. The pointer was still where the driver had pressed "Send me a code". This comes from how the screen was captured, not from the page.
10. **Address in the text.** The built code steps name the address that was typed (`mira@example.com`); the design's sample uses another address. The narrow first-admin code step therefore breaks its first sentence at a different word.
11. **Signed-in bar** (owner decision S6; accepted by the owner until M4 change 3, 2026-12-21). The design has a side navigation with the person's name, roles and teams, a "Your sessions" link and "Sign out" at the bottom. The built console keeps its existing top bar and adds the address, the role and "Sign out" to it. At 390 px the design's one-row header has a menu button where the built bar shows the address, role and "Sign out". Teams and the sessions page are out of this change (S2).
12. **Where the first admin lands** (owner decision S6). The design ends the first-admin flow on a first-use page, "No sources yet". The built console opens Incidents. With no correlation rule, Incidents shows its existing empty state, "No correlation rules are configured".
13. **The Incidents page itself.** The design's Incidents page has a heading, saved views, filters and a sample of 25 incidents. The built page is the existing console from earlier milestones and has no incidents yet. That page is not part of this change.

### Text changed by the owner

14. **First-admin text** (owner, 2026-12-21, after the PR review). The design's note says the token was written to the server log, and its field is "Token from the server log". With printing off, as in the evaluation bundle, the token comes only from the first-admin token command. The owner chose new text: the note reads "This Correlia has no admin yet. Its operator gets a one-time token from the server log or the first-admin token command.", the field is "First-admin token", and an empty token gets "Paste the first-admin token.". The first-admin shots were retaken with this text. The longer note wraps to three lines wide and stays at three lines narrow.

Apart from the first-admin text, the wording, field labels, button labels, card widths (400 px for sign-in, 440 px for first admin), colours in both themes and the line breaks of the fixed texts match the design in every other shot.
