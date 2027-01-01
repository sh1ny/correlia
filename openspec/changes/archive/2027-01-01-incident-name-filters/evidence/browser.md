# Browser checks

Run on 2027-01-01 with Playwright 1.66.1, headless, against a production image built from this branch after the first round of the code review. Later changes only affect which name comes into view in a very low menu, and a widget test covers that. Each run used its own random project, made-up people and made-up secrets.

## Sign-in flow

`tool/evaluation/test/console_sign_in.mjs` passed in all three browsers.

| Browser | Version | Result |
|---|---|---|
| Chromium | 161.0.8219.4 | passed |
| Firefox | 162.0.1 | passed |
| WebKit | 27.2 | passed |

The earlier steps stayed. For the name filters the flow now also checks:

- Tab stops at Team, Owner, Rule and Source after the severity. Shift+Tab visits the same stops backwards.
- Enter on "Rule: Any rule" opens the menu with the focus in the text field. After "sme", Left twice, "a", Right and "x" the field holds "samxe", so the arrow keys move the real cursor of the browser. The menu then says `Nothing starts with "samxe".`
- Arrow Down goes to the first match and Enter chooses it. The focus is back on "Rule: same-alertname", the address is `/incidents?rule=same-alertname`, and a text typed in the search field stays.
- When the request for the names is lost, the menu says "The names did not load." Tab goes to "Try again", Enter repeats the request, and the names appear. Tab then goes to the choice, Shift+Tab back to the field and once more to the button, and the menu closes.
- Back removes the source and Forward brings it back. A reload keeps the rule and the source with their names, and the list shows the one matching incident.
- At 390 x 844 the chosen rule has the focus before and after the names arrive. The text field never gets it by itself.
- With the server stopped, the Team menu says "Names appear when the connection is back." The field is off and the chosen "No team" has the focus. A search made meanwhile keeps `team=none` and applies after the reconnect.
- A reader who loses a team no longer sees its incident or its name. The button says that the team is not available, the draft goes, and the address stays.
- An admin opens the Team menu with 21 teams and presses End. The last name comes into view.
- Sign-out and removal clear the lists as before. Widget tests cover an open menu at that moment.

A broken link still logs 8 decoding errors, as before this change. No other error appeared.

## Found and fixed

- After a successful "Try again", Tab still went to the button that was gone, and the focus was lost. Tab now goes to the choice. A widget test covers it.
- In Firefox and WebKit the chosen name lost the focus when the names arrived and it moved among them. It now keeps the focus and its ring. A widget test covers it. I also checked all three browsers with the list already loaded and still loading, by keyboard and on a phone.

The flow ran again in all three browsers after these fixes.

## Evaluation over HTTPS

The test "built console claims signs in reloads receives a live alert and signs out" of `https_access_test.dart` passed in headless Chromium on the same image.

## Not run here

`browser.mjs`, `https_browser.mjs` as a whole and the demo test did not run here. CI runs them. No screen reader and no real phone was used for this change.
