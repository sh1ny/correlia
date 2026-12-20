# method-access

## Purpose

Decides, for every RPC and stream method, who may call it, and refuses any call the access table does not allow before the method body runs.

## ADDED Requirements

### Requirement: Every method declares who may call it

Each RPC and stream method SHALL have one entry in a single access table, naming one rule: `public`, `signOut`, `signedIn`, `viewer`, `operator`, `admin`, `personOrMachine(operator, incident)`, `machine(deadLetter)` or `localTool`. The server SHALL apply the table when it dispatches a call, before the method body runs. A method with no entry SHALL be refused as forbidden once the earlier steps of the call's order pass, and its body SHALL NOT run.

#### Scenario: MA1 the access test covers the generated protocol
- **WHEN** the access test starts the server from its real entry point and calls every method of the generated protocol, as the generated client does, with no session, as a viewer, an operator and an admin, with an incident machine credential, with a dead-letter machine credential, and on a worker process, opening each stream through its generated method with the session's handle, and with a well-formed handle that matches no session when there is no session or the caller is a machine, and compares each answer with a fixture table kept apart from the server's access table
- **THEN** every answer matches the fixture, each allowed stream delivers one wake-up the test triggers, and the test fails if the generated protocol has a method the fixture lacks, or the fixture names a method that does not exist; the method list comes from the generated client and endpoint files, the fixture's roles and refusals are written out in the test's own files and never read from the production access table or `AccessCheck`, and because the calls go over HTTP to the real entry point, not through `withServerpod`'s directly built `Endpoints()`, a test hook confirms that the guarded dispatch answered each call

#### Scenario: MA1b the access test covers the exceptional cases
- **WHEN** the access test repeats one method of each rule, including sign-out, through the real entry point before startup finishes, with the session lookup failing, with a stored role that is not a known role, with an incident or dead-letter machine header and a cookie together, with and without an allowed `Origin`, with a `Correlia-Session` header naming another session, and with no machine credential file configured, opens the wake-up stream on a worker, and the check's own rule test judges every rule, including one no method uses yet, such as the standalone `operator` rule
- **THEN** every answer matches the fixture's row for that case; a signed-out RPC and an RPC whose handle names another session both get HTTP 401 with no body and differ only in the log's reason, an unavailable RPC gets HTTP 503 with no body, and the worker's stream open is answered `endpointNotFound`

#### Scenario: MA2 a new method without an entry is refused
- **WHEN** a test server registers one RPC method and one stream method that have no entry in the access table, each of whose bodies writes its own marker row, and a caller without a session, an admin and an incident machine each call the RPC and open the stream
- **THEN** every RPC call gets HTTP 403 with no body, every stream open is answered `authorizationDeclined`, and neither marker row exists

#### Scenario: MA2b a method without an entry before startup and on a worker
- **WHEN** an admin calls the unlisted RPC on an api process before startup finishes, and on a worker; an incident machine calls it with a malformed `Authorization` header; and the test server also registers an unlisted method on the `incidentOperator` endpoint, which a caller with a malformed `Authorization` header, a valid incident machine and a caller with no header each call
- **THEN** the first gets HTTP 503, the second HTTP 404, the unlisted `incidentOperator` method with a malformed header the filter's HTTP 400 with `operator_access_denied`, and every other call HTTP 403, not `operator_access_denied`, and no marker row exists

### Requirement: What each rule allows

`public` and `signOut` SHALL allow anyone; `signOut` ends only the session that sign-in-sessions names. `signedIn` SHALL allow any signed-in person; `viewer`, `operator` and `admin` one with at least that role. `personOrMachine(operator, incident)` SHALL allow an operator or admin, or a machine with an incident credential; `machine(deadLetter)` only a machine with a dead-letter credential. `localTool` follows the local rule below; an allowed call still passes the method's own checks.

#### Scenario: MA15 a rule is met or not
- **WHEN** a viewer, an operator, an admin and an incident machine each call a `viewer` method, an `admin` method and a `personOrMachine(operator, incident)` method
- **THEN** the `viewer` method answers the three people and refuses the machine, the `admin` method answers only the admin, and the third answers the operator, the admin and the machine

### Requirement: Rules of the existing methods

The console reads `alertConsole.snapshot`, `feed` and `wakeUps`, `incidentConsole.snapshot`, `feed`, `members` and `refresh`, and `icinga2Stream.status` SHALL be `viewer`. The eight `incidentOperator` methods SHALL be `personOrMachine(operator, incident)`. The four `deadLetter` methods SHALL be `machine(deadLetter)`. `mappingPreview.preview` and `ruleSimulator.simulate` SHALL be `localTool`.

#### Scenario: MA16 the existing reads need a viewer
- **WHEN** the alert list, the incident list and the Icinga2 status are read without a session and then as a viewer
- **THEN** the reads without a session get HTTP 401 and the viewer's reads succeed

### Requirement: Rules of the new methods

`signIn.requestCode`, `signIn.enterCode`, `firstAdmin.requestCode` and `firstAdmin.enterCode` SHALL be `public`, and no other method SHALL be. `signIn.signOut` SHALL be `signOut`. `me.whoAmI`, `sessions.listMine`, `sessions.end` and `sessions.endAllOthers` SHALL be `signedIn`. `people.list`, `people.invite`, `people.changeRole`, `people.remove` and `people.endSessions` SHALL be `admin`.

#### Scenario: MA17 sign-in needs no session and people need an admin
- **WHEN** a caller without a session asks for a sign-in code and lists people, and an operator lists people
- **THEN** the code request gets the usual answer, the list without a session gets HTTP 401, and the operator's list gets HTTP 403

### Requirement: Calls are judged in one order

