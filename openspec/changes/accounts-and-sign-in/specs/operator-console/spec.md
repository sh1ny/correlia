# operator-console

## REMOVED Requirements

### Requirement: Development-only unauthenticated read access

**Reason**: The console now has sign-in. Every console read and stream needs a signed-in person in every run mode (method-access, sign-in-sessions).
**Migration**: Sign in on `/sign-in`. Tests sign in a test person. The local rule stays only for the rule simulator and the mapping preview (method-access, "Local tools keep the local rule").

## MODIFIED Requirements

### Requirement: Distinguish stale data, denied access and server failures

The console SHALL distinguish a lost connection, retry, catch-up, a stalled read, held-back activity, an ended session, access denial and a server error. It SHALL keep the last consistent view where access remains permitted, clear all console data on an ended session or denial, and reject late results from an older request generation.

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
- **WHEN** access is denied as forbidden by a list, member or stream request while a previous reply is still in flight
- **THEN** rows, expansions, counts and selections clear, focus goes to the access heading, late replies cannot restore the data, and no retry is attempted until “Try again” is pressed

#### Scenario: UI27b an ended session goes to sign-in
- **WHEN** a list, member or stream request is answered as signed out while rows are on screen and another reply is in flight, and the one `whoAmI` the console then sends also answers signed out
- **THEN** rows, expansions, counts and selections clear, late replies cannot restore them, no list read is retried, and the console shows `/sign-in` with the address of the page the person was on kept for after sign-in

#### Scenario: UI27c a signed-out answer while another person is signed in
- **WHEN** a list request is answered as signed out, and the one `whoAmI` the console then sends returns another live person
- **THEN** the first person's rows clear and never return, `/sign-in` does not show, and the console loads as the other person

#### Scenario: UI28 server errors do not look like denied access
- **WHEN** the server fails the first snapshot or a later list read, other than a busy result, an ended session or access denial
- **THEN** the first case shows the empty Error state with “Try now,” the later case marks the retained list by its last update, and retries occur every 10 seconds without repeated interrupting announcements

#### Scenario: UI32 a first transport failure is offline rather than a server error
- **WHEN** transport fails before the incident snapshot arrives
- **THEN** the console says Offline and retries with backoff, without manufacturing an “as of” time, counts, or an authorization refusal; it takes the initial snapshot once transport returns

#### Scenario: UI33 busy incident reads do not clear a list
- **WHEN** the server temporarily returns busy on a list or member read while the tab also has another read queued
- **THEN** the console keeps its current data and reading place, coalesces outstanding reads and retries promptly without displaying the server-error banner for busy

### Requirement: Bounded partial snapshot

The snapshot SHALL hold at most its limit of firing alerts, ordered by severity and then newest firing, with the count of firing alerts it omits; under a read scope other than `all` it SHALL hold no alerts and an omitted count of 0 (method-access MA5b, MA5d). While the console's list is partial, or once feed additions take the held alerts above the limit, the console SHALL take a new snapshot at the next safety pull and use its omitted count from then on.

#### Scenario: Snapshot bound exceeded
- **WHEN** under the read scope `all`, more firing alerts exist than the snapshot limit
- **THEN** the list shows the limit's worth, ordered by severity and then newest firing, marked partial with a visible count of the alerts not shown

#### Scenario: Complete list grows past the limit
- **WHEN** the snapshot had an omitted count of 0 and feed additions then take the held firing alerts above the limit
- **THEN** by the next safety pull the console takes a new snapshot, holds at most the limit's worth of alerts, and shows the list as partial with the omitted count

#### Scenario: Partial list refills after a resolution
- **WHEN** the list is partial and a displayed alert resolves while an omitted alert is still firing
- **THEN** within one safety pull the console takes a new snapshot that shows the omitted alert and an updated count

#### Scenario: No alerts and no omitted count under an empty scope
- **WHEN** a test check double gives an admin the scope `none` while more firing alerts exist than the snapshot limit
- **THEN** the list is empty, not marked partial, and shows no omitted count


