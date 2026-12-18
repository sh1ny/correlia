# sign-in-sessions

## Purpose

Lets an invited person prove they read their mail, then keeps them signed in through a server-side session until it expires or someone ends it.

## ADDED Requirements

### Requirement: Ask for a sign-in code

A request for a code SHALL get the same answer whether or not the address is invited. Only an invited or active person SHALL get a mail. A new code SHALL replace that person's previous unused code and SHALL differ from it. Codes SHALL be drawn from a cryptographically secure source, uniformly among the codes that differ from the previous one.

#### Scenario: SI1 invited and unknown addresses look the same
- **WHEN** one request names an invited address and another names an address nobody invited
- **THEN** both get the same answer, the invited address gets one mail, the other address gets none, and nothing is stored about the unknown address

#### Scenario: SI1b failures look the same for every address
- **WHEN** a test holds an invited person's row on an independent connection past the requests' lock cutoffs, and code requests and code entries are sent for that invited address, for a removed address and for an address nobody invited; in a second run a database error is injected into the address lookup statement that every request and entry runs
- **THEN** in both runs the three code requests get byte-identical replies, status and body, and the three entries identical `code_refused` replies, equal to those of an unknown address with no fault; test hooks show which requests reached a fault: in the first run only the invited address's request and entry waited on the held row, rolled back and were logged by class without the address, its code is unchanged and its tries and the shared budget are uncharged, while the removed and unknown addresses took the unknown-address path, which charges each entry one unit of the shared budget and no try; in the second run all six reached the fault, rolled back, charged nothing and were logged; no mail is sent and no session starts

#### Scenario: SI1c commits whose outcome is unknown
- **WHEN** for a code request, a correct code entry and a wrong code entry, a test makes the commit succeed and then loses its acknowledgement, and in a second run makes it fail after `COMMIT` is sent
- **THEN** in both runs the request gets the ordinary answer and the entries `code_refused`, with no cookie and no mail; an independent connection then reads, in the first run, the new unsent code with the allowances charged, the used code with a live session that no browser holds, and the charged try and budget unit; in the second run the earlier code, no session and no charge; in both runs the person later signs in with a new code

#### Scenario: SI1d a key rotation and an unknown address
- **WHEN** in a first run, for each combination of the change (a flagged reset that changes the key, or an origin-only reset that records another origin), the call kind (a code request, a correct entry or a wrong entry) and the address (invited or unknown), a fresh ready process keeps its earlier matching verdict, the change commits, and that one call arrives, followed by one more call of the same kind; in a second run, for each of those three kinds separately and with fresh fixtures, one call for the invited address and one for the unknown address are both admitted to the two write places, a test hook pauses each after its first key read and before its person lookup, the test sees both first reads match, the reset commits, and the hook releases both
- **THEN** in the first run, in each combination, the first call answers HTTP 503 from its own first key read, which a hook shows it ran, and it never reached the address lookup; the following call is refused HTTP 503 by the startup gate, which a hook shows, without a key read or an address lookup; in the second run, for each kind, hooks show the invited address's call reaches the locked key read under its person lock and rolls back there, and the unknown address's call reaches the same locked key read without a person lock; each request answers as an unknown address does and each entry `code_refused`; a third run repeats the second with an origin-only reset that records another origin instead of a key change, with the same results; in all runs replies are byte-identical across the two addresses, no mail is sent, no code or session is written, nothing is charged, and the log names the key check and the failure class without an address or key value; the held-row cutoff is tested apart, in SI1b

#### Scenario: SI2 a new code replaces the old one
- **WHEN** an invited person asks for a code, waits a minute by the server clock, asks again, and enters the first code
- **THEN** the first code is refused and the second one signs them in

#### Scenario: SI2b a redraw never repeats the replaced code
- **WHEN** a test makes the random source return the previous code first and then another code
- **THEN** the mailed code is the other code, and the previous code is refused

### Requirement: Code requests are limited

A person's accepted requests SHALL be at least a minute apart and at most five in an hour counted from the first of them. The server SHALL accept at most a configured number of code requests, 2,000 by default, in an hour counted the same way, each counted at its commit; handoff, sends and delivery are counted apart. A request over a limit, or one the mail queue cannot take, SHALL get the same answer, send nothing, and leave the previous code and the allowances as they were.

#### Scenario: SI3 too many requests
- **WHEN** an invited person makes five accepted requests a minute apart by the server clock, makes a sixth 30 seconds after the fifth, a seventh 70 seconds after the fifth, and enters the fifth code 80 seconds after it was made
- **THEN** five mails are sent, the sixth and seventh requests get the usual answer and send nothing, and the fifth code signs in

#### Scenario: SI3b two requests at the same moment
- **WHEN** two requests for the same invited address arrive at the same time on two processes
- **THEN** exactly one mail is sent, its code signs in, and the allowance counts one request

#### Scenario: SI3c the server-wide mail limit
- **WHEN** the mail limit is set to 3 and four invited people ask for codes within an hour
- **THEN** three mails are sent, the fourth person gets the usual answer and no mail, and after the hour ends by the server clock the fourth person gets a code

#### Scenario: SI4 removed people get no code
- **WHEN** a removed person asks for a code
- **THEN** they get the usual answer and no mail

#### Scenario: SI4b a full mail queue keeps the earlier code
- **WHEN** an invited person holds a mailed code, and asks again a minute later while the mail queue is full
- **THEN** the request gets the usual answer, no mail is queued, the earlier code still signs in, and the request does not count against the hourly allowance

### Requirement: Enter a sign-in code

A code SHALL be six digits and SHALL work once, for ten minutes from when it was made, and for at most five wrong entries. Every failure SHALL get the same refusal, `code_refused`, whether the code was wrong, expired, used up, replaced, over the server-wide budget, or the address is unknown, removed or never invited. A correct code SHALL start a session.

#### Scenario: SI5 a correct code signs in
- **WHEN** an invited person enters the mailed code nine minutes and fifty-nine seconds after it was made
- **THEN** a session starts, the person becomes active, and the code is refused if entered again

#### Scenario: SI6 the code expires
- **WHEN** the same person enters a correct code ten minutes after it was made, by the server clock
- **THEN** the entry is refused with `code_refused` and no session starts

#### Scenario: SI7 five wrong entries end the code
- **WHEN** a person enters five wrong codes and then the correct one
- **THEN** all six entries are refused with `code_refused`, and the correct code no longer works

#### Scenario: SI8 malformed entries
- **WHEN** an entry holds five digits, letters, or a code with spaces around it
- **THEN** the five digits and the letters are refused with `code_refused` and count as wrong tries; spaces around six digits are ignored

#### Scenario: SI8i a correct entry whose commit is not acknowledged
- **WHEN** a correct entry's commit succeeds but its acknowledgement is lost, and the person enters the same code again
- **THEN** the lost call answers `code_refused` with no cookie, the code is used, an independent connection reads a live session that no browser holds and that expires unused after 12 idle hours, entering the code again is refused with `code_refused`, and a new code signs in

