# people-accounts

## Purpose

Keeps the people who may sign in to Correlia, their role, how admins invite, change and remove them, and how the first admin comes into being.

## ADDED Requirements

### Requirement: Three ordered roles

Every person SHALL have exactly one role: viewer, operator or admin. A viewer reads the console. An operator can also act on incidents and read notes. An admin can also manage people. The server SHALL read a person's role from storage on every call, so a role change applies to that person's next call.

#### Scenario: AC1 roles grant in order
- **WHEN** a viewer, an operator and an admin each read the incident list, each acknowledge a different open incident at its current version, and each list people
- **THEN** all three read the list, the viewer's acknowledgement gets HTTP 403, changes nothing and records no last use for the viewer's session, because its rule refused it, the operator's and the admin's succeed, and only the admin lists people

#### Scenario: AC2 a stored role that is not one of the three is refused
- **WHEN** a test writes the role `superuser` straight into a signed-in person's stored row, and that person calls one RPC of each person rule
- **THEN** each call gets HTTP 403 whose body names no role, no incident, alert, feed, note or other person's row is read, and the other transports answer as method-access MA18c says

### Requirement: Invite an address with a role

An admin SHALL invite one email address with a role and an optional display name, through the API or the server's invite command. The server SHALL store the address trimmed and in lower case, and SHALL refuse an address that is malformed, longer than 254 bytes, or holds a control character, a space, a comma or angle brackets. A display name SHALL be 1 to 100 characters with no control character. An invited person can sign in at once.

#### Scenario: AC3 invite and sign in
- **WHEN** an admin invites ` Mira@Example.org ` as an operator and that person then asks for a sign-in code with `mira@example.org`
- **THEN** the person is stored as invited with the role operator and the address `mira@example.org`, and a code is mailed to that address

#### Scenario: AC4 malformed or repeated invitations are refused
- **WHEN** an admin invites an address with a line break, an address without a domain, an address of 255 bytes, a name of 101 characters, or an address that already belongs to an invited or active person
- **THEN** each call is refused with `invalid_input` or `person_exists`, sends no mail, no person, role, session ending, code or admin access event changes; only the admin's own due last use may be recorded, and the refusal does not repeat the supplied text

### Requirement: Change a person's role

An admin SHALL change another person's role. An admin SHALL NOT change their own role. When the new role is lower than the old one, every session of that person SHALL end and their unused sign-in code SHALL be voided in the same transaction; a raise SHALL keep both.

#### Scenario: AC5 lowering a role ends the sessions
- **WHEN** an admin lowers a signed-in operator to viewer while that operator has two sessions, an open wake-up stream and an unused sign-in code issued before the change; in a second run the operator enters that code and the entry commits before the demotion, which then gets its locks in time; in a third the demotion commits first and the entry then gets its lock in time
- **THEN** both sessions end, the next call from either is refused as signed out, the stream closes, and the person signs in again as a viewer; in the first run the old code is then refused with `code_refused` and starts no session; in the second the entry's new session is ended by the demotion; in the third the entry is refused with `code_refused`, charged as a failed entry, and starts no session

#### Scenario: AC6 raising a role keeps the sessions
- **WHEN** an admin raises a signed-in viewer to operator while the viewer also holds an unused sign-in code issued before the change
- **THEN** the viewer's sessions continue and the next call is judged with the role operator, and the code still signs the person in, with a session judged as operator

#### Scenario: AC7 an admin cannot change their own role
- **WHEN** an admin changes their own role to viewer
- **THEN** the call is refused with `own_role`; no person, role, session ending, code or admin access event changes; only the admin's own due last use may be recorded

### Requirement: Remove a person

An admin SHALL remove another person. Removal SHALL end the person's sessions and unused codes in the same transaction. The person's past actions SHALL keep naming them. An admin SHALL be able to invite a removed address again, which creates a new person with a new identity; history SHALL keep the two apart.

#### Scenario: AC8 removal ends access at once
- **WHEN** an admin removes a signed-in operator who also has an unused sign-in code
- **THEN** the operator's next call is refused as signed out, the code no longer signs in, and incidents the operator acknowledged still show them as the actor