Every call SHALL be judged in this order, the first refusing step answering: a CORS preflight gets Serverpod's HTTP 200 first; then the Host and Origin rules; the method and query checks; on `incidentOperator` paths, the incident header check; body decoding, where the framework's HTTP 400 refuses malformed or wrongly typed arguments; the process role; startup; the credential; the rule; the method's input checks. A refusal SHALL hold no data and SHALL NOT say whether a named object exists.

#### Scenario: MA3b requests that fail two stages
- **WHEN** an api process receives a request with a foreign Host and malformed JSON, one with an unlisted Origin and a malformed bearer credential, a GET with a code on a sign-in path from an allowed Host and Origin, an allowed POST to a sign-in path with a forbidden query parameter and a malformed body, and an allowed request whose argument has the wrong JSON type
- **THEN** they get, in that order, an empty 403, an empty 403, 405, an empty 400 before decoding, and the framework's 400 holding no data; none reads a session or logs the body, query or headers

#### Scenario: MA3c the incident header filter across bodies, methods and credentials
- **WHEN** allowed POSTs reach a listed `incidentOperator` method and an unlisted method under that endpoint, each with a malformed JSON body and with a valid body, crossed with an absent, a well-formed bearer, a repeated and a malformed `Authorization` header, and the unlisted method also names itself in the body rather than the path; and the listed method with a valid body is sent, without an `Authorization` header, with no cookie, a malformed cookie, a well-formed cookie that names no session, a live viewer's cookie and a live operator's cookie, and, with a valid incident machine credential and with an unknown well-formed bearer, each with no cookie, a viewer's cookie and an operator's cookie
- **THEN** every request with a repeated or malformed header gets HTTP 400 with the typed `operator_access_denied` whatever its body or method, and never started decoding; with an absent or well-formed header, a malformed body gets the framework's data-free 400, stopped in the decoder and looked up no session; the unlisted method with a valid body was decoded and refused with HTTP 403 at the rule step with no session lookup; on the person path, no cookie and a malformed cookie get HTTP 401 with no database read, the cookie that names no session gets HTTP 401 after a session lookup that found nothing, the viewer gets HTTP 403 after the lookup of the session and its person, and the operator's call runs the method body once; on the machine path no request reads a session or person whatever cookie it carries, the valid credential runs the method body once as the same machine in all three cookie cases, and the unknown bearer gets `operator_access_denied`; test hooks record the last stage each request reached, and no access-refused request ran a method body

#### Scenario: MA3 SEC-4 a viewer calls an operator action
- **WHEN** a signed-in viewer acknowledges an existing incident, and also acknowledges an incident ID that does not exist
- **THEN** both calls are answered with HTTP 403 and identical bodies, and the incident, its ledger and its outputs do not change

#### Scenario: MA4 no session
- **WHEN** a call without a session reads the incident list with a malformed cursor
- **THEN** it is answered with HTTP 401 rather than `invalid_input`, and no incident, alert or feed row is read

#### Scenario: MA4d a stale handle is judged before the role
- **WHEN** an admin's tab still holds the admin's handle while the browser's cookie belongs to a viewer's live session, and the tab calls `people.list`
- **THEN** the call gets HTTP 401, not 403, the log names `session_changed`, and the method's own people query never runs; only the authentication lookup has read the session and its person

#### Scenario: MA4f a stale handle on an operator action
- **WHEN** an operator's tab still holds operator O's handle while the browser's cookie belongs to operator P's live session, and the tab acknowledges an open incident through `incidentOperator.acknowledge` without an `Authorization` header
- **THEN** the call gets HTTP 401, the incident stays unacknowledged, no receipt or ledger entry names O or P, and the log names `session_changed`

### Requirement: Only person rules and sign-out read the session

The server SHALL read a session only for a person rule, sign-out, or `personOrMachine` without an `Authorization` header, on a ready api or all process, so a failed lookup cannot change a machine, local or public answer; sign-out SHALL read it only after its arguments pass. The header's presence SHALL choose the path first: `personOrMachine` takes the machine path; person rules answer 401 and sign-out `notSignedIn`, reading no cookie; machine rules read only it; public and local rules ignore it.

#### Scenario: MA19 a failing lookup leaves other rules alone
- **WHEN** every session lookup fails, and a valid incident machine acknowledges an incident, the simulator is called from loopback in development, and a caller asks for a sign-in code, each also sending a valid cookie
- **THEN** the acknowledgement and the simulation succeed, the code request gets its usual answer, and a viewer's list read and a sign-out get HTTP 503

### Requirement: Process role and startup

On a worker process, `public`, `signOut` and person-rule methods, and `personOrMachine` methods without an `Authorization` header, SHALL be refused as not found; on an api or all process before startup finishes, as unavailable; both before any session is read. Machine rules SHALL keep answering `operator_access_denied` on a worker, before startup finishes and without a configured credential file; local tools SHALL keep the console access error.

#### Scenario: MA4b calls before startup finishes
- **WHEN** a person with a valid cookie lists incidents and opens the wake-up stream, and a caller asks for a sign-in code, while an api process has opened its listeners but not finished startup, and an incident machine acknowledges an incident on the same process
- **THEN** the list read and the code request get HTTP 503 with no body; the stream opens and then ends at once with `AccessUnavailable(starting)`; no session's last use changes and no code is made; and the machine call gets `operator_access_denied`; once startup finishes, the same client, without a restart, lists incidents and receives a wake-up on a newly opened stream

#### Scenario: MA4c a person on a worker
- **WHEN** a signed-in viewer reads the alert list, opens the wake-up stream and asks for a sign-in code on a worker process, each with an `Origin` that no list names, and then sends the same read to an api process, once with that `Origin` and once with a listed one
- **THEN** on the worker the read and the code request get HTTP 404 with no body, the stream open is answered `endpointNotFound`, no session's last use changes, and no code is made; on the api process the read with the unlisted `Origin` gets HTTP 403 and the one with the listed `Origin` succeeds