#### Scenario: SI8j a wrong entry whose commit is not acknowledged
- **WHEN** a wrong entry's charge commits and its acknowledgement is lost, and the person then enters the correct code; in a second run enters the same wrong code again and then the correct code; and in a third run the code already has four wrong tries, the fifth wrong entry's acknowledgement is lost, and the person enters the correct code
- **THEN** each lost call answers `code_refused`; in the first run one try and one budget entry are charged and the correct code signs in; in the second two tries and two budget entries are charged and the correct code signs in; in the third the correct code is refused with `code_refused` and a new code is needed

### Requirement: Codes resist guessing

An entry SHALL be checked only against its person's or claim's current code. A code SHALL be stored only as a digest over the code, its person or claim and a challenge number that only grows, keyed from the service secret, which the database does not hold. Wrong sign-in and claim entries SHALL share one budget of 100 per 10 minutes from the window's first; when spent, entries SHALL be refused until it ends while sessions keep working, and the log SHALL say so once.

#### Scenario: SI8b unknown and removed addresses cannot sign in
- **WHEN** codes are entered for an address nobody invited, for a removed person who held a live code before removal, and for an invited address with another person's current code, where the test's code source gave the two people different codes
- **THEN** every entry is refused with `code_refused` and no session starts

#### Scenario: SI8c the server-wide budget
- **WHEN** 100 wrong entries, spread over unknown addresses and invited addresses with live codes, arrive in the first 4 minutes of a window by the server clock, an invited person receives a code 5 minutes into the window and enters it at once, and enters it again when the window has ended
- **THEN** the first entry is refused with `code_refused` and the code's wrong-try count does not change, signed-in people keep working, the log has one budget line, and the second entry signs in

#### Scenario: SI8e the budget is shared across the first admin's creation
- **WHEN** 60 failed first-admin claim entries arrive in the first 2 minutes of a window (five wrong codes that spend the claim, then entries against no live claim), a new claim then creates the first admin, the admin invites a person, 40 failed entries for unknown addresses arrive within the same window, and the invited person then asks for a code and enters it correctly
- **THEN** the first admin's correct entry signs in, the invited person's correct entry is refused with `code_refused` and does not count a try, and after the window ends by the server clock the same code signs in

### Requirement: The guessing budget counts every failed entry

A well-formed entry that fails after its key check passes, with budget left, SHALL be charged once to it, wrong code or no match, unless it rolled back; a spent budget or a key mismatch charges nothing. A wrong code against a live code, or a claim entry naming another address, SHALL also count one of that code's five tries. An out-of-shape address or token SHALL get `invalid_input`, uncharged. A spent budget SHALL be checked under lock, so at most 100 entries are charged in a window.

#### Scenario: SI8f the last charge and a correct entry at once
- **WHEN** 99 failed entries have been charged in a window, and a wrong entry and another person's correct entry then arrive at the same moment on two processes
- **THEN** in every run exactly 100 entries are charged; if the wrong entry is charged first, the correct one is refused with `code_refused` and its code's tries do not change; otherwise the correct one signs in and the wrong one is charged as the 100th

#### Scenario: SI8g an out-of-shape entry is not charged
- **WHEN** an entry names something that is not an address, and others carry a first-admin token of the wrong length, one with another prefix than `fa1.`, one with `=` padding, one with a character outside base64url, and one whose last character carries non-zero unused bits
- **THEN** each is refused with `invalid_input` before any database work, and the budget and every code's tries are unchanged

### Requirement: Codes and tokens come only in a POST body

A code or token SHALL be accepted only in a POST body and refused before the body is decoded when it arrives any other way. On every RPC path, a CORS preflight SHALL get Serverpod's own HTTP 200 answer, which names `Access-Control-Allow-Origin` only for the listed origin; after the Host and Origin filter, any other method than POST SHALL get HTTP 405; and a sign-in, first-admin or people call with a query parameter other than `method` SHALL get HTTP 400, empty.

#### Scenario: SI8d secrets only in a POST body
- **WHEN** a code or token is sent in the query string, with another HTTP method, or in both the query string and a POST body
- **THEN** each request is refused before its body is decoded, the one with another method with HTTP 405 and the ones with a query string with HTTP 400, no code or token is checked or charged, and the value appears in no log, including the framework's request diagnostics

#### Scenario: SI8h a POST from the console
- **WHEN** the built console, served from a listed origin, sends a code in a POST body after the browser's preflight
- **THEN** the preflight is answered with no database read and no cookie, it allows POST, credentials and the `Content-Type` and `Correlia-Session` headers, and the POST signs the person in

### Requirement: Sign-in mail has its own setting

Sign-in mail SHALL use its own SMTP setting: host, port, sender address and security (STARTTLS, TLS, or none only for a loopback host), with a user name and its password in the passwords file allowed only with STARTTLS or TLS. A missing setting SHALL make code requests answer `mail_not_configured`. A setting that breaks these rules SHALL stop startup. The mail SHALL hold the code, how long it works, and no other secret, with a fixed subject and text and a validated recipient.

#### Scenario: SI9 a configured server sends the code
- **WHEN** the setting names a local mail catcher with security none and an invited person asks for a code
- **THEN** the catcher receives one mail from the sender address to that person, with a fixed subject and the six-digit code in the body

#### Scenario: SI10 no setting
- **WHEN** no sign-in mail setting exists and a person asks for a code or a first-admin code
- **THEN** the call answers `mail_not_configured`, stores no code and sends nothing

#### Scenario: SI11 an unsafe setting stops startup
- **WHEN** the setting names a host that is not loopback with security none, a user name with security none, a sender with a line break, or a port outside 1 to 65535
- **THEN** startup fails and names the bad key without printing the password

### Requirement: Mail is sent safely and in bounded time

With STARTTLS or TLS the server SHALL verify the certificate and host name, and with STARTTLS it SHALL refuse to send when the mail server does not offer it. The server SHALL send at most 4 mails at a time per process, give each 30 seconds, and drop, rather than send, a queued mail that is 2 minutes old or older when a sender takes it, logging the drop without the code or address.

#### Scenario: SI12 a failed send keeps the code out of the log
- **WHEN** the mail server refuses the message
- **THEN** the person's request still gets the usual answer, the server logs the failure class without the code or the address, and the person can ask again after a minute while their hourly allowance lasts

#### Scenario: SI12c the log tells limits from failures
- **WHEN** a code request is refused by the server-wide mail limit, a send fails, and the wrong-entry budget is spent
- **THEN** the log has three different fixed lines for the mail limit, the failed send and the spent budget, none holding an address or code