#### Scenario: AC8b inviting a removed address again
- **WHEN** an operator who acknowledged an incident with request ID `5f0c7e9a-2b1d-4c3e-9a8f-6d2e1b0c4a7f` is removed, and the same address is invited again as an operator, signs in, and acknowledges another incident with the same request ID
- **THEN** the new person has a different identity, the first acknowledgement still names the removed person, and the second is a new write naming the new person rather than a replay of the first

#### Scenario: AC8c a stolen code is cut off
- **WHEN** someone who read a person's mail signs in with that person's code, and an admin then ends that person's sessions
- **THEN** the thief's session ends and its next call gets HTTP 401

#### Scenario: AC8d a stolen code not yet used
- **WHEN** someone has read a person's live code but not entered it, an admin ends that person's sessions, and the code is then entered
- **THEN** the entry is refused with `code_refused` and no session starts

#### Scenario: AC9 removing yourself or an unknown person
- **WHEN** an admin removes themselves, or removes a person ID that does not exist or is already removed
- **THEN** the calls are refused with `own_account` and `not_found` respectively; no person, role, session ending, code or admin access event changes; only the admin's own due last use may be recorded

#### Scenario: AC9b a stale selection after removal and a new invitation
- **WHEN** admin A lists people and holds person P's ID, admin B removes P and invites P's address again as person Q with a live session and a pending code, and A then changes the role of P's ID, removes P's ID and ends P's ID's sessions; and A also changes the role of, removes and ends the sessions of an ID that never existed
- **THEN** every one of those calls is refused with `not_found`; Q's role, session, pending code and state are unchanged; the access log holds no event for any of them; and A's own last use is recorded as for any allowed call

### Requirement: At least one admin remains

Once an admin exists, at least one active admin SHALL remain. No admin SHALL change their own role or remove themselves. Concurrent changes SHALL be judged one after another, each checking again under lock that the caller's session is live (else HTTP 401) and the caller still an active admin (else HTTP 403). A change that holds every lock it needs before its lock cutoff, with time left to re-check (design D28), SHALL see what the holder left; any other SHALL answer HTTP 503 and change nothing.

#### Scenario: AC10 two admins lower each other at the same time
- **WHEN** the only two admins each lower the other to operator in concurrent calls
- **THEN** exactly one call succeeds and ends the other admin's sessions, the other is refused with HTTP 401, when it gets every lock in time (design D28), whether its access check came before or after that commit, and with HTTP 503 otherwise; nothing else changes, and one admin remains

#### Scenario: AC10b an admin who loses the role mid-call
- **WHEN** admin A's call to remove a viewer passes the access check, and admin B lowers A to operator before A's transaction takes its locks
- **THEN** A's call, which gets every lock in time (design D28), is answered with HTTP 401, because the lowering ended A's sessions, and the viewer is not removed

#### Scenario: AC10e a live session with a lower role
- **WHEN** an admin is lowered to operator, signs in again as an operator, and calls `people.invite`
- **THEN** the call is refused with HTTP 403 and invites nobody

#### Scenario: AC10c a stolen admin session waits behind a revocation
- **WHEN** admin A's invitation passes the access check and waits for the guard while, on other connections, admin B removes A, ends A's sessions, or the reset runs, each in its own run and each committing early enough that A gets every lock in time, in a fourth run the reset commits after A's lock cutoff but before its 5-second deadline, and in a fifth B's removal of A commits early, then, after that commit and before A's statement that locks A's own person row, which A cannot skip, a test connection takes that row and holds it until after A's lock cutoff, the test showing from `pg_locks` that A waits on it
- **THEN** in the first three runs A's invitation answers HTTP 401, in the fourth and fifth it answers HTTP 503, though in the fifth the guard's holder committed early, and in every run it invites nobody

#### Scenario: AC10d two sessions end each other
- **WHEN** two sessions of one person each call `sessions.endAllOthers` at the same moment on independent connections
- **THEN** exactly one call succeeds, the other answers HTTP 401, having got its lock in time (design D28), and one of the two sessions is still live

#### Scenario: AC11 lowering another admin when others remain
- **WHEN** three admins exist and one lowers another to viewer
- **THEN** the change succeeds and two admins remain

### Requirement: People are listed by page