#### Scenario: MA4e the worker's own filter
- **WHEN** a worker receives a read with two `Origin` headers, a read with a `Host` that is not a loopback name, and a dead-letter machine call with a valid credential and an unlisted `Origin`; and the Insights listener receives a request with a foreign `Host`, once with the valid service secret and once with a wrong one, each also carrying a viewer's live session cookie
- **THEN** the first two get HTTP 403 with an empty body; the machine call gets `operator_access_denied`, as every machine rule does on a worker; Insights answers the request with the valid secret and refuses the one with the wrong secret, exactly as it does without the cookie, records no use of the viewer's session, and its listener's bound address is loopback

### Requirement: How a refusal looks on each transport

A person-rule or public refusal SHALL answer: no session, an ended session or a changed session gives HTTP 401, `authenticationFailed` at open, or `AccessRefused(signedOut)` on an open stream; a wrong or unknown stored role gives HTTP 403, `authorizationDeclined`, or `AccessRefused(forbidden)`; a worker gives HTTP 404 or `endpointNotFound`; startup, a service key mismatch, a failed or busy lookup or a full stream limit gives HTTP 503, or a stream that ends at once with `AccessUnavailable`.

#### Scenario: MA18 each transport's refusal
- **WHEN** a viewer calls an admin RPC, a caller without a cookie opens the wake-up stream, and a viewer holds the wake-up stream open while an admin ends that viewer's sessions
- **THEN** the RPC gets HTTP 403, the open is answered `authenticationFailed`, and the open stream closes with `AccessRefused(signedOut)`

#### Scenario: MA18b a rule that stops allowing an open stream
- **WHEN** an operator holds the wake-up stream open on a test server, and the test changes that method's rule to `admin`
- **THEN** the stream closes with `AccessRefused(forbidden)` after its next check

#### Scenario: MA18c a stored role that is not a role
- **WHEN** a person row's role is changed in the database to a value that is not viewer, operator or admin, and that person reads the alert list, opens the wake-up stream and acknowledges an incident without a machine header, and an incident machine acknowledges an incident and a dead-letter machine lists failures, each with that person's cookie also attached
- **THEN** the read and the person's acknowledgement get HTTP 403, the open is answered `authorizationDeclined`, both machine calls succeed, and the log names the person id once with no address

#### Scenario: MA18d machines do not depend on a failing lookup
- **WHEN** every session lookup fails, a viewer with a valid role reads the alert list, and an incident machine and a dead-letter machine call their methods with that viewer's cookie attached
- **THEN** the viewer's read gets HTTP 503, and both machine calls succeed

### Requirement: One check takes the caller, the action and the resource

Every rule but `public` and `signOut` SHALL be decided by one check of caller, action and resource, giving refused, or allowed with a scope that incident-family code applies. Production SHALL build only `all`, which answers as without a scope, and `none`, which empties lists and makes named objects and actions not found. Under another scope, reads SHALL answer as under `none`, and an action SHALL run normally only if it and its stored result name covered incidents. Other families are unscoped.

#### Scenario: MA5 a check that refuses everything
- **WHEN** a test server replaces the check with one that refuses every caller, and an admin calls every method except the four `public` ones and sign-out, an incident machine and a dead-letter machine call their methods, and the simulator is called from loopback in development
- **THEN** every call is refused, and no incident, alert, dead letter, note, person or session changes, including the session's last use

#### Scenario: MA5b a check that allows nothing in scope
- **WHEN** a test server replaces the check with one that allows every caller with the scope `none`, and an admin calls every reader and writer of the incident family through its method: the incident and alert lists and their counts and pages, an incident's members and notes, a safety refresh, a feed read, and each operator action on an existing incident, with an incident machine doing the same through its methods
- **THEN** every list and page is empty with zero counts, the feed read returns no entries, every named incident, alert or note and every operator action is refused with `not_found`, and the people list, the admin's own sessions and the dead-letter list still answer as without a scope

#### Scenario: MA5e a reused request id across methods
- **WHEN** a test check double gives a set scope holding incident A but not B, the actor's committed merge of A into B is stored under request id R, and the actor then acknowledges A with request id R by the three paths of MA5c (first lookup, lookup after a full storage sample, reservation conflict)
- **THEN** each path answers `not_found` before any request-hash comparison, none returns B's id or `idempotency_conflict`, and a test hook shows each path was reached

#### Scenario: MA5d a partial scope fails closed
- **WHEN** a test check double gives a set scope holding incident A but not incident B, A is linked to B, alert X is a member of both, and an operator calls the incident and alert snapshots and feeds, `members`, `refresh` and `listNotes` for A and for B, then acknowledges A, and acknowledges B once with storage under pressure and once without
- **THEN** in the serialized answers every list and feed is empty with zero counts, `members`, `refresh` and `listNotes` answer `not_found` for A and for B before reading a page, and no read answer or refusal carries the id of A, B or X; the acknowledgement of A succeeds with its usual result, which names A and its new version; both acknowledgements of B answer `not_found`; and `hasRules` is the same as with the scope `all`

#### Scenario: MA5c a replayed result outside the scope
- **WHEN** on a test server whose check is a test double that gives a fixed set scope holding a split's source S but not its new incident N, an operator's split request reaches the stored receipt by three separate fixtures: a resend after the first request committed (the first lookup); a request whose first lookup misses while an independent writer commits the same actor's receipt before the storage sample (the lookup after the sample, as in IO4d); and a duplicate that meets a pending reservation, which then commits (the insert conflict, as in IO4e); each with the same inputs and with changed inputs
- **THEN** every such request is refused with `not_found` on each of the three paths, none returns N's id or `idempotency_conflict`, and a test hook shows each path was the one reached; merge, link and note requests whose scope leaves out one of their named incidents are refused with `not_found` before any receipt lookup (IO4f)

