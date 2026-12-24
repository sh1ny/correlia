# Spec Delta

## REMOVED Requirements

### Requirement: Development-only unauthenticated read access
**Reason**: The pilot now requires sign-in.
**Migration**: Use call-access AC1 through AC4, keeping the local restrictions.

### Requirement: Optional sign-in pages
**Reason**: Forms are now the way into both lists.
**Migration**: Use the same two public forms under Required console entry.

## ADDED Requirements

### Requirement: Required console entry

The console SHALL serve `/sign-in` and `/first-admin` directly without requiring a session. The approved `console.html?#/signin` and `console.html?person=jonas#/first-admin` drawings dated 2026-12-22 bind the layout, placement, spacing, sizes, colors, type, icons, marks, controls and wording except for owner-approved corrections. Exclude the mockup bar and explanatory annotations. Both lists SHALL wait for a confirmed person.

#### Scenario: CS1 Direct entry without a session
- **WHEN** a local reader opens and reloads each page, follows "Sign in" from first admin, or opens `/`, `/alerts` and `/incidents` without a session
- **THEN** the two forms open outside the list shell, the link opens `/sign-in`, and the three list paths show sign-in without opening a list or live subscription

#### Scenario: CS2 Forms fit and errors are accessible
- **WHEN** someone uses either step of either form with the keyboard or touch, in light or dark, at desktop or phone width, including enlarged text and an invalid field
- **THEN** the controls and messages remain reachable without clipping or horizontal page scroll, labels and errors are available to assistive technology, and focus moves to the new step or offending field
- **AND** email and code fields offer their respective autofill hints, and the installer token has no autofill or spellcheck

#### Scenario: CS3 Compare every state
- **WHEN** the owner compares each built screen and state, including errors, with its planned counterpart at the same size and with comparable data
- **THEN** the two match apart from font rasterization and differences the owner accepts individually, and the owner can distinguish newly drawn states from the original references

#### Scenario: CS15 Check before connecting
- **WHEN** a reader opens a list with old metadata and a pending, failed or refused identity check
- **THEN** neither list sends a request or flashes Offline, and no personal data appears
- **AND** an unanswered check offers recovery without claiming sign-out, a missing session shows sign-in, and a valid check opens the requested list

## MODIFIED Requirements

### Requirement: Navigate between live read-only console lists

For a confirmed person the console SHALL open Alerts at `/` and `/alerts` and Incidents at `/incidents`. Both lists SHALL stay live while either tab is hidden. Incidents SHALL expand in place and expose no incident mutation, notes, search, filters or settings.

#### Scenario: UI1 switch tabs and return to the same place
- **WHEN** a reader opens an incident, pages its alerts, scrolls, uses Alerts and returns by tab or browser history
- **THEN** the browser title and path identify the selected list, the original scroll and member pages remain, and tab focus stays on navigation until the reader returns to the list
- **AND** both lists have continued to receive changes; any structural incident change that would disturb the reader waits as if they were still there

#### Scenario: UI2 direct navigation and the existing alert list
- **WHEN** a reader opens or reloads either path, or enters a summary, source or severity value in the existing Alerts filter
- **THEN** the requested list opens; Alerts keeps its filtered live rows, partial count, time fields, selection and source link in the new shared foundation, and neither list adds an incident action
- **AND** with a filter, the Alerts bar reports loaded matches, for example “1 of 2 loaded alerts matches the filter.” A partial list also gives the full firing total, separate from the loaded match count. Without a filter the bar keeps its firing-alert count.

### Requirement: Distinguish stale data, denied access and server failures

The console SHALL distinguish a lost connection, retry, catch-up, a stalled read, held-back activity, access denial and a server error. It SHALL keep the last consistent view where access remains permitted, clear all console data on denial, and reject late results from an older request generation.

#### Scenario: UI25 connection loss and recovery preserve the view
- **WHEN** the stream drops or transport fails, then reconnects while rows and hidden counts are on screen
- **THEN** the console shows Offline, Reconnecting and Catching up with the appropriate last update and retains readable rows
- **AND** Incidents applies one fresh current snapshot without replaying the missed ledger pages, preserves the reader's place and refreshes the panels already open; a rejected feed cursor also triggers a snapshot