#### Scenario: SI12d slow sends and an old queue
- **WHEN** a test mail server holds every connection open without answering, the test seeds every one of thirty invited people with a known earlier code, and seeds the hour counters of two of them, P and Q, with four accepted requests in an hour window that opened at T−30 min, so it is still open at T+121 s; the injected code source records the code each request makes; all thirty people's code mails are then queued at one instant T of the injected clock, and the test advances that clock so that each sender takes its next mail exactly when its send is abandoned; P, Q and a third person R, whose mails are among those dropped, ask again at T+30 s, and again at T+121 s
- **THEN** the server opens at most 4 connections at once and abandons each send after 30 seconds and logs it, so sends start 4 each at T, T+30 s, T+60 s and T+90 s, 16 in all; at T+120 s the 4 freed senders take mails that are exactly 2 minutes old and drop them, as they do every later one, so 14 are dropped and logged and no send of those thirty mails starts at or after T+120 s; for each dropped mail an independent connection reads the person's stored code digest and finds the digest the test derives with the test key from the code the injected source recorded for that request, entering the seeded earlier code is refused, and the person's and the server's counters still charged for it, since dropping a mail refunds nothing; at T+30 s the three requests are limited by the minute limit and change no code; at T+121 s P's and Q's requests are limited by the hourly limit, because their requests at T were their fifth, while R's request is accepted and replaces R's code, its digest matching the injected source's new code; R's new mail is told apart from the thirty by that code and may be sent at once, since the senders are free; and no log line holds an address or code

#### Scenario: SI12b a mail server without STARTTLS
- **WHEN** the setting asks for STARTTLS and the mail server does not offer it, or offers a certificate for another host
- **THEN** no mail is sent, the log names the failure class, and the test mail server's record of each connection shows no authentication command, no credential and no message content

### Requirement: Sessions live on the server

A session SHALL be a random secret of 256 bits that the server stores only as a digest. The browser SHALL hold it in an HttpOnly, SameSite=Strict cookie that page scripts cannot read. A person SHALL have at most 20 live sessions; a new one SHALL end the one whose recorded last use is oldest. An ended session's secret SHALL never work again.

#### Scenario: SI13 the session is not readable by the page
- **WHEN** a person signs in through the console
- **THEN** the response sets an HttpOnly, SameSite=Strict cookie, no response body holds the secret, and the stored session holds only a digest

#### Scenario: SI14 the 21st session ends the oldest
- **WHEN** a person with 20 live sessions signs in again
- **THEN** the session whose recorded last use is oldest ends with the reason "limit", and the other 19 and the new one work

#### Scenario: SI14b two installs on one host
- **WHEN** two installs run on one host with service secrets the test chose so that their derived cookie names differ, and a browser signs in to both
- **THEN** each sets a cookie with the name derived from its secret, and signing in or out of one does not change the other's session

#### Scenario: SI15 a forged or altered secret
- **WHEN** a call carries a cookie that differs from a live session's secret in one character, is not of the session format, carries padding, or spells the live secret's bytes non-canonically by changing only the unused bits of its last character
- **THEN** the call is answered as signed out and reads no data, and the non-canonical spelling reaches no session lookup

### Requirement: Sessions expire

A session SHALL end 12 hours after its last recorded use and 7 days after sign-in. Every call its rule allows, and every allowing check of a stream it holds open, SHALL count as use; finding a session, a refused call and any sign-out SHALL NOT. A use SHALL be recorded at most once a minute, never failing the call; an uncommitted one SHALL NOT extend the session. Only a lookup or the sweep SHALL record an expiry; a stream check's lock-free read SHALL only close the stream.

#### Scenario: SI16 an idle session ends
- **WHEN** a session is not used for 12 hours by the server clock and is then used
- **THEN** the call is answered as signed out, and the session is recorded as ended with the reason "expired" and the time it expired, not the time of the call

#### Scenario: SI16b a use whose write is held
- **WHEN** a session's last recorded use is 11 hours 59 minutes old, a call is made while another connection holds the session row, so the write skips it, and the next call comes 2 minutes later; and in a second run nothing holds the row
- **THEN** in the first run the call succeeds within its deadline, its use is not recorded, one log line names the failed write by class, and the call 2 minutes later is answered as signed out with the session ended as expired at 12 hours after its recorded use; in the second run the use is recorded and the later call works

#### Scenario: SI16e a use whose commit reply is lost
- **WHEN** a session's last recorded use is 11 hours 59 minutes old, a call's use write sends `COMMIT` and a test fault drops the reply, and the next call comes 2 minutes later
- **THEN** the call succeeds within its deadline, one log line names the write's outcome as unknown by class, an independent connection reads the session's last use as the time of that call, and the call 2 minutes later works

#### Scenario: SI17 use keeps a session alive, but not past 7 days
- **WHEN** a session is used every hour for 7 days
- **THEN** every call works until 7 days after sign-in, and the first call after that is answered as signed out

#### Scenario: SI16f an expiry whose commit reply is lost
- **WHEN** a call finds its session past the idle deadline, its expiry write sends `COMMIT` and a test fault drops the reply past the call's deadline, run once with the commit applied and once with it not applied, and the browser then calls again
- **THEN** the first call answers unavailable in both runs; the second call answers signed out; in both runs the session is ended exactly once with the reason "expired" at its deadline, one expiry event exists for it, and no call revives it

### Requirement: Old sessions and codes are deleted

The sweep SHALL delete sessions ended more than 30 days ago and code rows that expired more than a day ago, in batches of 1,000, and SHALL keep live sessions, recently ended ones and the access events of deleted sessions. Only one batch at a time SHALL do cleanup across processes, and a batch SHALL hold a write place only for its own transaction. The next sweep SHALL finish what an interrupted one left, by the rows still eligible.

#### Scenario: SI40 deletion at the boundaries
- **WHEN** by the injected server clock, sessions ended 30 days minus a second ago, exactly 30 days ago and 30 days plus a second ago, a live session, a session refreshed a moment ago, and code rows expired a day minus a second ago, exactly a day ago and a day plus a second ago exist, and the sweep runs
- **THEN** only the session ended 30 days plus a second ago and the code row expired a day plus a second ago are deleted, the rows at exactly 30 days and exactly a day stay; the access events of the deleted session remain; every other row is unchanged

#### Scenario: SI40b a sweep across several batches, interrupted
- **WHEN** 2,500 sessions ended more than 30 days ago, a test fault stops the sweep after its first batch commits, two processes then start their next sweeps at once, and code requests arrive during them; in a second run a batch's commit applies and its acknowledgement is lost
- **THEN** after the fault 1,000 rows are gone and the rest remain; the next sweeps delete the other 1,500; test hooks show that at most one batch at a time does cleanup under the advisory lock, that a batch losing the try-lock gives its write place back at once without deleting anything, and that the code requests are admitted between batches; in the second run the next sweep finds the committed batch's rows gone, deletes only the rows still eligible, and the total deleted is 2,500

### Requirement: Session writes agree on the time