#### Scenario: MA6 a machine credential is not a session
- **WHEN** a call carries a valid incident machine credential and no session, and reads the people list
- **THEN** it is answered with HTTP 401, because a machine credential never signs a person in

### Requirement: Streams stay checked while open

A stream SHALL be checked at open, on each 10-s tick after it registers (first read ≤ 19.25 s after the opening read began, then ≤ 14.25 s apart), and at once when this process changes its session. An event, even a paused one, SHALL go out only while the last allowing read began under 20 s ago; no older verdict replaces a newer. A refusal SHALL close it with `AccessRefused`; 25 s without an allowing verdict, `AccessUnavailable(busy)`; a lost key verdict, `AccessUnavailable(starting)`.

#### Scenario: MA7 a stream outlives its session
- **WHEN** a viewer's wake-up stream is open on one process, and the viewer signs out in another tab served by another process
- **THEN** the stream sends no wake-up once a check has seen the sign-out, and closes with `AccessRefused(signedOut)` within 30 seconds of the sign-out by the process clock

#### Scenario: MA7b checks fail
- **WHEN** a viewer's wake-up stream is open and every stream check fails with a database error from then on, and in a second run the stream checks keep succeeding while every key-check read fails
- **THEN** in the first run the stream sends no wake-up once 20 seconds have passed since the last allowing check started, and closes with `AccessUnavailable(busy)` within 25 seconds of it; in the second it closes with `AccessUnavailable(starting)` 20 seconds after the start of the last successful key read; and in a third run, where stream checks and key-check reads fail together, it closes with `AccessUnavailable(starting)`

#### Scenario: MA7f unequal batches do not stop a healthy stream
- **WHEN** a process holds 2,000 streams of 2,000 sessions in two batches, one session moves from the first batch to the second between ticks, and the test makes the key check and the first batch take nothing in one tick and their full 2 seconds each in the next, with every read succeeding
- **THEN** that session's consecutive check reads start at most 14.25 seconds apart by the process clock, its stream delivers every coalesced wake-up, and no stream is closed

#### Scenario: MA7g a stream registers just after a tick picked its sessions
- **WHEN** on an injected process clock with time 0 at the start of a new stream's opening session read, a process holds 1,500 streams of 1,500 distinct sessions so that its ticks select two batches of 1,000 and 500; the opening read, its opening-use write and registration together end at 5.0 s, just after a tick selected its batches at 4.99 s; the next tick selects at 14.99 s, its key check and first batch take their full 2 seconds each and the first batch's touch its full 0.25 s, so the second batch, which holds the new session, starts its read at 19.24 s; in the withholding run that read takes 1.5 s and its allowing verdict applies at 20.74 s; in the control run it takes 0.1 s and the verdict applies at 19.34 s; in both a wake-up is due at 20.5 s and another at 22 s; a third run has an opening read of 1 s whose opening-use write and registration end at 1.5 s, so the tick that selects at 4.99 s includes the new stream in its second batch, whose read starts by 9.24 s and whose allowing verdict applies by 9.34 s, with wake-ups due at 20.5 s and 22 s
- **THEN** in the first two runs the tick that selected at 4.99 s does not check the new stream, and its first periodic read starts at most 19.25 s after time 0 and its verdict applies at most 21.25 s after; no stream is closed; in the withholding run the gate withholds the 20.5 s wake-up, which is never sent later, and sends the 22 s one; in the control run both are sent; in the third run the 4.99 s tick checks the new stream, its verdict applies before the opening verdict's 20 seconds end, and nothing is withheld; the opening verdict's age is measured from time 0, not from registration

#### Scenario: MA7c a slow check does not undo a newer one
- **WHEN** an older check that allowed the stream finishes after a newer check that refused it
- **THEN** the stream stays refused and closes with `AccessRefused(signedOut)`

#### Scenario: MA7d a paused stream across a revocation
- **WHEN** a viewer's wake-up stream is paused, a wake-up arrives, an admin removes the viewer, and the stream resumes 21 seconds after its last allowing check started
- **THEN** the held wake-up is not delivered, and the stream closes with `AccessRefused(signedOut)`, because removal ended the session

#### Scenario: MA7e checks starved of connections
- **WHEN** every connection the stream checks may use is held, and a viewer's stream is open
- **THEN** each check counts as failed after 2 seconds, delivery stops 20 seconds after the last allowing check started, and the stream closes within 25 seconds of it

#### Scenario: MA8 opening without a session
- **WHEN** a client opens the wake-up stream without a session
- **THEN** the open is answered `authenticationFailed` and no wake-up is sent

### Requirement: Open streams are bounded

One process SHALL hold at most 8 open streams per session and 2,000 in all. A stream over either bound SHALL be refused as busy. Each stream SHALL release its place exactly once, whichever of cancel, close or failure ends it first; a paused stream SHALL keep its place.

#### Scenario: MA8b too many streams for one session
- **WHEN** one session opens a ninth stream on a process while eight are open there, closes one, and opens another
- **THEN** the ninth is refused as busy, the eight keep running, and the one opened after the close is accepted

#### Scenario: MA8c too many streams in a process
- **WHEN** a production-mode process starts without a stream limit setting, and a test process with its limit set to 3 holds streams of three sessions while a fourth session opens one there and another process serves that fourth session
- **THEN** the production process reports a limit of 2,000, the test process refuses the fourth stream as busy, and the other process accepts it