An admin SHALL list people by page, at most 100 per page, ordered by lower-cased address and then person ID, or, with a name prefix, by lower-cased name and then person ID, in code-point order. A search SHALL take an address or a name prefix, not both, matched literally and ignoring case. Each entry SHALL show the person ID, address, display name, role, state (invited, active or removed), when invited, and when last signed in, or never.

#### Scenario: AC12 paging through many people
- **WHEN** 250 people exist, among them three with the same address (two removed, one active) placed across the first page boundary, and an admin reads pages of 100 with the returned cursor, then searches for a name prefix in another case than stored, an address prefix, the address prefix `a_%` and a prefix that matches nobody, and asks for both prefixes at once
- **THEN** the admin sees every person once, in address and ID order, over three pages, the last page says no more follow, each search returns exactly the people whose name or address starts with its text ignoring case, in code-point order of the lower-cased field, the search that matches nobody reads at most 101 rows, the request with both prefixes is refused with `invalid_input`, and a removed person whose sessions were cleaned up still shows when they last signed in

#### Scenario: AC13 bad list parameters
- **WHEN** an admin asks for a page size of 0 or 101, passes a cursor that does not parse, or a search text over 100 characters
- **THEN** the call is refused with `invalid_input` and returns no people

### Requirement: The first-admin token

While no admin exists, each start of an api or all process SHALL make a new one-time token, ending the previous token and its claim, and print it with the first-admin page address to standard error, unless its config turns printing off; then it SHALL print how to get one. The token command SHALL make one and print it on standard output. A token SHALL hold 256 secure random bits, stored only as a digest. Once an admin exists, no token is printed or accepted.

#### Scenario: AC14 each start replaces the token
- **WHEN** Correlia starts twice with no admin, and the first start's token is then used to ask for a first-admin code
- **THEN** each start prints a different token, the first token is refused with `token_refused`, and the second one is accepted

#### Scenario: AC15b printing turned off
- **WHEN** Correlia starts with no admin and its config turns token printing off
- **THEN** no output holds a token, the start line names the first-admin token command, and the token that command prints is accepted

#### Scenario: AC15c the printed token is lost or stale
- **WHEN** two api processes start with no admin at the same time and each prints a token, a person makes a claim with the token that works, and the first-admin token command then runs
- **THEN** exactly one of the printed tokens worked, which one depends on which generation committed last; after the command, the pending claim's code is refused with `token_refused`, both printed tokens are refused, and the command's token works

#### Scenario: AC15 no token after the first admin
- **WHEN** an admin exists and Correlia starts, and someone then runs the first-admin token command
- **THEN** the start prints no token, the command prints no token, says that an admin exists and exits with status 1, and an earlier token is refused

#### Scenario: AC15d two first starts
- **WHEN** two api processes start at the same moment on an empty database with the same secret
- **THEN** one guard row and one key-check row exist, and both processes become ready

### Requirement: Only a matching key changes the token

A process or command whose service key does not match the key check SHALL change no first-admin token or claim and print no token, except the flagged reset, which voids the claim and the token and records its own key. A process that started mismatched SHALL, without a restart, run its first-admin setup once its key first matches, making a startup token if no admin exists then, and SHALL report ready only after that setup commits.

#### Scenario: AC15e a process with the wrong key
- **WHEN** process A runs with the recorded secret and no admin, a person holds a pending claim made with A's token, and process B starts on the same database with another secret
- **THEN** B prints no token, changes nothing and stays not ready, and the pending claim's code still creates the admin through A

#### Scenario: AC15g a waiting process recovers while no admin exists
- **WHEN** process A runs with the recorded secret and no admin, process B waits with another secret, and `access end-all-sessions --accept-new-service-secret` then records B's secret, with no restart of B
- **THEN** with the bootstrap lock and the guard free, B prints a new token and reports ready within 17 seconds of the reset by the process clock, B's token works, A's earlier token is refused with `token_refused`, and A stops being ready

#### Scenario: AC15j a key that returns to an earlier value
- **WHEN** no admin exists, process A completed setup with key K and printed token T, and between two of A's successful key reads, driven by A's injected clock, a flagged reset records key L and a second flagged reset records K again, with no restart of A; and in a second run A's key reads fail from before the first reset until after the second
- **THEN** in both runs the key check holds K's HMAC and a rotation 2 higher; T makes no claim from the first reset on: A answers it unavailable while it is not ready (no matching verdict, or setup not yet done for the current rotation), and `token_refused` once it is ready; A runs setup after its next successful read and prints a new token, and only that token works