Every write to a session SHALL decide time at its own statement by the server clock. A use SHALL be recorded only on a live session whose deadlines are still ahead and SHALL never move its last use back. An expiry SHALL end only a session whose deadline has passed at that statement, at the deadline's time. The first ending SHALL win.

#### Scenario: SI16c a touch that runs after the idle deadline
- **WHEN** a call is allowed 1 second before its session's 12-hour idle deadline, and its use is recorded 2 seconds later by the server clock
- **THEN** the recording changes nothing, the session's last use stays as it was, and the next call is answered as signed out with the session ended as expired at the idle deadline

#### Scenario: SI16g a touch that crosses the idle deadline
- **WHEN** a last-use write locks a session's row 1 second before its idle deadline, a test hook holds it between its locking statement and its update while the injected database clock passes the deadline, and the clock function returns a later instant on each call, so a write that read it twice could see one value before the deadline and one after; a second run does the same through a stream batch's touch, held between its locking statement and its update; in a control run of each path the first sample after the lock is 1 ms before the deadline and the next call of the clock function would return a time after it
- **THEN** in the first two runs the update samples the clock once, after the lock, finds the deadline passed, and changes nothing; the session is not revived and no stored last use is later than the deadline; in the control runs the update records a use whose stored last use equals that first sample exactly, the clock function was called once by the update, and the session stays live

#### Scenario: SI16d a sweep that read a session before a touch
- **WHEN** the sweep's candidate read sees a session as expired from a snapshot taken before a touch commits, the test pauses the sweep between that read and its update, a touch that started while the session was still live commits and refreshes it, and the sweep's update then runs and re-evaluates the deadline at its own statement, and in a second run an admin's `people.endSessions` and the sweep's update race on a session whose idle deadline has just passed
- **THEN** in the first run the session stays live with the touch's last use; in the second exactly one ending is recorded, with its own reason, and one event

### Requirement: Sign-out ends the expected session

Sign-out SHALL name the session handle the caller expects. When the cookie's session is live with that handle, it SHALL end it, clear the cookie and answer `signedOut`; with another handle, `session_changed`. With no cookie, or a malformed, unknown, expired or ended one, `notSignedIn`. In the last two cases it SHALL record no use, send no cookie, and change nothing but a found expiry. If it does not get its lock in time to re-check, it SHALL answer unavailable, changing nothing.

#### Scenario: SI18 a kept cookie stops working
- **WHEN** a person signs out and a copy of their old cookie is sent again
- **THEN** the copy is answered as signed out

#### Scenario: SI18b a lost sign-in reply
- **WHEN** a code entry commits but its reply never reaches the browser, the code is entered again at once, the test then moves the database clock 12 hours on and runs the sweep, and the code is entered a third time
- **THEN** the second entry is refused with `code_refused` and the browser still holds no cookie; after the clock move the third entry is refused with `code_refused`, the unused session is recorded as expired at the time its 12 idle hours ended, and a new code signs the person in

#### Scenario: SI18c another account signed in before a recovered sign-out
- **WHEN** a tab keeps a failed sign-out for session S, reloads and sees session S from `whoAmI`, another tab then signs in as another person with session T, and the first tab sends its sign-out for S's handle
- **THEN** the call answers `session_changed`, session T stays live, the browser keeps session T's cookie, and the first tab shows the other person only after asking `whoAmI` again

#### Scenario: SI19g the session ends while sign-out waits
- **WHEN** a sign-out with the cookie's live session, whose last use is over a minute old so a use is due, and matching handle passes dispatch, a test barrier holds it before the person lock, an admin's end of that person's sessions commits, and the barrier then releases it so it gets its lock in time (design D28)
- **THEN** the sign-out answers `notSignedIn` in an HTTP 200 reply, sends no cookie, leaves the session's last use as it was before the call, records no event of its own, and the session's end reason stays the admin's; in a control run without the admin's end, the sign-out ends the session with the reason "signed out" and also leaves the last use unchanged
- **AND** in three further runs a reset ends the session instead of the admin while the sign-out is held: a flagged reset that changes the key, a reset with only `--accept-new-console-origin` that records another origin, and a plain reset; after the first two the sign-out answers HTTP 503, sends no cookie and changes nothing, and the tab keeps `pendingSignOut:<S>`; after the plain reset it answers `notSignedIn` and the tab removes the key

#### Scenario: SI19 signing out without a session
- **WHEN** a sign-out names a session handle while the browser has no cookie, then has a malformed one, then the same session already ended
- **THEN** each answers `notSignedIn`, records nothing and sets no cookie

#### Scenario: SI19b sign-out and sign-in replies cross
- **WHEN** tab A signs out session S while tab B signs in as another person with session T, and the test delivers B's reply first and A's last, then in a second run A's first and B's last
- **THEN** session S ends in both runs and session T stays live on the server; in the first run the browser loses T's cookie and B's tab shows `/sign-in`; in the second run B keeps T's cookie and its console; no call runs as the wrong person

#### Scenario: SI19c a remembered sign-out fails again
- **WHEN** a remembered sign-out for session S is sent on load and the server is unreachable, and on the next load it is answered `notSignedIn`
- **THEN** the first load keeps S's pending key, and the second removes it; neither answer is taken as proof that an earlier send ended S

#### Scenario: SI19e a stale sign-out does not extend the new session
- **WHEN** a remembered sign-out for session S arrives with session T's cookie while T's last use is due for recording
- **THEN** the call answers `session_changed`, T stays live, and T's recorded last use is unchanged

#### Scenario: SI19h a sign-out races a touch at the idle deadline
- **WHEN** on independent connections a touch refreshes a session's last use 1 second before its idle deadline and holds the row uncommitted, the deadline passes, a sign-out with the matching handle then reads the session as expired, and the touch commits early enough for the sign-out to get its lock and re-check in time; in a second run the touch rolls back instead, equally early; in a third the touch holds the row past the sign-out's lock cutoff
- **THEN** in the third run the sign-out answers 503, changes nothing and leaves its pending key; in the first run the sign-out ends the session with the reason "signed out", clears the cookie, answers `signedOut` and records one sign-out event, and a later call with the original cookie is answered as signed out; in the second the sign-out answers `notSignedIn`, sends no cookie, and the session is recorded as expired at its idle deadline with one expiry event

#### Scenario: SI19i a stream check reads a session as expired
- **WHEN** with stream batches of unequal size, a stream check reads a session as past its idle deadline while a touch that began before the deadline holds the row uncommitted; the touch commits in the first run and rolls back in the second; in a third run an admin's raise of that person's role holds the row instead of a touch and then commits; in each of these runs the holder ends early enough for the later `whoAmI` lookup to get its lock and re-check in time; a fourth run holds the row past that lookup's lock cutoff, and `whoAmI` answers 503, records nothing, and the console retries it without showing `/sign-in`
- **THEN** in every run the check closes that stream with `AccessRefused(signedOut)` within the usual bound, writes nothing and does not delay the other sessions' verdicts; in the first run the console's `whoAmI` finds the session live with the touch's last use and reopens its stream without showing `/sign-in`; in the second and third runs, where nothing refreshed the last use, `whoAmI`'s lookup records the session as expired at its idle deadline with one expiry event, answers signed out, and the console shows `/sign-in`