#### Scenario: MA8d two streams race for the last place
- **WHEN** a test process with its limit set to 3 holds two streams, two sessions open a stream at the same moment, and then one stream is cancelled by its client at the same moment as a check closes it
- **THEN** exactly one of the two opens is accepted, and after the double ending the process counts 2 open streams and accepts one more

### Requirement: Access work has its own admission and one deadline

Access work SHALL use connections no other work can take, with fixed places and at most 64 waiting per kind. Each call SHALL have one deadline from its authentication step's start, which its access work uses. Incident reads, operator actions and this change's methods SHALL answer by it; other methods' bodies keep their own budgets. A place got after the deadline SHALL go back unused. Every batch SHALL install its limits. At most two account reads SHALL use the main pool at once, with no queue.

#### Scenario: MA20 a burst of lookups
- **WHEN** three session lookups hold all three lookup places without finishing, then 200 viewers read the incident list at once, and an ingest write needs the main pool
- **THEN** 64 reads wait and the other 136 get HTTP 503 at once, every waiting read answers within its deadline, the ingest write is not delayed by them, and a stream check still runs

#### Scenario: MA20h account reads with a busy main pool
- **WHEN** session lookups are free, two incident reads and two `me.whoAmI` bodies hold main-pool connections without finishing, held by test hooks, then 50 signed-in calls arrive at once, split across `people.list` as an admin, `sessions.listMine` and `me.whoAmI`, and an ingest write needs the main pool; in a second run the two held account reads pass their deadline before their connections settle
- **THEN** every one of the 50 calls passes its lookup and is refused at once with HTTP 503 and no body, none waits for a main-pool connection, the ingest write gets a connection without waiting behind them, and the two held reads answer by their deadline; in the second run their two slots stay taken until their acquisitions settle, so calls in between are still refused at once, and the first account read after they settle succeeds

#### Scenario: MA20c the write places and a late connection
- **WHEN** two sign-in code entries hold both write places, exactly 64 more wait, one more arrives, and a waiting entry's connection is handed over after its deadline has passed
- **THEN** the 65th waiting entry gets HTTP 503 at once, the late connection is given back without running any statement, and that entry answers HTTP 503

#### Scenario: MA20e stalls and commits on both pools
- **WHEN** each run records the tested backend's process id and the locks it holds before the fault; the write runs also record the transaction id after their first write, and then an independent connection commits an activity row that the test shows is held back at or above the watermark while that transaction is open; the runs are: an admin write holding the first-admin guard whose transaction stalls between statements past the deadline; a session write stalling the same way while holding its person row; a write whose `COMMIT` reaches PostgreSQL and applies while a test proxy withholds the acknowledgement past the deadline; a write whose `COMMIT` the proxy drops before it reaches PostgreSQL; and on the main pool a read-only incident read stalled inside a statement and an operator action whose `COMMIT` is in flight at the deadline
- **THEN** in every run the caller answers by the deadline; nothing of the write is stored in the stall runs and the dropped-commit run, and the whole write is stored in the applied-commit run; the test reports apart, without another activity write, when the transaction ended, when the backend ended or went idle outside a transaction, when each lock recorded before the fault was released and, for the runs with a transaction id, when the watermark passed the independent row; an observation that does not apply to a run, such as the watermark for the read-only incident read, is reported as not applicable; no time bound is asserted on them; the pool's records show the abandoned backend is never checked out again on either pool, while an unaffected connection may serve the next call

#### Scenario: MA20f the lock cutoff and its boundary
- **WHEN** an admin write waits for the guard held on an independent connection, which commits early enough for the write to get every lock and re-check; in a second run a test hook sets the write's lock limit one second below its statement limit and the holder commits after the lock limit; in a third the locking statement does 200 ms of server-side work before it asks for the guard, with the normal limits, and the holder commits after the statement's limit but before the wait's start plus its lock limit; in a fourth the statement waits for two locks held by two holders, the first released early and the second after the cutoff, and in a fifth both are released early; in a sixth the guard's holder commits early but another connection holds the caller's person row until after the cutoff, and in a seventh every lock is held in time but a test hook makes the re-check need more than the remainder; further runs stall the transaction while its limits are being installed, before its long statement and after it; one run, with a 5-second deadline, has the write take a person row in its first batch, sent with 4.5 s left and the production idle limit of 0.5 s in its budget; the process prepares and sends its second batch with 4.0 s left, computing its statement limit from that production idle limit (4.0 − 0.5 − 2 × 0.5 = 2.5 s), and a test proxy holds that batch until 300 ms before the deadline; a test hook raises only the database-side idle limit of the first batch's transaction to 5 seconds, by a setting the process's budget calculation does not read, so the transaction is still open when the delayed batch arrives; a control run holds back the caller's connection close with a test hook; and a last pair puts the remainder just at and just under the smallest that gives the lock limit 1 ms; before each fault in the stall, delayed-batch and control runs the test records, as MA20e does, the backend's process id, its transaction id once it has one, the locks it holds and whether an activity row that an independent connection committed while the transaction was open is held back at or above the watermark
- **THEN** the first and fifth runs re-check and answer by what the holders left; the second, third, fourth, sixth and seventh answer 503, change nothing, and a retry then succeeds; the error class shows the lock limit ended the second run's wait and the statement limit the third's; in the stall, delayed-batch and control runs the caller answers by the deadline, and the test reports apart, with no time bound, when the transaction ended, when the backend ended or went idle outside a transaction, and when each lock the write held before the fault was released, and, for each run whose transaction held a transaction id and held back that activity row at the fault, when the watermark passed it; an observation that does not apply, such as a lock not yet taken or a transaction with no transaction id when the transaction stalled while installing limits, is reported as not applicable; in the delayed-batch run the test proxy records when it received the second batch from the process and when it released it, and the test then correlates that batch's statement in PostgreSQL's statement log of the test cluster, by the backend's process id and transaction id in each log line, with the backend and transaction that took the person row, so the batch reached the same still-open transaction; the transaction's end, the backend's end, each lock's release and the watermark's advance stay separate observations with no time bound; at the boundary the write runs with a lock limit of at least 1 ms, and under it the call answers its deadline error without sending a statement