#### Scenario: AC15k a flagged reset with the matching key
- **WHEN** no admin exists, process A completed setup and printed token T, and `access end-all-sessions --accept-new-service-secret` runs with A's own key
- **THEN** the HMAC is unchanged and the rotation is 1 higher, T is refused with `token_refused`, and A runs setup after its next matching read and prints a new token that works

#### Scenario: AC15l a plain reset keeps the token
- **WHEN** no admin exists, processes A and B completed setup, the last token is T, and `access end-all-sessions` runs without the flag
- **THEN** the rotation is 1 higher, T still works, and neither A nor B writes or prints a new token after its next read

#### Scenario: AC15m two processes after a flagged reset
- **WHEN** no admin exists, processes A and B completed setup, a flagged reset with their key runs, and both run setup after their next reads, with a test barrier deciding which takes the guard first, in both orders
- **THEN** exactly one token is written for the new rotation, by the process that took the guard first, and only it works; the other writes nothing and prints the command to run

#### Scenario: AC15n a lost setup reply
- **WHEN** after a flagged reset, with no admin: (1) A takes the guard first, writes token T1 and its `COMMIT` reply is lost; (2) B takes the guard first and prints T2, then A finds T2, writes nothing and loses that reply, and the holder of T2 makes a claim; (3) as in (1), but `access first-admin-token` prints T3 before A's next read; (4) as in (1), but a plain reset commits before A's next read
- **THEN** in (1) A's next setup proves T1 is its own, writes T4, prints only T4, and T1 is refused, without the live-token shortcut; in (2) A's next setup leaves T2 and the claim alone, and the claim's code creates the admin; in (3) A leaves T3 alone and T3 works; in (4) A proves T1 is still its own unseen token, replaces it, and prints only the new one; in every run an independent connection reads the surviving token's generation and writer id

#### Scenario: AC15o a restart whose replacement does not commit
- **WHEN** no admin exists, token T0 is live with a pending claim, and process A starts: (1) A writes T1 and its transaction fails after `COMMIT` is sent without committing; (2) as (1), then A's next write T2 also has an unknown outcome and commits; (3) as (1), then a plain reset commits before A's next read; (4) as (1), then `access first-admin-token` prints T3 before A's next read; (5) A's write of T1 commits unseen, its next write of T2 fails without committing, and A recovers again; (6) as (1), then `access first-admin-token` prints T3, a reset with only `--accept-new-console-origin`, recording A's own origin, carries T3 to a new rotation, and A recovers at its next read; (7) as (6), but the holder of T3 makes a claim before A recovers
- **THEN** A stays not ready until a setup commit it saw; in (1) A's next setup finds T0, writes a new token and prints only it, and T0 and the claim's code are refused; in (2) it finds T2 among its attempts, replaces it and prints only the new one; in (3) it finds T0 under the new rotation and replaces it; in (4) it leaves T3 alone and T3 works; in (5) it finds T1 among its attempts, replaces it and prints only the new one, and T0 and T1 are refused; in (6) A runs its guarded setup, finds T3 written by the token command, leaves it alone, prints no token value, prints the guidance D17 gives when another writer's live token exists (the token command to run), and T3 works; in (7) A leaves T3 and the claim alone and the claim's code creates the admin; in each run an independent connection reads the surviving generation and writer id

#### Scenario: AC15h a waiting process recovers after the first admin exists
- **WHEN** process B waits with another secret while a claim made with A's token creates the first admin through A, and the flagged reset then records B's secret, with no restart of B
- **THEN** with the bootstrap lock and the guard free, B prints no token, writes no token, and reports ready within 17 seconds of the reset