#### Scenario: SI19f a sign-out finds its session expired
- **WHEN** a sign-out names the handle of a session that expired by the server clock and that the sweep has not yet seen
- **THEN** it answers `notSignedIn` and sends no cookie, and the session is recorded as ended with the reason "expired" and the time it expired, with no other event

#### Scenario: SI19d a restore cannot make an old handle name a new session
- **WHEN** a browser remembers a sign-out for a session made after a backup, the database is restored from that backup and reset, the test makes the next session's integer id equal the remembered session's id, that browser signs in, and then sends the remembered sign-out and opens a stream with the remembered handle
- **THEN** the sign-out answers `session_changed` in its HTTP 200 reply and ends nothing, the stream open is refused with `authenticationFailed`, and the new session stays live

### Requirement: Sign-out checks the key and origin

Every sign-out, with or without a cookie, SHALL read the key-check row in its transaction and compare the stored key HMAC and console origin with the process's own. On a mismatch, or with no row, it SHALL answer unavailable, change nothing and send no cookie. `signedOut`, `session_changed` and `notSignedIn` SHALL come only from a transaction in which both matched.

#### Scenario: SI19j a sign-out reaches a process on the old secret
- **WHEN** process A is ready with secret K and origin O and process B waits with secret L and origin O; `access end-all-sessions --accept-new-service-secret` records L; B's next read matches while A keeps its earlier verdict, driven by A's injected clock; a person signs in through B as session T; the tab writes `pendingSignOut:<T>` and its first send never reaches a server; and then, before A's next key read, the tab's retry reaches A; a second run makes A's periodic reads fail after the reset, so its verdict stays valid for up to 20 seconds; a control run sends the retry to B
- **THEN** in both runs A answers the sign-out HTTP 503 with no body, sends no cookie, changes nothing and reports not ready from that call on; the tab keeps `pendingSignOut:<T>`, loads nothing under T, and sends no `whoAmI` that could restore T; its next retry, routed to B, answers `signedOut`, ends T and removes the pending key; in the control run B answers `signedOut` on the first retry

### Requirement: A sign-out names its installation

The start that creates the key-check row SHALL write a random, non-secret installation id that no reset changes. `me.whoAmI` and the sign-in replies SHALL return it. A pending sign-out SHALL store it and the sign-out SHALL send it. A server whose id differs SHALL answer `otherInstallation`; a missing or malformed id SHALL get `invalid_input`; neither changes anything or settles the key.

#### Scenario: SI19k another installation on the same origin
- **WHEN** in a real browser installation A on `http://localhost:8082` has live session S, the person signs out, a test proxy holds the request so it never reaches A, A stops, the interactive demo then serves `http://localhost:8082` with its own database and secret and the page loads, and afterwards the demo stops and A starts again; a second run changes the destination between the page load and the send; a control run sends the retry to A
- **THEN** the demo answers `otherInstallation`, sends no cookie and changes nothing; `pendingSignOut:<S>` stays in storage with A's installation id; the page shows `/sign-in` with the not-confirmed note and reads nothing under S; when A serves again, the next retry ends S with `signedOut` and removes the key, and no protected read under S happens at any point; the second run gives the same results; in the control run A answers `signedOut` at once
- **AND** in a further run A returns with the same console origin but on another API port, because its old one is held; the page's next send fails at the transport, the page fetches `/assets/assets/config.json` again, finds A's new API address, sends the sign-out there with A's installation id, and A ends S with `signedOut`; the key stays in storage until that answer
- **AND** in two further runs A's old API port is held by another Correlia process that answers, once with `otherInstallation` and once with HTTP 503; each answer leaves the key, the page fetches `/assets/assets/config.json` again, finds A's new address, and A ends S with `signedOut`
- **AND** in a further run the web listener accepts the first refetch of `/assets/assets/config.json` and never finishes its body; the page aborts that fetch after 5 seconds by the test's clock, keeps the old address and the key, goes on sending the round's other keys, and its next fetch, answered at once, finds A's new address and A ends S; an earlier fetch the test then lets finish late does not change the address
- **AND** a plain reset and a flagged reset of A keep its installation id, which an independent connection reads unchanged
- **AND** sign-outs whose `expectedInstallation` is missing, 31 digits, 33 digits or uppercase, each sent once with a live cookie, once with an expired cookie and once while every write place and lookup place is held by test hooks, all get `invalid_input` (HTTP 400); hooks show no place, connection or session lookup was taken, and the expired session is not yet marked ended
- **AND** in a further run the value of `pendingSignOut:<S>` is damaged before the demo serves the origin and the person has signed in to the demo as session T; the page sends no sign-out for S, a hand-made sign-out for S with no installation id and one with a 31-digit id both get `invalid_input`, T stays live and the demo's cookie stays; S's key stays; when A serves again and its `whoAmI` returns S's handle, the page treats S as signed out, rewrites the key with A's installation id, sends it, and A ends S with `signedOut`

### Requirement: Calls carry the signed-in session handle

A person-rule RPC but `me.whoAmI` SHALL carry the page's session handle in a header, and the wake-up stream SHALL take it as its argument; other rules carry none. On a mismatch with the cookie's session the server SHALL answer as signed out (HTTP 401, or `authenticationFailed` at a stream open), log `session_changed`, and read no data. An RPC without the header SHALL be judged by the cookie alone. After any account change, every tab SHALL drop its data and streams before reading again.

#### Scenario: SI18d a tab whose cookie was replaced
- **WHEN** a second tab is on the code step for an admin from before the first tab signed in, the first tab then shows the incident list for viewer session S, and the second tab enters its code, starting session T
- **THEN** the second tab stays on its code step until its own entry, and the first tab resets on the second tab's storage event, closes its streams and stream connection, shows no data from either person, and loads again from `whoAmI` as the admin; with that event suppressed, its next read gets HTTP 401 and it does the same

#### Scenario: SI18f two tabs, one stream connection and an account switch
- **WHEN** in a real browser, tab B of the built console reaches the code step for admin W, tab A then signs in as viewer V and shows V's lists with both wake-up streams open, tab B enters W's code, and once the server shows both of tab A's wake-up streams open under W's session, the test triggers a wake-up
- **THEN** tab B stays on its code step when A signs in, tab A ends with its streams open under W's handle on a new connection, the wake-up reaches tab A's streams under W, and once tab A first observes the switch (the storage event, a 401 or a stream refused as signed out), no callback of its old generation puts V's data back into either list