#### Scenario: UI26 show held-back delay only for quiet Alerts reads
- **WHEN** either list has an open stream and no successful read for 30 seconds
- **THEN** that list says “Delayed” with “This list may be out of date.” and its last update time
- **AND** successful reads report the held-back delay only on Alerts, after 30 seconds in which all reads report held-back activity but none brings a change or reloads the list; it says “Recent changes may be missing from this list. The server cannot send them yet.” once per episode
- **AND** an alert change, snapshot reload or clear held-back flag ends the Alerts episode, and current incident rows stay Live on successful reads even while the ledger has held-back entries

#### Scenario: UI27 refusal clears the whole console session
- **WHEN** the local policy denies access to a list, member or stream request while a previous reply is still in flight
- **THEN** rows, expansions, counts and selections clear, focus goes to the access heading, late replies cannot restore the data, and no retry is attempted until “Try again” is pressed

#### Scenario: UI28 server errors do not look like denied access
- **WHEN** the server fails the first snapshot or a later list read, other than a busy result or access denial
- **THEN** the first case shows the empty Error state with “Try now,” the later case marks the retained list by its last update, and retries occur every 10 seconds without repeated interrupting announcements

#### Scenario: UI32 a first transport failure is offline rather than a server error
- **WHEN** transport fails before the incident snapshot arrives
- **THEN** the console says Offline and retries with backoff, without manufacturing an “as of” time, counts, or an authorization refusal; it takes the initial snapshot once transport returns

#### Scenario: UI33 busy incident reads do not clear a list
- **WHEN** the server temporarily returns busy on a list or member read while the tab also has another read queued
- **THEN** the console keeps its current data and reading place, coalesces outstanding reads and retries promptly without displaying the server-error banner for busy

#### Scenario: CS16 Session ends during use
- **WHEN** either list, a panel or live recovery establishes that the session has ended
- **THEN** both lists clear, including hidden state and the person's identity, sign-in appears, and late responses, Back, pending retries and wake-ups cannot restart either list without a new confirmation
- **AND** an interrupted stream by itself does not establish that the session ended

### Requirement: Confirm the browser session

The console SHALL show only the email and current role returned for this browser by the server, never a display name or a locally assumed role. It SHALL restore that identity on reload with a valid cookie. Calls and live subscriptions SHALL use browser cookie mode. No usable session secret SHALL reach page script, responses visible to it, or app storage. The console SHALL keep codes and installer tokens out of URLs, logs and persistent storage.

#### Scenario: CS9 Restore the current person
- **WHEN** a signed-in reader reloads either list after a role change
- **THEN** the current server email and role appear, including "operator" for the incident operator, without another code, and both lists still receive changes

#### Scenario: CS10 Missing or rejected proof
- **WHEN** the browser refuses a new cookie, loses it, or reloads with an expired or revoked session and old sign-in metadata
- **THEN** no unconfirmed identity or successful entry appears and neither list connects without confirmation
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

On either list, signing out SHALL clear the person's console state and request an end to this browser's session once. Only a confirmed sign-out or confirmation that this session has already ended SHALL count as signed out. The console SHALL NOT remember an attempt for retry. A later reload uses the actual cookie, not an earlier sign-out intention.

#### Scenario: CS13 Confirmed sign-out
- **WHEN** a reader signs out after filtering Alerts and expanding an incident, then revisits both lists by history or reload
- **THEN** the old session no longer returns a person, both list links show sign-in, and neither the identity nor the reader's selections, filter or expansion returns

#### Scenario: CS14 Lost sign-out reply
- **WHEN** the connection fails during sign-out and then returns
- **THEN** personal state clears, the reader sees that server sign-out was not confirmed and the session may still be active, and no automatic sign-out follows reconnect, reload or another sign-in
- **AND** reloading can restore the old person only if the server still accepts the cookie

#### Scenario: CS17 Already signed out
- **WHEN** the server confirms the session is no longer valid during sign-out
- **THEN** the browser shows sign-in with the signed-out notice, no warning about a possibly active session and no personal state