## ADDED Requirements

### Requirement: The console starts from a session

On load, the console SHALL ask the server who is signed in before it reads any list. `/sign-in` and `/first-admin` SHALL be the only pages open without a session. Without a session, any other address SHALL show `/sign-in` and read nothing, keeping the requested address for after sign-in only when it is a known console page. With a session, the console SHALL open the requested page, and `/sign-in` and `/first-admin` SHALL go to Incidents.

#### Scenario: CS1 opening the console without a session
- **WHEN** a browser without a session opens `/incidents`
- **THEN** the console shows `/sign-in`, makes no list read and opens no stream, and after sign-in it shows `/incidents`

#### Scenario: CS2 opening sign-in while signed in
- **WHEN** a signed-in person opens `/sign-in`, and in a second run another tab is already on the sign-in code step when this browser signs in
- **THEN** the first run shows Incidents; in the second, the other tab stays on its code step, because the redirect happens only when the page loads

#### Scenario: CS2b public pages and return addresses
- **WHEN** a browser without a session opens `/first-admin` directly, reloads it, and then signs in from `/sign-in?next=https://example.org/` and, after signing out, from `/sign-in?next=/alerts`
- **THEN** `/first-admin` shows each time, the foreign return address is ignored and sign-in leads to `/incidents`, and the known one leads to `/alerts`

### Requirement: A failed identity check is not a sign-out

When the console cannot learn who is signed in, it SHALL show the offline or server-failure state, not the sign-in page. When `whoAmI` answers HTTP 403, the console SHALL clear every list, close its streams, hold no handle, read nothing and show the denied-access state, retrying only when the person asks.

#### Scenario: CS2d the identity check itself is forbidden
- **WHEN** a person's stored role is not a role, and the browser loads the console; in a second run the console shows lists with an older list read still outstanding, another list read answers HTTP 401, the console asks `whoAmI`, which answers HTTP 403, and the older read's successful reply is delivered afterwards
- **THEN** in the second run the console clears every list as soon as the 401 arrives, before `whoAmI` answers, and the older reply, delivered after the 403, restores no data and no identity; in both runs `whoAmI` answers HTTP 403, the console clears every list, closes its streams, keeps no session handle, starts no read, and shows the denied-access state with keyboard focus on its message, which says the account cannot use the console and to ask an admin; it offers "Try again", which asks `whoAmI` once, and "Use another address", which opens `/sign-in`, where a new sign-in replaces the cookie; it sends no sign-out, because it holds no handle; no 403 is treated as a person's identity, and nothing retries on its own

#### Scenario: CS2c the server cannot say who is signed in
- **WHEN** the who-is-signed-in call fails with a server error, and in a second run cannot reach the server
- **THEN** the console shows the server-failure state and the offline state respectively, reads no list, and does not show `/sign-in`
- **AND** when the server answers again, the console, without a reload, asks again and loads the signed-in person's lists, or shows `/sign-in` only when the answer is signed out

### Requirement: Sign-in page

`/sign-in` SHALL stand outside the console frame: a card with "Correlia", the heading "Sign in", an email field, "Send me a code" and the note that only invited people can sign in and an admin sends invitations. The second step SHALL say that a six-digit code that works for 10 minutes is on its way if the address is invited, and SHALL offer a code field, "Sign in" and "Use another address".

#### Scenario: CS3 sign in with a code
- **WHEN** a person enters their address, presses "Send me a code", enters the six-digit code and presses "Sign in"
- **THEN** the console shows the page they first asked for, or Incidents, and their name with "Sign out" in the top bar

#### Scenario: CS4 errors on the sign-in page
- **WHEN** a person sends an address without a domain, then a full address that the server accepts, then enters five digits, then a refused code
- **THEN** the page says "Enter a full email address." on the address step, moves to the code step after the accepted address, then says "The code has six digits.", then "This code is wrong or older than 10 minutes. Ask for a new one.", each tied to its field and exposed as a live region; after the refused code the code field is empty and focus is on the error, as CS11 and CS12 say, and nothing else changes

