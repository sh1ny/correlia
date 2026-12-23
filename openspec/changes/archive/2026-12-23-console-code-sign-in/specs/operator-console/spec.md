# Console sign-in

## ADDED Requirements

### Requirement: Optional sign-in pages

The console SHALL serve `/sign-in` and `/first-admin` directly without requiring a session. The approved `console.html?#/signin` and `console.html?person=jonas#/first-admin` drawings dated 2026-12-22 bind the layout, placement, spacing, sizes, colors, type, icons, marks, controls and wording except for owner-approved corrections. Exclude the mockup bar and explanatory annotations. Both lists and live updates SHALL keep their existing local access rules until enforcement.

#### Scenario: CS1 Direct entry without a session
- **WHEN** a local reader opens and reloads each page, follows "Sign in" from first admin, or opens `/`, `/alerts` and `/incidents` without a session
- **THEN** the two forms open outside the list shell, the link opens `/sign-in`, and the three list paths still show Alerts, Alerts and Incidents respectively with live updates and no person

#### Scenario: CS2 Forms fit and errors are accessible
- **WHEN** someone uses either step of either form with the keyboard or touch, in light or dark, at desktop or phone width, including enlarged text and an invalid field
- **THEN** the controls and messages remain reachable without clipping or horizontal page scroll, labels and errors are available to assistive technology, and focus moves to the new step or offending field
- **AND** email and code fields offer their respective autofill hints, and the installer token has no autofill or spellcheck

#### Scenario: CS3 Compare every state
- **WHEN** the owner compares each built screen and state, including errors, with its planned counterpart at the same size and with comparable data
- **THEN** the two match apart from font rasterization and differences the owner accepts individually, and the owner can distinguish newly drawn states from the original references

### Requirement: Request and enter a code

The console SHALL take an email address and then a six-digit code at `/sign-in`. It SHALL give the same response for every ordinary acknowledgement without revealing invitation status or promising delivery. On either page, "Use another address" SHALL return to the previous step with the address filled in and the old code cleared. Sending again requires a new user action. A successful entry confirmed as the requested person SHALL open `/incidents`.

#### Scenario: CS4 Invited reader
- **WHEN** an invited reader submits their address and enters the matching code, including a paste with a space between groups of digits
- **THEN** the code step names the address and ten-minute lifetime, and the console opens Incidents showing the server's email and role

#### Scenario: CS5 No mail
- **WHEN** the address is unknown, the server is busy, the limit is reached, delivery fails or the request sends mail, and the server gives its normal reply
- **THEN** the same code step appears for the supplied address in every case, with no delivery claim, countdown or membership hint
- **AND** going back sends nothing, and submitting the unchanged address requests another code

#### Scenario: CS6 Invalid or refused entry
- **WHEN** someone submits an incomplete address, a code other than six digits, or a six-digit code the server refuses on either page
- **THEN** local errors name the field without submitting it, and every refused code gets the same actionable message without guessing the cause or signing anyone in

### Requirement: Claim the first admin in the console

The installer SHALL enter the latest server-log token and an email at `/first-admin`, then confirm with the emailed code for that token and address. The page SHALL NOT claim setup is open, a message was sent or a token is still valid. It SHALL open Incidents as the confirmed admin on success. No setup lookup or separate registration is available.

#### Scenario: CS7 Create the admin
- **WHEN** the installer requests a code, goes back, corrects the address, requests again and enters the new code
- **THEN** going back retains the token and editable address, the claim uses the latest submitted address and token, and Incidents shows that email and the admin role

#### Scenario: CS8 Setup refused or unfinished
- **WHEN** the token is empty, the server rejects the token or address on request, or an acknowledged first-admin request produces no mail
- **THEN** an empty token stays local, a rejected request identifies the token or email field as appropriate, and no mail leaves the installer able to ask again without claiming success
- **AND** a refusal during code entry uses the common code error even after restart or another successful claim

### Requirement: Confirm the browser session

The console SHALL show only the email and current role returned for this browser by the server, never a display name or a locally assumed role. It SHALL restore that identity on reload with a valid cookie. Calls and live subscriptions SHALL use browser cookie mode. No usable session secret SHALL reach page script, responses visible to it, or app storage. The console SHALL keep codes and installer tokens out of URLs, logs and persistent storage.

#### Scenario: CS9 Restore the current person
- **WHEN** a signed-in reader reloads either list after a role change
- **THEN** the current server email and role appear, including "operator" for the incident operator, without another code, and both lists still receive changes

#### Scenario: CS10 Missing or rejected proof
- **WHEN** the browser refuses a new cookie, loses it, or reloads with an expired or revoked session and old sign-in metadata
- **THEN** no unconfirmed identity or successful entry appears and list access still works locally
- **AND** a fresh sign-in can establish a new session

#### Scenario: CS11 Interrupted or overlapping submissions
- **WHEN** someone submits twice before a reply, leaves a form, loses the reply or cannot confirm the new session
- **THEN** only one submission runs at a time, leaving clears the form, and an obsolete reply cannot redirect the reader or restore old personal data
- **AND** an unanswered call on the current form gives recovery instructions without replaying it, assuming a failed claim or displaying a different person's identity as success

#### Scenario: CS12 Cookie and live connection
- **WHEN** the installer and an invited reader use the built console at `http://127.0.0.1:18082` in Chromium, Firefox and WebKit, reload, lose the live connection and reconnect
- **THEN** credentialed calls and live opens use cookie mode against `127.0.0.1:18080` and a real update reaches the list after reconnect
- **AND** the host-only cookie is HttpOnly, SameSite=Lax, Path=/ with a seven-day maximum age, and no usable session secret appears in the response body, script, app storage or stream messages

### Requirement: Sign out this browser once

On either list, signing out SHALL clear the person's console state and request an end to this browser's session once. Only a confirmed server sign-out SHALL count as success. The console SHALL NOT remember an attempt for retry. A later reload uses the actual cookie, not an earlier sign-out intention.

#### Scenario: CS13 Confirmed sign-out
- **WHEN** a reader signs out after filtering Alerts and expanding an incident, then revisits both lists by history or reload
- **THEN** the old session no longer returns a person, both lists remain available locally, and neither the identity nor the reader's selections, filter or expansion returns

#### Scenario: CS14 Lost sign-out reply
- **WHEN** the connection fails during sign-out and then returns
- **THEN** personal state clears, the reader sees that server sign-out was not confirmed and the session may still be active, and no automatic sign-out follows reconnect, reload or another sign-in
- **AND** reloading can restore the old person only if the server still accepts the cookie