#### Scenario: MA20g public sign-in traffic does not reach the key-check place
- **WHEN** across three 10-second ticks, a load generator keeps offering public code requests and entries at a rate that, while the process is ready, keeps both write places busy and 64 more waiting, with the key unchanged in one run, and changed by a flagged reset in the middle tick in two more: one where test barriers commit the reset before that tick's key read takes its snapshot, and one where they commit it after the key read and before the tick's session batch, with a further barrier, set before the reset commits, that holds every public call before its first key read and every already admitted call after its first key read and before it takes any person or session lock, as in SI1d, until the batch has applied its verdict; calls already past that point when the barrier is set finish before the reset commits, and hooks show that no held call owns a lock the reset waits for, so no public call can see the new key first, which hooks show by recording no public mismatch observation before the batch's verdict; a signed-in console holds a stream open in each
- **THEN** each periodic key read takes the key-check place within its 2-second limit, as its own timing records show; with the key unchanged the process stays ready and the stream stays open; with the change, the process reports not ready within 12 seconds of the reset's commit in both runs; when the reset came before the key read, the stream closes with `AccessUnavailable(starting)`; when it came between the key read and the session batch, the batch sees the session ended and closes the stream with `AccessRefused(signedOut)`, and the next tick's key read finds the mismatch; while the process is ready the extra public calls get HTTP 503 at once; once it reports not ready, offered calls are refused before admission and no new call enters the write queue, which the test checks by the queue's own counters rather than by expecting the places to stay full; and test hooks show that no public call used the key-check place

#### Scenario: MA20i a discard before and after `COMMIT` is sent
- **WHEN** a write's place connection is discarded at the call's deadline, once while its transaction is still open before the process sends `COMMIT`, and once after the process has sent `COMMIT` and no answer has arrived
- **THEN** the first is a known rollback, and nothing of the write is stored; the second is an unknown outcome, never reported as a rollback, and the write may or may not be stored

#### Scenario: MA20b an operator call's deadline includes the lookup
- **WHEN** a session lookup takes 9 seconds by the process clock, then an operator acknowledgement needs 2 seconds of database work, and an incident read's lookup takes 1.5 seconds before a read that needs 1 second
- **THEN** the acknowledgement is refused within 10 seconds of the handler's start, nothing is written beyond the caller's due last use, and a retry with the same request ID succeeds once, and the read is refused within 2 seconds of its start

#### Scenario: MA20d the notes timeout inside the call's deadline
- **WHEN** an operator lists an incident's notes after a session lookup that took 7 seconds, and the notes query would take 4 seconds
- **THEN** the call is refused within 10 seconds of the handler's start; the test records apart the remaining ceiling the notes query was given, at most 3 seconds rather than its own 5, and the statement limit actually installed for it, which D28's idle allowance makes smaller than that ceiling

### Requirement: Every listener answers only on loopback

Until encryption arrives in M10, every Correlia listener (API, web and Insights) on every process role SHALL accept connections only on a loopback address. A bind to a wildcard address SHALL become `127.0.0.1`, and a bind to any other non-loopback address SHALL be refused before the socket listens; the process SHALL then exit with status 1 and name the listener. This SHALL hold natively and inside the evaluation bundle. M10 SHALL replace this rule, not drop it.

#### Scenario: MA9 another machine cannot connect
- **WHEN** an api, an all and a worker process start in development mode, and a client connects to each listener's port through a non-loopback address of the same host
- **THEN** each connection is refused at the TCP level, and each listener answers on 127.0.0.1

#### Scenario: MA9b a listener configured for another address
- **WHEN** the API, web and Insights listeners in turn are configured for the host's non-loopback IPv4 address, then its non-loopback IPv6 address, while a probe connects to that address and port in a loop from before start until exit
- **THEN** the process exits with status 1 before it reports ready, its log names the listener, and the probe never completes a TCP connection

### Requirement: Requests name a local host and an allowed origin

Every API or web request SHALL carry one `Host` naming `localhost`, `127.0.0.1` or `[::1]`; Insights keeps its own. On an api or all process an RPC or stream SHALL carry at most one listed `Origin`, and one if the cookie authenticates it. A worker checks only Host and one `Origin`. Pages and assets need no `Origin` or cookie. A refusal SHALL be an empty 403 before any session read or upgrade. These checks replace a CSRF token: M10, or any transport change, SHALL keep them and reconsider that.

#### Scenario: MA10 a page on another origin or host
- **WHEN** an RPC with a valid cookie has an `Origin` outside the configured list, no `Origin`, or two `Origin` headers, a sign-in code request without a cookie has an `Origin` outside the list, a stream upgrade has a foreign `Origin`, and a request has a `Host` that is not a loopback name
- **THEN** each gets HTTP 403 with an empty body before any session is read, and no code is made

#### Scenario: MA10d another origin cannot set or clear the session
- **WHEN** a page on another origin, in a real browser holding a signed-in session, calls the code entry with a valid code for another person, and calls sign-out with the browser's session handle
- **THEN** each preflight gets HTTP 200 with no `Access-Control-Allow-Origin`, the browser sends no POST for either call, the server reads no session, no session starts or ends, and the browser's cookie is unchanged

#### Scenario: MA10b reloading a console page
- **WHEN** a signed-in browser reloads `/incidents` and `/sign-in` with no `Origin` header, and the generated Dart client calls a method with no `Origin` and no cookie
- **THEN** both pages load, and the Dart client's call is judged by its credential