#### Scenario: CS5 mail is not set up
- **WHEN** the server answers that sign-in mail is not configured
- **THEN** the page stays on the address step and says that Correlia cannot send mail yet and the person who runs it must set up sign-in mail

### Requirement: First-admin page

`/first-admin` SHALL stand outside the console frame: the heading "Create the first admin", a note naming where the operator gets the one-time token (CS6b), a "First-admin token" field and an address field, "Send me a code" and a link to sign in. The second step SHALL say the code works for 10 minutes and that entering it makes the person admin and ends the token, and SHALL offer "Create the admin", "Use another address" and a note that without mail the token still works.

#### Scenario: CS6 create the first admin
- **WHEN** a person pastes the token, enters their address, presses "Send me a code", enters the mailed code on the second step and presses "Create the admin"
- **THEN** the console shows Incidents with their name and "Sign out" in the top bar

#### Scenario: CS6b a token from the command
- **WHEN** the server runs with token printing turned off, as the bundle does, and a person pastes the token printed by the first-admin token command and completes both steps
- **THEN** the first step says "This Correlia has no admin yet. Its operator gets a one-time token from the server log or the first-admin token command." over the "First-admin token" field, each step shows the text the First-admin page requirement names, and the console then shows Incidents with their name and "Sign out"

#### Scenario: CS7 a wrong or used token
- **WHEN** a person leaves the token empty, then sends a token the server refuses
- **THEN** the page says "Paste the first-admin token.", then "This token is wrong, or somebody has already used it.", tied to the token field, and stays on the first step

#### Scenario: CS7b a refused code or a replaced token on the second step
- **WHEN** a person on the second step enters a code the server refuses, and in a second run enters the right code after the server restarted and replaced the token
- **THEN** the first run says the code is wrong or older than 10 minutes and stays on the second step; the second run says the token is wrong or already used and returns to the first step with the token field empty

#### Scenario: CS7d a reply lost after its headers
- **WHEN** in a real browser, with another tab already displaying the console as person A, B's correct code entry commits and a test proxy delivers the reply's headers with `Set-Cookie`, then drops the body; in a second run the same happens to a correct first-admin code entry while the only other tab shows `/sign-in`; and in a third run, between the dropped body and `whoAmI`, a third tab completes a sign-in as C
- **THEN** in every run the page asks `whoAmI` before showing any message and opens the console as the person `whoAmI` names; in the first run that is B and A's tab follows through the storage event; in the second it is the new admin and the `/sign-in` tab stays on its step (D21); in the third the page opens as whichever person `whoAmI` names, which the test reads from the browser's final cookie rather than assuming B or C, and every tab displaying the console ends on that same person

#### Scenario: CS7c the first admin's reply is lost
- **WHEN** in a real browser the right code on the second step commits on the server, a test proxy drops the whole reply before its headers, `whoAmI` answers signed out, and the person, using only the keyboard, types the code again into the now empty code field, submits it, and then follows the page to `/sign-in`
- **THEN** the dropped reply shows the server-failure message, not a wrong code, and empties the code field; the second request carries the token and address the page kept and the newly typed code, and is refused as a wrong or used token; the page returns to the first step with both fields empty and keyboard focus on that message; no token or code appears in the URL, the history entries, browser storage, any later request or the console's diagnostics; and a new code on `/sign-in` opens the console as the new admin

### Requirement: A pending sign-out stops every tab

Each tab SHALL check for its own session's pending sign-out key before every protected request, stream open and page resume, and every 2 s while a stream is open. On finding one it SHALL drop late replies, close the session's streams, clear its lists and show `/sign-in`, and SHALL NOT send the sign-out itself. A tab that cannot read storage SHALL do the same and say storage is blocked.