#### Scenario: SI18i two sign-ins at once
- **WHEN** tab A signs in as V and tab B as W at the same moment, and the test delivers V's reply first and W's last, then in a second run W's first and V's last
- **THEN** in each run both sessions stay live on the server, the browser keeps the cookie of the last reply, both tabs end showing only that person's lists after asking `whoAmI`, and neither tab shows the other person's data after its reset

#### Scenario: SI18g stream connections and handles
- **WHEN** a test client holds one stream connection upgraded with V's live cookie and another upgraded with W's, and opens the wake-up stream on each with V's handle and with W's handle
- **THEN** V's connection with V's handle opens, W's connection with W's handle opens, and the two mixed opens are refused with `authenticationFailed`, the log naming `session_changed`

#### Scenario: SI18j a missed notification
- **WHEN** in a widget test tab A shows V's lists, its fake storage drops the event of tab B's sign-in as W, an incident read of A's old generation is delayed, a wake-up for A's old stream is queued, and A's next alert read is then answered HTTP 401
- **THEN** until that 401 A may still show the V data it already held, and the read that gets the 401 carries V's handle and is answered before any data is read under W's session; at the 401 it clears both lists, and neither the delayed read's reply nor the queued wake-up puts V's data back or starts a read

#### Scenario: SI18h a late reply for the old account
- **WHEN** tab A's incident read for V is delayed until after tab A has reset for W
- **THEN** the late reply is dropped and its data never appears

#### Scenario: SI18e Back after sign-out
- **WHEN** a person signs out and presses the browser's Back button
- **THEN** the sign-in page is shown, and no list data from before the sign-out appears

### Requirement: Ending the current session through the API

When `sessions.end` names the caller's current session, it SHALL end it as a sign-out does: one access event, a clearing cookie in the reply, the session's streams closed, and later calls with that cookie answered as signed out. It SHALL NOT void the person's unused sign-in code. A repeat with that cookie SHALL get HTTP 401 and record no event.

#### Scenario: SI22c a person ends their current session
- **WHEN** a person signed in as S, with a wake-up stream open and an unused sign-in code, calls `sessions.end` naming S, and then calls it again with the same cookie
- **THEN** the first call answers HTTP 200 with `SessionEnded(current: true)`, ends S with the reason "signed out" and records one access event, its reply clears the cookie, the stream closes, and the next list read is answered as signed out; the second call gets HTTP 401 and records no event; the unused code still signs the person in

### Requirement: People manage their own sessions

A person SHALL list their live sessions (browser, sign-in, last use, which is current) and end one, or all but the current one, never another person's. Ending SHALL recheck the caller's session under the person lock: if it ended while the call waited and the call got its lock in time to re-check, HTTP 401; if it does not get its lock in time, or the deadline passes before `COMMIT` is sent, HTTP 503; both change nothing. A 503 after `COMMIT` is sent MAY leave the endings committed.

#### Scenario: SI20 end another browser
- **WHEN** a person signed in from two browsers ends the other one from the first
- **THEN** the call answers HTTP 200 with `SessionEnded(current: false)` and no `Set-Cookie` header, the other browser's next call is answered as signed out and the first one keeps working

#### Scenario: SI21 end all others
- **WHEN** a person with three sessions ends all others
- **THEN** only the current session works

#### Scenario: SI20b the browser label is derived
- **WHEN** a person signs in with a `User-Agent` that names Firefox on Linux and also carries the sentinel `zq-sentinel-7781`, and again with a header that names no known browser
- **THEN** `sessions.listMine` labels the sessions "Firefox on Linux" and "Other on Other", and the sentinel appears in no answer, log line or error

#### Scenario: SI22b the caller's session ends while the call waits
- **WHEN** a person's live session passes dispatch for `sessions.end` naming another of their sessions, and in a second run for `sessions.endAllOthers`, and a test barrier holds the call before the person lock while an admin's end of that person's sessions commits, then releases it so it gets its lock in time (design D28)
- **THEN** each call answers HTTP 401, sends no cookie, and ends no session beyond what the admin ended; the access log holds one ended-session event for each of the person's sessions, naming that session and the admin's reason, and none from the waiting call

#### Scenario: SI22 someone else's session
- **WHEN** a person names a session that belongs to another person, or one that does not exist
- **THEN** the call is refused with `not_found` and nothing ends

### Requirement: Admins end a person's sessions

An admin SHALL end all sessions of another person at once, which SHALL also void that person's pending code. Any session that ends SHALL be refused on its next call, and an open stream of that session SHALL close within 30 seconds.

#### Scenario: SI23 an admin ends a person's sessions
- **WHEN** an admin ends all sessions of an operator who has an open wake-up stream and a live code that someone else has read
- **THEN** the operator's next call is answered as signed out, the stream closes with `AccessRefused(signedOut)` within 30 seconds, and the code is refused

#### Scenario: SI23b ending sessions races a code entry
- **WHEN** on independent connections an admin ends an operator's sessions while a correct code entry for that operator runs; in the first run the entry commits first and early enough for the end to get its locks in time; in the second the end commits first and early enough for the entry to get its lock in time; in the third the entry holds the person row past the end's lock cutoff; in the fourth the end holds it past the entry's
- **THEN** in the first run the entry's new session is ended too; in the second the entry is refused with `code_refused`, charged as a failed entry; in both no live session remains; in the third `people.endSessions` answers 503 and changes nothing, the entry's session stays live, and the admin's retry ends it; in the fourth the entry answers `code_refused`, uncharged, as an unknown address would (D5), changes nothing, and the end commits

#### Scenario: SI24 a non-admin tries
- **WHEN** an operator asks to end another person's sessions
- **THEN** the call is refused as forbidden, nothing ends, and the operator's session records no use, because the rule refused it

#### Scenario: SI24b an admin targets their own ID
- **WHEN** an admin with two live sessions and an open stream asks to end the sessions of their own person ID
- **THEN** the call is refused with `own_account`, both sessions and the stream stay open, the access log holds no event for it, and the admin's last use is recorded as for any allowed call

### Requirement: Secrets stay out of logs and pages

Codes, tokens, session secrets, cookies and passwords, including the service secret, SHALL NOT appear in any log, error, access event, ledger entry or response that Correlia generates, except in four outputs: the code mail, the sign-in reply's cookie, the token command's output, and a native start's token line when printing is on. Startup, shutdown, mail and access failures SHALL be logged by class and a fixed message. Session logging SHALL be off for sign-in and first-admin methods.

#### Scenario: SI25 secrets do not leak
- **WHEN** a test gives the code, token, session secret, mail password, service secret and inbox password distinct sentinel values, runs every sign-in, first-admin, session and people call, including successful and refused admin calls, a code in a query string, malformed bodies, a malformed request target and headers holding sentinels, a rejected machine credential, a failed mail send, a database error, a startup that fails on a bad mail setting, a shutdown that fails with queued mail and each command, with session and query logging on, and searches the server's and the commands' output, stored session and query logs, the catcher's log, access events and every response body and header
- **THEN** the token appears only in its start line and the token command's output, the code only in its mail, the session secret only in the sign-in reply's `Set-Cookie`, and no other sentinel appears; no stored session log exists for any sign-in, first-admin, identity, session or people call, while a signed-in alert console call made as a control in the same run is stored, so the search is shown to read the stored logs