#### Scenario: AC15i setup waits while another holds the guard
- **WHEN** after the flagged reset records B's secret, an injected test hook holds the guard for 25 seconds of the process clock, and in a second run two never-ready processes C and D read a matching key in the same tick while no admin exists
- **THEN** B stops refusing on its key within 12 seconds of the reset, stays not ready with `/startupz` naming `first_admin_setup` while the guard is held, rolls back each attempt after 2 seconds of waiting, and reports ready by the end of its first attempt after the hook releases; in the second run one of C and D commits first, the other is ready by the end of its first attempt after that commit, and only the token of the last setup to commit works

#### Scenario: AC15f two first starts with different secrets
- **WHEN** two api processes start at the same moment on an empty database with different secrets
- **THEN** exactly one key-check row exists, only the process whose key it holds prints a token, and that token works

### Requirement: Create the first admin with the token and a code

A person with a valid token SHALL ask for a code for an address. Entering the code with the token and the same address SHALL make the claim's address an active admin, sign them in, and end the token, in one transaction. A code that is never entered SHALL leave the token working. A wrong, ended or replaced token SHALL be refused, and so SHALL a code issued under a token that a later start or command replaced. The docs SHALL call the token a secret.

#### Scenario: AC16 the first admin signs in
- **WHEN** a person enters the printed token and `jonas@example.org`, receives the mailed code and enters it
- **THEN** `jonas@example.org` is an active admin with a session, and the token is refused afterwards

#### Scenario: AC16b a malformed first-admin address
- **WHEN** a person with a valid token asks for a first-admin code for `jonas@`, for an address with a line break, and for one of 255 bytes
- **THEN** each is refused with `invalid_input`, no claim or mail is made, and the token still works

#### Scenario: AC16c the code entered with another address
- **WHEN** a person asks for a first-admin code for `jonas@example.org` and enters that code with the token and `eve@example.org`
- **THEN** the entry is refused with `code_refused`, counts one wrong try, makes no admin, and the code still works with `jonas@example.org`

#### Scenario: AC17 a lost mail does not use up the token
- **WHEN** a person asks for a first-admin code, the mail never arrives, and a minute later by the server clock they ask again with the same token for another address
- **THEN** the second request is accepted and its code creates the admin; the first code no longer works

### Requirement: One first-admin claim at a time

There SHALL be one claim at a time: an accepted request, for any address, SHALL replace the earlier claim and its code. Claim codes SHALL follow the code rules of sign-in-sessions, and their wrong entries SHALL count against its server-wide budget. All claims SHALL share one limit of one request a minute and five an hour; a request over it SHALL change nothing. A new token SHALL end the claim but not reset the limit.

#### Scenario: AC18 a later claim replaces an earlier one
- **WHEN** two people ask for first-admin codes with the same token, a minute apart by the server clock, and the first then enters their code
- **THEN** the first person's code is refused with `code_refused`, the second person's code creates the admin, and only one admin exists

#### Scenario: AC18b a restart while a claim is pending
- **WHEN** a person has a pending claim code, Correlia restarts, and the person enters the old token and the code
- **THEN** the entry is refused with `token_refused`, and the new token works

#### Scenario: AC18g a restart does not take the live-token shortcut
- **WHEN** no admin exists, process A printed T1, a person holds a pending claim made with T1, and A restarts with its key matching
- **THEN** A runs setup under the guard and prints T2; an independent connection reads a new generation with A's new writer id; T1 and the claim's code are refused, and T2 works

#### Scenario: AC18b2 claims within a minute
- **WHEN** a second claim request arrives within a minute of an accepted one
- **THEN** it gets the usual answer, sends nothing, and the first claim's code still creates the admin

#### Scenario: AC18h the hourly claim limit survives a new token
- **WHEN** no admin exists, five first-admin claim requests with token T1 are accepted a minute apart by the server clock, starting at minute 0, the token command then replaces T1 with T2 at minute 5, a claim request with T2 arrives at minute 6, and another with T2 arrives at minute 61
- **THEN** five claim mails exist by minute 5; the request at minute 6 gets the usual answer, adds no mail and makes no claim, because the new token did not refill the shared allowance; the request at minute 61, after the hour counted from the first claim, is accepted and sends the sixth mail, whose code with T2 creates the admin

