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

1. **Field height.** The built fields measured 24 px wide and 36 px narrow, against the design's 32 px and 44 px. The gap below each field measured 20 px, against the design's 12 px. The cause was Flutter's compact visual density on desktop, which removed 4 px of padding above and below the text. The minimum-height constraint then padded the box below the outline, so the outline was drawn short. The field now uses the standard density. The code field is now 44 px like the design's, and the email and token fields are 32 px wide and 44 px narrow. The layout test now checks that the text sits in the middle of the field's box. It failed first, 24 cases at every size and theme.
2. **The "Sign in" link on the first-admin page.** The design underlines links inside running text; the console drew it in the link colour only. It is now underlined. A test failed first: it read `TextDecoration.none`.

### Left as built

3. **Top bar of the design file.** The design's pages carry a 36 px bar of design-file controls: overview, state picker, person, theme and two toggles. It is not part of the product, so the built pages have none, and their card sits 18 px higher in the same window.
4. **Design-file notes.** The design's cards end with a note that only explains the design file, such as "any six digits work". The built pages do not show it.
5. **Focus on arrival.** The built pages put keyboard focus in the first field, so it shows the 2 px focus outline in the link colour. The design shows every field unfocused.
6. **Hover colour in one shot.** In the narrow light first-admin code step, the "Create the admin" button shows its hover colour. The pointer was still where the driver had pressed "Send me a code". This comes from how the screen was captured, not from the page.
7. **Address in the text.** The built code steps name the address that was typed (`mira@example.com`); the design's sample uses another address. The narrow first-admin code step therefore breaks its first sentence at a different word.
8. **Signed-in bar** (owner decision S6). The design has a side navigation with the person's name, roles and teams, a "Your sessions" link and "Sign out" at the bottom. The built console keeps its existing top bar and adds the address, the role and "Sign out" to it. At 390 px the bar stacks on three lines: the product name; the address, role and "Sign out"; then "Live". The design at 390 px has a menu button instead. Teams and the sessions page are out of this change (S2).
9. **Where the first admin lands** (owner decision S6). The design ends the first-admin flow on a first-use page, "No sources yet". The built console opens Incidents. With no correlation rule, Incidents shows its existing empty state, "No correlation rules are configured".
10. **The Incidents page itself.** The design's Incidents page has a heading, saved views, filters and a sample of 25 incidents. The built page is the existing console from earlier milestones and has no incidents yet. That page is not part of this change.

The wording, field labels, button labels, card widths (400 px for sign-in, 440 px for first admin), colours in both themes and the line breaks of the fixed texts match the design in every other shot.
