# Browser checks

Run on 2027-01-02 with Playwright 1.66.1, headless, against a production image built from this change after the first round of the code review. Each run used its own random project, made-up people and made-up secrets.

## Sign-in flow

`tool/evaluation/test/console_sign_in.mjs` passed in all three browsers.

| Browser | Version | Result |
|---|---|---|
| Chromium | 161.0.8219.4 | passed |
| Firefox | 162.0.1 | passed |
| WebKit | 27.2 | passed |

The earlier steps stayed. For the views the flow now also checks, in the real browser:

- Tab stops at the view button, "Save as view", the search field and then today's controls. Shift+Tab visits the same stops backwards.
- A click opens the box. Escape closes it and the focus returns to the view button.
- Enter on "Save as view" puts the focus in "View name". After "errors", Home, Delete, "My " and "e" the saved view is called "My errors", so the arrow and editing keys move the real cursor of the browser.
- Saving changes neither the address nor the browser history.
- A reload keeps the view, and its button still says "View: My errors".
- Home and Enter open "All incidents". Back returns to the address of the view.
- "Remove a view" asks first, with the focus on Cancel. Tab and Enter remove the view, and the focus returns to the view button.

A broken link still logs 8 decoding errors, as before this change. No other error appeared.

## Found and fixed

- A saved view that this version cannot read speaks as disabled. Flutter never gives the browser's focus to something disabled, so a screen reader could not reach it. The focus now arrives first and the next frame says that it is disabled. Chromium then shows it as the active element with `aria-disabled="true"`. A widget test covers it. The busy buttons use the same code.
- After a removal the focus was lost while the button said "Removing". It now stays in the box.
- While a save or a removal waited for its answer, Tab stayed in the box. It now leaves the box, as the spec says, and the answer does not take the focus back. A widget test covers it.
- In a low window the question before a removal opened scrolled down, and the ring of the last button was cut. Both are fixed.

After a second click with the mouse Flutter hides the focus ring until someone uses the keyboard, as browsers do.

## Accessibility tree

The flow finds every control by its role and spoken name, so the tree has them: the buttons, the choices with their checked state, the field and the actions. Widget tests check the speech of errors, notes and disabled states.

## Evaluation over HTTPS

The test "built console claims signs in reloads receives a live alert and signs out" of `https_access_test.dart` passed in headless Chrome 161.0.8219.4 on the same image.

## Not run here

The rest of `https_access_test.dart`, `browser.mjs` and the demo test did not run here. CI runs them. No screen reader and no real phone was used. A headless browser has no software keyboard.