#### Scenario: AC18d the token command races a code entry
- **WHEN** on independent connections the first-admin token command and a correct first-admin code entry run at the same time, in one run with the entry holding the guard and committing while the command waits, in another with the command holding it and committing early enough for the entry to get its locks in time; in a third the command holds the guard past the entry's lock cutoff
- **THEN** in the first run the admin exists and the command prints no token and exits with status 1; in the second the entry is refused with `token_refused` and the new token works; in the third the entry answers 503, changes nothing and uses no try, and the command's new token works

#### Scenario: AC18e two correct entries at once
- **WHEN** two browsers enter the same correct first-admin code with the token at the same moment, and the first to take the guard commits early enough for the second to get its locks in time; in a second run a test hook holds the first's commit until after the second's lock cutoff
- **THEN** exactly one admin exists with one new session; in the first run the other entry is refused with `token_refused`; in the second it answers 503 and changes nothing, and a retry is refused with `token_refused`

#### Scenario: AC18f answers while the budget is spent
- **WHEN** the shared budget is spent, and in turn a first-admin entry carries a token of the wrong length, a replaced token, the valid token with no claim, and the valid token with the claim's correct code
- **THEN** the first is refused with `invalid_input`, the second with `token_refused`, and the last two with `code_refused` without comparing the code

#### Scenario: AC18c the first admin's reply is lost
- **WHEN** the code entry commits and its reply is lost, once before its headers reach the browser and once after the browser stored the cookie
- **THEN** before showing any message the page asks `whoAmI`; in the first run it answers signed out, the page stays on the code step, a new entry with the token is refused with `token_refused`, and the new admin signs in on the sign-in page with a new code; in the second run the console opens as the new admin

### Requirement: Server commands for people

The server program SHALL offer three one-shot commands: `access invite <address> <viewer|operator|admin> [--name <name>]`, `access first-admin-token`, and `access end-all-sessions [--accept-new-service-secret] [--accept-new-console-origin]`, which ends every session and voids every code and claim. While no admin exists, the invite command SHALL refuse and point to the first-admin token, so the first admin comes only from the token (SEC-6).

#### Scenario: AC19 invite from the command line
- **WHEN** an admin exists and the operator of the server runs the invite command for `ana@example.org` as viewer
- **THEN** the command prints that the address is invited, exits with status 0, and the event names the server command as the actor

#### Scenario: AC20 invite before any admin exists
- **WHEN** no admin exists and the invite command runs for any address and role
- **THEN** it invites nobody, says to use the first-admin token, and exits with status 1

#### Scenario: AC21 bad command input
- **WHEN** the invite command gets an unknown role, a malformed address or an unknown option
- **THEN** it changes nothing, prints the usage problem without repeating a secret, and exits with status 2

### Requirement: The commands check the database first

Each command SHALL read mode, config and passwords as the server does. With `dataPath` set it SHALL connect only through the cluster's socket, never TCP, after checking the lock file, the postmaster and a socket directory only the service user or root can write; it SHALL never start a cluster or listen. A failed check, a database its `correlia` migration row and account tables mark foreign or inconsistent, a pre-account one (but for the reset), or 5 s of checks SHALL change nothing and exit 1.

#### Scenario: AC21b no database
- **WHEN** each `access` command runs while the configured database is not reachable
- **THEN** each changes nothing, prints that the database is not reachable, and exits with status 1 within 5 seconds

#### Scenario: AC21c the running embedded database
- **WHEN** a development server runs with its embedded database, an admin exists, and the invite command runs with the same run mode
- **THEN** the person is invited in that database and the command exits with status 0

#### Scenario: AC21d no valid socket and no fallback
- **WHEN** with a data path and a host and port configured, and a run-owned TCP listener that records every byte on that host and port, the invite, token and reset commands each run while the embedded cluster is stopped, while its data directory holds a stale lock file whose process is gone, while the lock file names another data directory, while the socket directory or one of its parents is writable by group or others, while a run-owned decoy socket that the postmaster does not hold sits at the socket path, and, for the invite and token commands only, while the schema predates this change
- **THEN** each run changes nothing and exits with status 1, the stopped cluster is not started, the TCP listener receives no connection, and each decoy socket receives no connection and no byte

#### Scenario: AC21f a valid socket wins over a TCP listener
- **WHEN** the embedded cluster runs and passes every check, an admin exists, and a run-owned TCP listener that records every byte sits on the configured host and port
- **THEN** the invite command and the reset each succeed through the cluster's socket and exit with status 0, and the TCP listener receives no connection