#### Scenario: SI25b child-server tests print no token
- **WHEN** the ordinary child-server tests start servers with no admin
- **THEN** their output files hold no first-admin token, and only the one isolated test that checks the start line turns printing on; that test deletes its output file when it ends, pass or fail, and its failure message does not quote the output; every other test that checks which process printed a token reads an injected output sink in process, or compares the persisted generation and writer id

#### Scenario: SI26 a malformed cookie is not echoed
- **WHEN** a call carries a malformed cookie
- **THEN** the signed-out refusal does not contain the cookie's value

### Requirement: Codes need the service secret

Every api or all process and every `access` command SHALL refuse to run without a service secret of at least 32 characters, read as Serverpod reads it, naming the key, not the value. Each command SHALL refuse a key that differs from the recorded key check, except `access end-all-sessions --accept-new-service-secret`, which SHALL accept it and record the new check.

#### Scenario: SI28 a missing or short secret
- **WHEN** an api process starts in test mode with no service secret, and again with one of 31 characters
- **THEN** each start fails before the listeners open, names `serviceSecret`, and prints no value

#### Scenario: SI28b two processes with different secrets
- **WHEN** an api process has started with one service secret and a second api process starts on the same database with another
- **THEN** the second never reports ready, answers a code request with HTTP 503 and a dead-letter machine call with `operator_access_denied`, logs the key check once without a value, and the first keeps verifying its codes

#### Scenario: SI28d the secret from several sources
- **WHEN** the passwords file, `SERVERPOD_SERVICE_SECRET` and `SERVERPOD_PASSWORD_serviceSecret` hold three different secrets, the key-check row was recorded beforehand from one of them chosen by the test, and an api process and the invite command run with all three set; the test repeats this once for each of the three as the recorded one
- **THEN** in exactly one of the three runs the process becomes ready and the invite is accepted, and that run's recorded secret is the one Serverpod's own loader returns when the test calls it directly with the same inputs; in the other two runs the process stays not ready and the invite exits 1

#### Scenario: SI28e a reset with another secret
- **WHEN** `access end-all-sessions` runs without the flag, `access invite` runs, and `access first-admin-token` runs, each with a secret that differs from the key check
- **THEN** each changes nothing, names the key check without a value, and exits with status 1

#### Scenario: SI28c changing the secret
- **WHEN** a native development install with its embedded database and a second api process, with its web server off, runs, the secret is changed in the passwords file, both processes restart and wait as not ready, and `access end-all-sessions --accept-new-service-secret` runs once
- **THEN** with the bootstrap lock and the guard free, both become ready within 17 seconds of the reset by the process clock, after their first matching read and their setup, earlier sessions and codes no longer work, and a new code signs in

#### Scenario: SI28f a code entry inside the check interval
- **WHEN** a process with the old secret is still ready when the flagged reset commits, and a person enters a code on it before its next 10-second check
- **THEN** the entry is answered HTTP 503 by its first, lock-free key read, before any address lookup, and no session starts

### Requirement: The key check is created once and replaced only by the flagged reset

Only an api or all process start SHALL create the key-check row. Only the flagged reset SHALL replace its HMAC; every reset that finds it SHALL raise its rotation by 1. Without a row, both resets SHALL end what exists, record their event and write no row, and other commands SHALL exit 1; on a pre-account database the reset SHALL end nothing, exit 0. Row creation, setup, both resets and the token command SHALL first take one fixed advisory lock, so a reset and a first start are serial.

#### Scenario: SI28j commands before the first start
- **WHEN** migrations have added the people tables but no api process has started, and `access end-all-sessions` runs with and without the flag, then `access invite` and `access first-admin-token` run, and then an api process starts
- **THEN** both resets exit 0, leave no key-check row and each record one reset access event naming zero sessions ended, the invite and the token command exit 1 saying no key check exists yet and record nothing, and the api process creates the row with its own key

#### Scenario: SI28l a reset races the first start
- **WHEN** on a migrated database with no guard row, on independent connections, each reset form runs in its own run: in the first ordering a barrier holds the reset just after it found no guard while an api process starts, a person tries to claim the first admin while the start is still blocked, and, after the start reports ready, makes the first admin; in the second the start's row-creating step holds a barrier after it inserted the rows and before it commits while the reset starts, and a second barrier holds the start's setup until the reset has committed
- **THEN** in the first ordering the start waits on the bootstrap lock until the reset commits, the reset records one event naming zero sessions ended and no key-check row, the claim attempted while the start is blocked gets the not-ready answer, then the start creates the rows, its setup writes a token, and the first admin made after readiness keeps a live session; in the second the reset waits until the row creation commits, then finds the rows, raises the rotation from 1 to 2, records its event and finds no token, claim or session, and only then does setup run and write the first token under rotation 2; in both runs `pg_locks` shows the waiter on the advisory lock, and the rotation, token, claim, sessions and events match that one serial order

#### Scenario: SI28k only the flagged reset replaces the row
- **WHEN** the row holds key K, an api process starts with key L, and then the flagged reset runs with L
- **THEN** the process waits as not ready and leaves the row as K; the reset replaces it with L and the process then becomes ready

### Requirement: One console origin per installation

The api or all start that creates the key-check row SHALL record its configured console origin in it. Every api or all process SHALL compare its origin at every key read and in every query that accepts a session, and treat a mismatch as a key mismatch: not ready, calls refused, no session accepted. Every command SHALL exit 1 on a mismatch, except `access end-all-sessions --accept-new-console-origin`, which SHALL end every session, void codes and the claim, and record its own origin.

#### Scenario: SI29 first starts that disagree
- **WHEN** two api processes with the same secret start at once on an empty migrated database, one configured with `http://localhost:8082` and serving web port 8082, the other configured with `http://localhost:9082` and its web server off
- **THEN** one key-check row exists holding the origin of the start whose insert won; that process becomes ready; the other reports not ready naming the console origin check, refuses every call, and logs once naming both origins

#### Scenario: SI29g a late matching read cannot restore readiness
- **WHEN** a ready process starts a periodic key read whose snapshot sees the old key and origin, a test barrier holds its result, a reset then commits, in one run a flagged reset changing the key and in another an origin-only reset recording another origin, a code request in the first run and a sign-out in the second observes the mismatch, the barrier then releases the earlier read's matching result, and a machine-credential call and a local-tool call arrive
- **THEN** the process stays not ready, both calls are refused as in a key mismatch, and a hook shows the late result was discarded; once the process restarts with the new key or origin, or the reset is undone by another that records its values, only a read that started after the mismatch makes it ready, and then both calls succeed