#### Scenario: CS9m an open tab misses the pending sign-out
- **WHEN** in a real browser tabs A and B show lists for live session S and B has a stream open, the test suppresses B's storage event, A presses "Sign out", a test proxy holds A's request so it never reaches the server, and the test destroys A before any answer; in a second run B has no stream open and its next safety pull is due; in a third B is hidden when A signs out and is shown again afterwards; in each run a list read of B's is in flight when the key is written, and the test delivers its reply only after B has found the key and started a new generation
- **THEN** S stays live on the server with B's cookie unchanged; within 2 seconds in the first run, before the pull is sent in the second, and on becoming visible in the third, B finds `pendingSignOut:<S>`, closes its stream, clears its lists and shows `/sign-in` with the note that sign-out is not confirmed; the late reply is dropped and restores no data or identity; B sends no request under S after finding the key, never sends the sign-out, and the proxy log shows no sign-out from B; a page loaded afterwards sends the sign-out, which ends S

### Requirement: Signed-in bar and sign-out

Until M4 change 3, the top bar SHALL show the person's name or address, role and "Sign out". Sign-out SHALL name the `whoAmI` session handle, clear every list and show `/sign-in`, replacing the history entry; it SHALL first write the handle to its own storage key, kept until a `signedOut`, `session_changed` or `notSignedIn` answer to a send for it. Only the tab that signed out and a later page load SHALL send it; other tabs SHALL NOT.

#### Scenario: CS8 sign out
- **WHEN** a signed-in person presses "Sign out" while lists are on screen
- **THEN** the session ends on the server, every row and count clears, no read is retried, and `/sign-in` shows

#### Scenario: CS9 sign-out while offline
- **WHEN** the server cannot be reached when the person presses "Sign out"
- **THEN** the console clears its lists, shows `/sign-in`, and says the session may still be open until the server is back
- **AND** when the page is reloaded with the server back, the console sends the remembered sign-out before reading any list, the session ends, and the console stays on `/sign-in`

#### Scenario: CS9b another account signs in between the check and the sign-out
- **WHEN** a sign-out for session S is remembered, the next load's `whoAmI` returns session S, and another tab then signs in as another person before the remembered sign-out is sent
- **THEN** the server answers `session_changed` in its HTTP 200 sign-out reply, the other person's session stays live and keeps its cookie, the console removes only the key of S's pending sign-out, says the earlier session may still be open, asks `whoAmI` again and shows the other person's console

#### Scenario: CS9j a sign-out the server answers unavailable
- **WHEN** a person signs out of session S in tab A and the server answers HTTP 503, run twice: once with the end rolled back before `COMMIT`, and once with the end committed and its acknowledgement lost; in a third run A closes, a tab already on the code step signs in as session T and writes T to the session key, and a new page then loads; in a fourth, T's own sign-out in another tab also answers 503 before S's retry; in a fifth, tab B is open beside A for S while the server answers 503 to every send for one minute, and the test drains every storage event; in a sixth, A's retry and a reloading tab's send for S both get `notSignedIn`, in either order
- **THEN** in every run the console clears its lists, shows `/sign-in` with a note that sign-out is not confirmed, keeps the key `pendingSignOut:<S>` and treats a `whoAmI` that returns S as signed out; the session key's rewrite to T leaves that key in place; in the first run A's retry ends S and answers `signedOut`; in the second it answers `notSignedIn`; in the third the new page's send answers `session_changed`, T stays live with its cookie, the console loads T and says the earlier session may still be open; in the fourth both keys exist, no send bound to S ends T, and T's own sign-out ends T or not according to its own commit and retries; in the fifth only A sends, at most once at the start and then after 10, 20 and 40 seconds, B sends nothing, the key is written once, and no storage event starts a send; in the sixth the first settling answer removes the key, the second removes nothing, and neither writes it again

#### Scenario: CS9p many pending sign-outs on one page load
- **WHEN** browser storage holds `pendingSignOut` keys for six handles, one of them the live session S the cookie names, a new page loads, and the server answers the sends in turn with `signedOut`, `notSignedIn`, `session_changed`, HTTP 503 twice and a held reply
- **THEN** the network log shows at most 2 sign-out sends in flight at any moment and every key sent at least once; the held reply's send is aborted 15 seconds after it started, by the test's clock, which frees its slot; each key with a settling answer is removed and each 503 or unanswered key stays and is sent again by its own backoff; while S's key exists the page starts no protected read and no stream under S and treats a `whoAmI` returning S as signed out; no other open tab sends any of them