#### Scenario: AC21r the checks make no promise against the service user
- **WHEN** a process running as the service user, which can already read the database password, replaces the socket or the lock file between a command's checks and its connection
- **THEN** nothing is promised about that run: the checks establish only that no user other than the service user or root can place the socket a command connects to

#### Scenario: AC21e ending every session after a restore
- **WHEN** after the first admin exists, two people hold sessions, one has a pending code, and `access end-all-sessions` runs and commits early enough that a third person's entry of a code issued before the reset, which waits for its person lock, gets every lock in time
- **THEN** both sessions end with the reason "reset", the pending code no longer works, the waiting entry is refused with `code_refused`, a code the third person asks for afterwards signs in, one summary access event names the server command and the number of sessions ended, and the command exits with status 0

#### Scenario: AC21g a reset before the first admin
- **WHEN** no admin exists, a first-admin claim is pending, and `access end-all-sessions` runs
- **THEN** the claim's code is refused, the token still works for a new claim, and the command exits with status 0

#### Scenario: AC21h an admin's change that commits before a reset
- **WHEN** an admin's lowering of a person whose id is lower than the admin's commits, while a reset waits for the guard on an independent connection
- **THEN** neither deadlocks, the lowering stands, and the reset then ends the admin's session

#### Scenario: AC21h2 an admin's change that waits behind a reset
- **WHEN** an admin's lowering passes its access check and waits for the guard while a reset commits early enough that the lowering gets every lock in time, in a second run the lowering is sent after the reset, and in a third run the reset commits after the lowering's lock cutoff but before its 5-second deadline
- **THEN** the first two runs answer HTTP 401, the third answers HTTP 503, and no run changes the person

#### Scenario: AC21m the first admin's entry commits before a reset
- **WHEN** a correct first-admin code entry commits, and a reset that waited for it then runs
- **THEN** the admin exists and the token is used, and the reset ends the admin's new session

#### Scenario: AC21n a reset commits before the first admin's entry
- **WHEN** a plain `access end-all-sessions` commits early enough that a correct first-admin code entry waiting for its lock gets every lock in time, and later the token asks for a new claim; in a second run the plain reset commits after the entry's lock cutoff but before its deadline; in a third run the reset is flagged and records the serving process's own key; in a fourth it is flagged and records another key; in a fifth only `--accept-new-console-origin` runs, recording the serving process's own origin, and in a sixth both flags run with the process's own key and origin; in a seventh, with token T live and no admin, process A (origin O, setup completed) serves while process B waits configured with origin P, and the origin-only reset records P
- **THEN** in the first run the waiting entry is refused with `code_refused`, no admin exists, and the new claim's code creates the admin; in the second the entry answers HTTP 503, no admin exists, and after the reset the claim's code is refused; in the third the entry is refused with `token_refused`, the old token is refused with `token_refused`, and the token the process prints after its next setup makes a claim whose code creates the admin; in the fourth the entry answers HTTP 503 because the process's key no longer matches, no admin exists, and the old token is refused; in the fifth the entry is refused with `code_refused`, the old token stays valid at the new rotation, no process writes a new token, and a new claim with it creates the admin; in the sixth the results are those of the third run; in the seventh an independent connection reads T still live at the new rotation right after the reset commits, then B's next read matches and B runs its first setup, which writes and prints T2, so T is refused with `token_refused` and T2 works, while A, whose origin no longer matches, refuses every call and writes no token

#### Scenario: AC21k a reset on an older database
- **WHEN** the reset runs on two databases with the same hand-written schema version: one whose `correlia` migration row is the last one before the account migration and which has no account tables, and one migrated through the account migration that holds a live session and a pending code; and in further runs on a database without the migration table, one with a `correlia` migration this build does not know, one with a pre-account row whose account tables hold a live session and a pending code, and one with an account row but no session table
- **THEN** the first run changes nothing and exits 0; the second ends the session, voids the code and exits 0; every further run exits 1 naming a foreign or inconsistent database, and every row of each database, including the inconsistent one's session and code, is as it was

### Requirement: Commands need the service key