#### Scenario: SI29f reset flags against each mismatch
- **WHEN** the key-check row holds key K, origin O and rotation 4, and `access end-all-sessions` runs in turn with: key L and origin O with no flag, then with only `--accept-new-console-origin`; key K and origin P with no flag, then with only `--accept-new-service-secret`; key L and origin P with each single flag and then both; key K and origin O with both flags; and, on a migrated database with no row, with each flag form
- **THEN** every run whose mismatch its flags do not accept exits 1 and leaves the row, the sessions, the codes, the claim, the token and the access log unchanged; the run with both flags against L and P records L and P, raises the rotation to 5 and voids the token; the run with both flags against K and O keeps K and O, raises the rotation and voids the token; and each run without a row ends whatever exists, writes no row and exits 0

#### Scenario: SI29b a process that disagrees with an existing installation
- **WHEN** an installation records `http://localhost:8082`, a person is signed in as session S through it, and a second api process with the same secret and database starts configured with `http://localhost:9082` and its web server off, and a test page served by the test itself on port 9082, as in CS9n, sends S's cookie to the second process's API
- **THEN** the second process stays not ready and answers every RPC and stream with the refusal of a key mismatch, reading no session; the first process keeps serving S

#### Scenario: SI29c a restart on another port while a sign-out is pending
- **WHEN** in a real browser a tab on `http://localhost:8082` holds live session S and writes `pendingSignOut:<S>`, its request never reaches the server and the tab closes; the only api process then restarts configured with `http://localhost:9082`, and a tab on port 9082 loads the console; then the operator runs `access end-all-sessions --accept-new-console-origin` with the new configuration
- **THEN** before the reset the process is not ready, the tab on port 9082 reads no protected data and S is not used; the reset ends S and every other session, voids codes and the claim, records `http://localhost:9082` and one access event; the process then becomes ready, and the tab must sign in again

#### Scenario: SI29d processes that agree
- **WHEN** two api processes with the same secret and the same configured origin serve one installation, the first serving the console's web port and the second with its web server off, and a person signs in through one and reads through the other
- **THEN** both are ready, both serve the session, and nothing is refused; a plain `access end-all-sessions` and the invite command run with that origin succeed, and run with another origin they exit 1 and change nothing

#### Scenario: SI29e an old-origin process between its checks
- **WHEN** process A, configured with `http://localhost:8082` and its web server off, has a matching verdict, process B with `http://localhost:9082` and serving web port 9082 waits as not ready, an origin-only reset commits recording `http://localhost:9082`, B's next read matches, a person signs in through B as session T, a tab on port 9082 writes `pendingSignOut:<T>` and its request never reaches the server, and then, before A's next key read, a test page served by the test itself on port 8082, as in CS9n, sends T's cookie to A's API for a list read, a stream open and a sign-out; a second run makes A's periodic reads fail after the reset, so its last verdict stays valid for up to 20 seconds
- **THEN** in both runs each of A's calls gets the unavailable answer of a key mismatch, reads no incident data, records no use and leaves T live; A reports not ready from that call on; and T is ended only by the sign-out sent from port 9082
- **AND** each of the four paths, a list read, a stream open, a sign-out and a stream-check batch, runs in its own run with fresh processes, with A's matching verdict kept by its injected clock until that path reads the key-check row, so no earlier call or periodic read sees the mismatch first; for the batch, which T cannot serve because T is made after the reset, a separate session S signs in through A before the reset, opens a stream on A and passes one batch check, and a test hook then commits the origin-only reset, which also ends S, after the next tick's key read and before its batch query, as MA20g does for a key change; in each run a test hook records which stage refused (the lookup, the stream open, the sign-out transaction or the batch query), and the batch run ends S's stream with `AccessUnavailable(starting)` from the batch query, not `AccessRefused(signedOut)`, although S is also ended

### Requirement: Every process keeps checking the service key

Each api or all process SHALL read the key check before it first reports ready and then every 10 seconds, on a connection of its own, before that tick's stream checks. A verdict SHALL be valid for 20 seconds from its read's start. Without a valid matching verdict the process SHALL report not ready, refuse every RPC and stream method and end its streams. A matching read SHALL make it ready once first-admin setup is done for the rotation that read shows.

#### Scenario: SI28g a quiet process across a rotation
- **WHEN** an api process with the old secret has no open stream and receives no code request, and the flagged reset then commits a new key check from another process
- **THEN** within 12 seconds by the process clock its health endpoints report not ready, a viewer's read answers HTTP 503, a dead-letter call answers `operator_access_denied`, and an `access invite` with the old secret exits 1; after a restart with the new secret and with the bootstrap lock and the guard free, it becomes ready once its first read and its setup commit, within 7 seconds of that read's start

#### Scenario: SI28h key-check reads fail
- **WHEN** an admin exists, a ready process's key-check read succeeds at second 0, the flagged reset commits a new key at second 1, and the process's key-check reads then fail while its other database work keeps succeeding
- **THEN** it refuses every call by second 20 by the process clock and reports not ready; when its reads succeed again after a second flagged reset has recorded its own key, it is ready, without a restart, within 2 seconds of the start of the first matching read

#### Scenario: SI28i key checks while stream checks are busy
- **WHEN** a process holds 2,000 open streams whose two check batches each take the stream-check connection for 2 seconds in every tick, and the flagged reset commits a new key
- **THEN** the process still refuses calls within 12 seconds of the commit, because the key check runs first on its own connection

### Requirement: Secrets in the console

A typed code SHALL live only in page memory while its step is shown. A typed first-admin token SHALL live only in page memory from its step until the claim succeeds, its token is refused, or the page is left or reloaded. Neither SHALL enter the address bar, browser storage or history. The session secret SHALL never be readable by page script.

#### Scenario: SI27 typed secrets are not kept
- **WHEN** a person types a token and a code, signs in, and the test then reads the address bar history and browser storage, and runs a page script that reads the cookies
- **THEN** none holds the token, the code or the session secret

#### Scenario: SI27c where typed secrets may live and when they go
- **WHEN** a browser test records every request through the browser's network instrumentation while a person types a token and a code, submits each, has one code refused, reloads, navigates away and back, and signs in; and a widget test drives the same pages and reads each field's controller after each of those steps and after the page is disposed
- **THEN** the token and the code appear only in the request bodies of their own submit calls, never in a URL, header, history state or browser storage; the code field is empty after each answer to its submit; the token field is empty after sign-in, after a refused or expired token, after navigation away and after a reload; and, in the widget test, which alone reads controllers, each code and token controller is empty after those steps and disposed when its page is disposed, so no controller holds either value afterwards

#### Scenario: SI27b reloading the first-admin page
- **WHEN** a person enters the token, reaches the code step and reloads the page
- **THEN** the page starts again at the token step with an empty field
