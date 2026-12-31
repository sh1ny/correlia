# Browser checks

Run on 2026-12-31 with Playwright 1.66.1, headless, against a production image built from this branch after the second pre-ship round. Each run used its own random project, made-up people and made-up secrets.

## Sign-in flow

`tool/evaluation/test/console_sign_in.mjs` passed in all three browsers.

| Browser | Version | Result |
|---|---|---|
| Chromium | 161.0.8219.4 | passed |
| Firefox | 162.0.1 | passed |
| WebKit | 27.2 | passed |

The flow kept its earlier steps, among them a changed role after a reload, the restart, sign-out and the removal of a person. For the controls it now also checks:

- `/` opens the list with the default choices.
- A choice in a menu changes the address and the list. Back and Forward each undo and redo one choice.
- Back closes an open menu.
- A link with the choices in another order works and keeps its address.
- A reload keeps the choices.
- After the server restart, the list reconnects with the same choices.
- Back to `/incidents?st=%FF` shows "This link does not work", and Show all incidents leads back to the list.
- Tab goes from Severity through Clear filters and the order to the first row. Shift+Tab visits the same stops backwards, with none in between.
- After the removal of the person, the choices are gone. After sign-out, the sign-in form is there as before. The address keeps the choices, as planned, and widget tests check that the next person sees only their own rows there.

On `st=%FF` the browser console showed 8 errors, 4 for each visit. In the debug build I read all 8: each is Flutter's `FormatException: Invalid UTF-8 byte`, as IQ6 allows. No other error appeared.

## A limit: undecodable bytes in a new page load

The page for a broken link works for wrong names, values and duplicates, also when the address is opened directly. It cannot appear when someone opens or reloads an address with bytes that are not UTF-8, such as `/incidents?st=%FF`. The web server inside Serverpod answers "Bad Request" (400) before Correlia's code runs. `/alerts?x=%FF` does the same, and so does `main`. `%ZZ` and a lone `%` load normally. This change does not alter the server's behaviour.

The owner accepted this limit on 2026-12-31. The question and the answer, word for word: "Correlia links: accept a plain "Bad Request" page for links with damaged characters?" "Accept it".

## Defects found here and fixed

- After a choice changed or a row opened, screen readers found no size or position for the menu items. `4f2de5bf` fixes it. I checked six ways to get there in the preview, all with full-size items.
- Back with an open menu left the menu open. `15803b82` fixes it, with a widget test that failed before.

## Other drivers

`browser.mjs` and `https_browser.mjs` open `/incidents` with the default choices and look for the sign-in fields and one incident. I read both and found no selector that this change affects. I did not run them here. CI runs them.

## Names in the accessibility tree

Read from Chrome on the preview page.

- The controls are the group "Filters and order". Its buttons are "Status: Open only", "Severity: Error and above", "Clear filters" and "Order: Newest first". The three menu buttons say whether they are expanded.
- With Ended only, there is no order button, only the text "Ordered by last change".
- A menu is named "Status", "Severity" or "Order" and carries its explanation as a description. Its items are radio items that say whether they are checked. The focus starts on the checked one.
- On a phone the button reads "Filters, 2 set, Open only, error and above, newest first" and says whether it is expanded.
- On a broken link the focus is on the heading "This link does not work".
- "No incident matches the filters" is a level 2 heading, followed by a button "Clear filters".

## Keyboard

Enter opens a menu, the arrow keys move in it, Enter chooses, and Escape closes it and returns to its button. Widget tests check this, and the focus after Clear filters and after the fold. Tab and Shift+Tab visit the same visible stops, on a computer and on a phone, also with an open incident.

In a browser, Flutter puts a view behind selectable text for the browser's own menu, and that view could take the focus without showing it. On `main` Shift+Tab goes back and forth between this view and the row, so nobody can leave the incident list backwards by keyboard. The page now leaves the view out. The Alerts page shares this order and also loses one stop without a focus ring. One other is left there, as on `main`. The arrow keys and Page Up and Page Down scroll both lists as before.

No screen reader was run for this change.