#### Scenario: CS9q two stalled sends and a live session's sign-out
- **WHEN** storage holds pending keys for ended sessions E1 and E2, written first, and for live session S, written last, in an order the test makes browser storage list differently from their write times, and a test proxy holds the sends for E1 and E2 without answering; in a first run the page stays open; in a second run the page is reloaded 5 seconds after E1 and E2 were sent, and the proxy later releases replies to the first page's held requests
- **THEN** in the first run the sends start in write-time order, E1 and E2 first; 15 seconds later by the test's clock both are aborted and their slots freed; S's sign-out is then sent, ends S and removes its key; E1's and E2's keys stay and are sent again on their backoff; in the second run, before the reload, E1 and E2 hold both slots, S waits and all three keys are in storage; the new page rebuilds the round in write-time order, its own sends for E1 and E2 are aborted after 15 seconds, and S's sign-out is then sent once and ends S with `signedOut`; the late replies to the first page's requests change no key; in both runs no protected read under S happens at any point

#### Scenario: CS9r every key gets its turn
- **WHEN** storage holds pending keys for twelve ended sessions written first and for live session S written last, a test proxy stalls every send for the twelve and forwards S's at once, the test's clock drives the 15-second aborts and the backoff of 10 seconds doubling to 60 through at least four rounds, and the page is reloaded once during the third round; in a second run S's key is written while a test barrier holds the third round after it has selected its keys, with at least one of its sends still outstanding, and in a third the page is reloaded after S's key is written and before it is sent
- **THEN** the first round sends all thirteen keys once in write-time order, at most 2 at a time, so S's sign-out reaches the server in the first round, ends S with `signedOut` and removes its key; no stalled key is sent twice within one round; a key that fails joins only a later round; after the reload the new page's first round again sends every remaining key once; and the twelve keys stay in storage while their sends keep stalling; in the second run the scheduler's own record of round membership shows S added to the third round's tail; S is sent after every key the third round selected and before the next round starts, no key the third round selected enters another round first, and S's sign-out ends S; in the third the new page's first round sends S's key, after the twelve in write-time order, and ends S

#### Scenario: CS9l the page goes away while the first sign-out is in flight
- **WHEN** in a real browser a person presses "Sign out" for live session S, a test proxy holds the request so it never reaches the server, and the test closes the page before any answer, then opens the console again; a second run reloads instead of closing; a third run makes browser storage refuse writes before "Sign out" is pressed and holds the first request the same way while the page stays open
- **THEN** in the first two runs `pendingSignOut:<S>` exists in storage before the request leaves the page; the new page finds it, starts no protected read under S, treats a `whoAmI` that returns S as signed out, sends the sign-out bound to S, which ends S and answers `signedOut`, and then removes the key; in the third run the page sends the sign-out anyway, keeps S as pending in page memory, shows a warning that the sign-out cannot be remembered if the page is closed or reloaded before it is confirmed, and its retry after the proxy lets requests through ends S

#### Scenario: CS9n a second console port on the same host
- **WHEN** in a real browser with session S live, the console is served from its configured origin `http://localhost:8082` and a copy of the console is served from `http://localhost:9082` on the same host, whose page calls the API with that `Origin`; and an api process is started with both origins listed
- **THEN** the browser's network instrumentation and the server's request record show each of the second port's preflights answered with HTTP 200 and no `Access-Control-Allow-Origin`, and no POST sent; the server reads no session and the browser's cookie is unchanged; the page's script sees only failed requests, so no tab there can use S; and the api process with both origins exits with status 1 naming `allowedOrigins` before it reports ready