Each command SHALL need the service secret and check it against the recorded key check before it changes anything. No command SHALL create the one-row first-admin or key-check tables; only an api or all process does, at startup.

#### Scenario: AC21l a command with the wrong key or no key row
- **WHEN** the invite and token commands run with a service secret that does not match the recorded key, and again on a database where no api process has yet created the key-check and first-admin rows
- **THEN** each run changes nothing, creates no row, says why, and exits with status 1

#### Scenario: AC21q a command with the right key, and the rotation
- **WHEN** an admin exists, the invite command runs with the recorded key, and `access end-all-sessions --accept-new-service-secret` runs with a new secret; and in a second run, with no admin and a pending first-admin claim, the token command and the plain reset run with a new secret, then the flagged reset
- **THEN** the invite succeeds and exits 0, and the reset ends every session, records the new key check, records one reset access event with the count and exits 0; in the second run the token command and the plain reset exit 1, the claim stays pending, and the flagged reset then voids it and the token, so the code and the token are refused, records the new key and one reset access event, and exits 0

### Requirement: A command's work is bounded

A command's work SHALL run in one transaction limited to 60 s. A failure or the limit before `COMMIT` is sent SHALL roll back, say nothing changed and exit 1. After `COMMIT` is sent, a lost reply or the limit SHALL exit 1 saying the outcome is unknown, naming only states that can be observed now and that they do not prove the earlier commit; it SHALL NOT say to run the command again or treat readiness as evidence.

#### Scenario: AC21i a command that runs too long
- **WHEN** the reset's transaction, and in a second run an invite's, is held past 60 seconds before `COMMIT` is sent
- **THEN** each run rolls back, says nothing changed, changes nothing and exits with status 1

#### Scenario: AC21o a command that ends just in time
- **WHEN** an invite's transaction is held for 59 seconds by the injected clock and then commits
- **THEN** the person is invited and the command exits with status 0

#### Scenario: AC21p a commit whose outcome is unknown
- **WHEN** the connection drops after `COMMIT` is sent, for an invite, a token command, a plain reset, a flagged reset and a reset with only `--accept-new-console-origin`, once with the commit applied and once without, and in further runs another change commits before the message is read: an admin removes the invited person, a first admin is created, a person signs in after the reset, and a later flagged reset records another key
- **THEN** each run exits with status 1 and says the outcome is unknown; the invite's message names `people.list`, the token command's the token command's refusal while an admin exists, and each reset's that the outcome cannot be read back, the flagged one adding the processes' `access_key` status and the origin one the processes' `/startupz` check; each says the state it names may have changed since and is no proof; no message says to run the command again or names readiness; the database holds the whole change or none of it; and the intervening changes stand

### Requirement: Access events are recorded

Every invitation, role change, removal, first-admin creation, sign-in, sign-out and ended session SHALL be recorded in a private access log, in its change's transaction, with the time, the actor (a person, the server command or the server) and the person it concerns. `access end-all-sessions` SHALL record one summary event with the count instead. A session that expires SHALL be recorded when a lookup or the sweep confirms it, with the time it expired. Records SHALL hold no code, token or cookie.

#### Scenario: AC22 a removal and its sessions are recorded
- **WHEN** an admin removes a person with two sessions
- **THEN** one removal event names the admin and the person, two ended-session events name the reason "removed", and none holds a code, token or cookie

#### Scenario: AC23 a refused change records nothing
- **WHEN** an admin's role change is refused with `own_role`
- **THEN** no access event is recorded

### Requirement: The access log is private

No method in this change SHALL read the access log; the admin reader comes with the access screens. Access events SHALL NOT enter the activity ledger, the change feed or any incident's history.

#### Scenario: AC23b account changes stay private
- **WHEN** an admin invites, changes and removes people on an otherwise quiet server, while a viewer holds the alert and incident feeds at their latest cursor
- **THEN** the activity ledger has no new row, both feeds return no new entry, and no response of any method, the people list included, holds an access-event record or a field projected from one, while the people list still shows the people's own addresses, names, roles and states

#### Scenario: AC23c a rolled-back change leaves no event
- **WHEN** an admin's removal fails after it wrote its access events, and its transaction rolls back
- **THEN** the person is unchanged and no access event for the removal exists