#### Scenario: MA10c a machine header with a cookie and no Origin
- **WHEN** a valid incident machine acknowledges an incident with a browser's session cookie attached and no `Origin`, and then with an `Origin` outside the list
- **THEN** the first is judged as the machine and succeeds, and the second gets HTTP 403 with an empty body

#### Scenario: MA10e a preflight
- **WHEN** a browser on the console origin sends a CORS preflight for a code entry, and a page on another origin sends one
- **THEN** both get HTTP 200 without reading a session or the database; the first names the console origin in `Access-Control-Allow-Origin` and allows `POST`, credentials and the `Content-Type` and `Correlia-Session` headers, and the second has no `Access-Control-Allow-Origin`, so the browser sends no request after it

### Requirement: Console origins are configured and checked at start

An api or all process SHALL refuse to start, naming `allowedOrigins`, unless it is a list of exactly one `http://` origin on `localhost`, `127.0.0.1` or `[::1]`, with a port other than 80 and no path, in the form a browser sends. The native development config SHALL list `http://localhost:8082`, the demo SHALL write its run's console origin, and the bundle SHALL list `http://127.0.0.1:18082`. A Dart client that sends the cookie SHALL send that `Origin`.

#### Scenario: MA10f a bad origin list
- **WHEN** an api process starts with no `allowedOrigins`, an empty list, two valid loopback origins such as `http://localhost:8082` and `http://localhost:9082`, `*`, an `https://` origin, a non-loopback host, and an origin with a path, `http://localhost` with no port, `http://localhost:80`, `http://LOCALHOST:8082`, `http://localhost:8082/` and `http://localhost:08082`, in turn; and an all process starts with two valid origins
- **THEN** each start exits with status 1 before it reports ready, and its log names `allowedOrigins`; for the five noncanonical forms the log names the error `allowed_origin_not_canonical` and the form the browser would send, or for port 80 that a port-80 origin cannot be configured

#### Scenario: MA10h each shipped origin list works
- **WHEN** a native development server starts with its shipped origin list and a test mail setting that points at a run-owned catcher, the demo with the config it writes, and the bundle with its config, and a real browser on each listed console origin signs in with a code from that run's catcher or sink and reads the incident list
- **THEN** each start reports ready and each browser's calls succeed

#### Scenario: MA10i the runner moves the web port
- **WHEN** a native development server is started by the Serverpod runner while another runner holds ports 8080 and 8082, so the runner binds ephemeral API and web ports, with `allowedOrigins` still `http://localhost:8082` and the installation's recorded origin `http://localhost:8082`; in a second run only the API port is held; in a third the database has no key-check row yet
- **THEN** in the first run the process binds its web listener on the ephemeral port, reports not ready with `/startupz` naming `console_origin_port`, refuses every RPC and stream call, logs the bound web port, the configured origin and the recorded origin once, and a browser on the bound port cannot sign in; in the second run the web port is 8082, the console's API address is the bound API port, and the process becomes ready; in the third the first run's process writes no key-check row, so the recorded origin is never the ephemeral one

#### Scenario: MA10j the console's API address follows the origin's host
- **WHEN** a native installation on `http://localhost:8082` changes its console origin to `http://127.0.0.1:8082` through `allowedOrigins`, a restart and `access end-all-sessions --accept-new-console-origin`, with `apiServer.publicHost` changed to `127.0.0.1`, and a real browser then opens the console at the new origin and signs in; in a second run `apiServer.publicHost` stays `localhost`
- **THEN** in the first run the served `/assets/assets/config.json` names `http://127.0.0.1:<bound API port>/`, the sign-in reply's cookie is stored for `127.0.0.1`, and the browser's later RPCs and stream carry it and succeed; in the second run the process refuses to start, naming `console_api_host`, before it reports ready

#### Scenario: MA10k an IPv6 console origin
- **WHEN** a native server starts with `allowedOrigins` `http://[::1]:8082`, `apiServer.publicHost` `[::1]` and its API and web listeners configured on `::1`, and a real browser opens `http://[::1]:8082` and signs in; in a second run the listeners keep the wildcard address; in a third the origin is `http://127.0.0.1:8082` with the listeners on `::1`
- **THEN** in the first run the process is ready, the served `/assets/assets/config.json` names `http://[::1]:<API port>/`, and the browser signs in and reads the incident list over IPv6; in the second and third runs the process refuses to start, naming `console_origin_bind`, before it reports ready, and writes no key-check row

#### Scenario: MA10g local tools need a listed origin
- **WHEN** a page on a loopback origin that is not in the list calls the simulator in development mode
- **THEN** the browser's network instrumentation shows the server answered HTTP 403 with an empty body, though the old policy accepted any loopback origin, and the page's script sees only a failed request

### Requirement: Person rules compare the session header

On a person rule other than `me.whoAmI`, a `Correlia-Session` header whose handle is not the cookie session's SHALL be answered as signed out: HTTP 401 with no body, the reason `session_changed` only in the log. `me.whoAmI` and every other rule SHALL ignore the header. A person rule SHALL check only whether an `Authorization` header is present, never its value: with one, even a `cs1.` value, the request SHALL have no person and get HTTP 401.

#### Scenario: MA21 a header from another session
- **WHEN** a viewer's request to read the alert list carries the handle of another live session, and the same request goes to `me.whoAmI`, and an incident machine's acknowledgement carries a wrong handle
- **THEN** the read gets HTTP 401 with no body, the log names `session_changed`, `whoAmI` answers the cookie's person, and the acknowledgement succeeds

#### Scenario: MA21c sign-out with an Authorization header
- **WHEN** a sign-out names the handle of the browser's live session and carries that session's cookie together with an `Authorization` header
- **THEN** it answers `notSignedIn`, sends no cookie, and the session stays live