#### Scenario: CS9o browser storage cannot be read
- **WHEN** in a real browser a tab shows lists for live session S with a stream open, and the test then makes every read of browser storage throw; in a second run storage reads throw from the page load
- **THEN** at its next check the tab drops late replies, closes S's streams, clears its lists, sends no further request under S and no sign-out, and shows `/sign-in` with a message that browser storage is blocked and the console cannot be used until it is allowed; in the second run the page starts no protected read and shows the same message; S stays live on the server

#### Scenario: CS9d a remembered sign-out after the session ended
- **WHEN** a sign-out for session S is remembered and, before the next load, session S expires
- **THEN** the server answers `notSignedIn` and sends no cookie, the console removes S's pending key and shows `/sign-in`, without saying whether the earlier send ended S

### Requirement: A tab follows the browser's session

After `whoAmI`, every person-rule RPC but `whoAmI` SHALL carry the handle in a header and every stream as its argument. On a signed-out answer (an RPC's HTTP 401, a stream's `authenticationFailed` or `AccessRefused(signedOut)`, or sign-out's `session_changed` or `notSignedIn`) or another tab's sign-in or sign-out, a tab displaying the console SHALL clear its lists, reopen its stream connection, raise its generation and load again, dropping any reply of an older generation.

#### Scenario: CS9g refusals that are not a sign-out
- **WHEN** a signed-in tab's read gets HTTP 403, another gets HTTP 503, its stream ends with `AccessRefused(forbidden)`, and another stream ends with `AccessUnavailable(busy)`
- **THEN** none of them clears the tab's generation or shows `/sign-in`; the 403 and the forbidden end show the denied-access state; the 503 shows the existing unavailable state and retries as today; the busy end shows the existing unavailable state for live updates only, keeps the 10-second safety reads and retries the stream after 10 seconds, doubling to at most 60 seconds

#### Scenario: CS9k a stream ends because the server is starting
- **WHEN** a signed-in tab of session S opens its streams and the open ends with `AccessUnavailable(starting)`; in a second run an open stream ends that way; each run continues three ways once the server is ready: S still live, S ended by the reset that caused the restart, and another browser session T in place of S's cookie
- **THEN** in every case the tab shows the existing unavailable state, starts no protected read and does not reopen a stream until `whoAmI` answers, asking it after 10 seconds and doubling to at most 60; with S live it reopens its streams under the same handle and makes one safety read of each list; with S ended it clears its lists and shows `/sign-in`; with T it clears S's lists, raises its generation and loads as T on a new stream connection; no reply of the earlier generation changes what it shows

#### Scenario: CS9h a tab without a stream place
- **WHEN** in a real browser four tabs of one session hold all 8 stream places, a fifth tab opens, the server's data then changes, and later one of the first four tabs closes
- **THEN** the fifth tab's streams are refused as busy, both its lists show the change through their safety reads within 20 seconds without a stream, and after the place frees the fifth tab opens one stream per list on its next retry, with no duplicate subscription and no gap or repeat in either list

#### Scenario: CS9e another tab signs out
- **WHEN** two tabs show lists for one person and one tab signs out, and the test delivers the other tab's indications in each order: the storage event first; the end of its stream first; and a list request already in flight answered HTTP 401 first; and in a further run the storage event is dropped; each order runs twice, once while `pendingSignOut:<S>` is still present when the first indication arrives (the sign-out's reply held), and once after a settling reply has removed it
- **THEN** in every run the first indication clears the other tab's lists, later indications for that generation start nothing more, no list or stream call starts after the first indication, and the tab shows `/sign-in`; in the runs with the key present the tab's check before `whoAmI` finds it, so it sends no `whoAmI` and no other request under S; in the runs with the key absent it sends exactly one `whoAmI`; this suppression applies only while the pending key names the tab's own session S, and a later change of the session key to another session is the recovery of CS9i, not a request under S