#### Scenario: MA21b a session secret in the Authorization header
- **WHEN** a caller copies a viewer's live `cs1.` session secret into an `Authorization` header with no cookie and reads the alert list
- **THEN** the read gets HTTP 401 and the session's last use does not change

### Requirement: Machine credentials keep their scopes

An incident operator request with an `Authorization` header SHALL be judged only as a machine; a malformed, repeated or unknown header SHALL get `operator_access_denied`, never falling back to the cookie. Only a dead-letter credential SHALL open the dead-letter methods, and an incident credential only incident methods. A machine credential SHALL never establish a person. `operator_access_denied` SHALL answer only access failures.

#### Scenario: MA11 machine credentials still work
- **WHEN** a configured incident machine acknowledges an incident and a configured dead-letter machine lists failures
- **THEN** both succeed, and the acknowledgement names the machine as owner and actor

#### Scenario: MA11b a bad header never falls back to the cookie
- **WHEN** a signed-in operator's request to acknowledge an incident also carries a malformed, a repeated, an unknown or a dead-letter `Authorization` header
- **THEN** each is answered `operator_access_denied` and nothing is written

#### Scenario: MA11c a signed-in operator without machine files
- **WHEN** no machine credential file is configured and a signed-in operator acknowledges an incident without an `Authorization` header
- **THEN** the acknowledgement succeeds and names the person as owner and actor

#### Scenario: MA11d a machine's own errors are not access errors
- **WHEN** a valid incident machine acknowledges an incident ID that does not exist, and sends a malformed request ID
- **THEN** the first gets `not_found` and the second `invalid_input`, not `operator_access_denied`

#### Scenario: MA12 a person cannot use the dead-letter methods
- **WHEN** a signed-in admin without a machine credential, and an incident machine, each list dead letters
- **THEN** both calls are refused with `operator_access_denied` and no dead letter is read

### Requirement: Local tools keep the local rule

Until M4 change 5 gives them a role rule, the rule simulator and the mapping preview SHALL answer only in development or test mode, on an api or all process, to a loopback peer with a loopback Host and either no `Origin` or the configured one. A repeated `Origin` SHALL get HTTP 403 on every role; an unlisted one SHALL get it on api and all, while a worker, which has no list, SHALL give the console access error. A session SHALL neither be required nor change the answer.

#### Scenario: MA13 local tool in development
- **WHEN** the simulate command calls the simulator from loopback in development mode without a session
- **THEN** it gets the simulation

#### Scenario: MA13b local tool Origin cases
- **WHEN** the simulator is called from loopback in development mode without a session, once with no `Origin`, once with a listed `Origin`, once with an unlisted one and once with two
- **THEN** the first two get the simulation, and the last two get HTTP 403 with no body and the input is not evaluated

#### Scenario: MA13c local tools on a worker
- **WHEN** the simulator and the mapping preview are each called on a worker process from loopback in development mode, once with one `Origin` that is not the api's configured origin and once with two `Origin` headers
- **THEN** the single unlisted `Origin` gets the console access error and the two headers get HTTP 403 with no body; in every case no tool evaluation runs

#### Scenario: MA14 local tool in production
- **WHEN** an admin with a session calls the mapping preview in production mode, and a caller without a session calls the incident list from loopback in development mode
- **THEN** the preview is refused with the console access error and evaluates nothing, and the incident list gets HTTP 401

### Requirement: What a refused or failed call may write

A call its rule refuses SHALL record no use. An allowed call MAY record the caller's due use. A business refusal or known rollback SHALL make no change of its own beyond that use and the accounting its spec requires, such as a wrong code's charge. Lifecycle upkeep, such as recording a found expiry, is not the call's change. An unknown commit MAY have committed the whole write. "Writes nothing" and "unchanged" in scenarios mean no change of the call's own.

#### Scenario: MA22 refusals and failures with a due use
- **WHEN** each caller's session is independently due for a recorded use, by its own last use or by an injected clock advanced past the touch interval before the call: a viewer's acknowledgement is refused by its rule; an admin changes their own role, ends their own sessions with `people.endSessions` and removes a stale person ID; an operator resends a request ID with changed inputs, sends a stale version and an invalid input; and an operator acknowledgement's touch commits, then a test hook stops the action after its incident writes and before `COMMIT` is sent, so the deadline passes and the action is a known rollback
- **THEN** the viewer's session records no use; every other caller's session records its use, and an independent connection finds no role, person, session ending, code, receipt, ledger entry, note or access event changed by those calls, including for the admin who targeted themselves

#### Scenario: MA22b accounting, upkeep and unknown commits
- **WHEN** a wrong code entry is refused; a call's lookup finds its session expired; and an admin role change and a `sessions.endAllOthers` each commit and then lose their acknowledgement, answering HTTP 503
- **THEN** the wrong entry's try and budget charge are recorded; the expiry is recorded with its event while the call answers signed out; and an independent connection finds the role change and the session endings committed with their access events, so a 503 after `COMMIT` is not read as "nothing changed"

#### Scenario: MA22c an operator action commits and loses its acknowledgement
- **WHEN** an operator's acknowledgement, with its session due for a recorded use, commits while a test proxy withholds the `COMMIT` acknowledgement past the deadline, so the call answers unavailable; then the same operator sends the same request again with the same inputs and request ID; in a second run another person sends the same request ID with the same inputs; in a third the first operator sends it again after being lowered to viewer
- **THEN** an independent connection finds the touch, the receipt, the ledger entry and the incident change committed once; in the first run the repeat returns the original receipt and writes nothing new; in the second the receipt keyed to the first operator is not returned and the other person's request is judged as a new request; in the third the repeat is refused by its rule and returns no receipt