#### Scenario: CS9c a late identity answer
- **WHEN** a tab's `whoAmI` answer for one person arrives after another tab has signed in as someone else, and the first tab then reads the incident list
- **THEN** whether the read's HTTP 401 or the other tab's storage event arrives first, the tab never shows the first person's list, and it loads again as the person who is now signed in, with its streams opened on a new connection under the new session's handle

#### Scenario: CS9i an offline sign-out with another tab open
- **WHEN** two tabs show lists for session S, one tab signs out while the server is unreachable, and the other tab gets the storage event; in a second run the server is reachable again before the signing-out tab's next retry; in a third, another person has signed in as session T in a third tab before that retry
- **THEN** in the first run both tabs clear their lists, start no protected read, show `/sign-in` with a note that sign-out is not confirmed, and a `whoAmI` returning S loads nothing; the other tab never sends the sign-out; in the second the signing-out tab's retry ends S and removes the pending key; in the third that retry answers `session_changed`, T stays live with its cookie, and the tabs load T: the other tab, stopped on `/sign-in` with nothing typed, asks `whoAmI` once when it sees the session key name T, before or after the pending key is removed, and loads T without sending the sign-out
- **AND** in a fourth run the other tab's storage events are suppressed, and from its own 2-second storage poll it sees the session key name T and starts exactly one `whoAmI` within 2 seconds of that, by the test's clock; after that reply arrives it shows T and loads T's lists, with no second `whoAmI` and no sign-out from it; in a fifth the person has started typing an address in the other tab, which stays on its step with the typed text kept until its own entry decides; in a sixth the retry answers `signedOut` with no other sign-in, and the stopped tab asks `whoAmI` once after the key is removed, gets signed out, and keeps `/sign-in` without the not-confirmed note

#### Scenario: CS9f a tab that missed the other tab's sign-in
- **WHEN** in a widget test whose fake browser storage drops tab A's events from the moment tab B starts signing in, tab A shows V's lists, tab B signs in as W, and A then reads the incident list
- **THEN** the read answers HTTP 401, A clears V's lists, asks `whoAmI`, opens a new stream connection, and loads as W

### Requirement: Sign-in pages work at every width and theme

The sign-in and first-admin pages SHALL follow the console foundation in light and dark: one centered card at most 440 pixels wide, no horizontal scroll at 320 pixels, labelled fields, focus moved to the first field of each step and to the error after a refusal, and browser autofill for the address and the one-time code.

#### Scenario: CS10 desktop and phone, light and dark
- **WHEN** the widget tests render both steps of both pages at 1440, 390 and 320 pixels wide in light and dark
- **THEN** each renders without overflow or horizontal scroll, every field has its label, the address field is marked for email autofill, the code field asks for digits and is marked for one-time-code autofill, and each error is in the semantics tree as a live region tied to its field

#### Scenario: CS11 focus follows the step
- **WHEN** a person moves from the address step to the code step, and a code is refused
- **THEN** focus goes to the code field, and after the refusal to the error text

#### Scenario: CS12 the pages in a real browser
- **WHEN** the browser test opens both pages in Chrome, moves through each step with the keyboard only, sets text to 200 percent, enters an address and a code, refuses one code, and presses Back from the code step and after sign-in
- **THEN** Tab reaches every field, button and link in reading order; nothing is cut off or scrolls sideways at 200 percent; the address field's DOM input carries an `autocomplete` value for email and the code field's carries `one-time-code` and a numeric `inputmode`; after the refused code the code field's value is empty, focus is on the error, and the error is the field's accessible description; and after each Back the observable surfaces hold no typed code or token: every field's value, the history entries and their state, `localStorage` and `sessionStorage`, the network requests, and the rendered semantics tree. The network trace covers the whole run, and its one exception is the body of each intended submission: the code or token entry request that the person submitted carries the value in its body and nowhere else; no URL, query, header, navigation, Back, history restoration, reload, retry other than of that submission, diagnostic request or later request carries it. The page's state objects and the clearing and disposal of its code and token controllers are not read in the browser; the widget test of sign-in-sessions SI27c proves them. Whether the operating system offers a received code, and what remains in the JavaScript heap, are not tested
