# Proposal

## Why

Correlia has no people yet. The console lists alerts and incidents to anyone on the same machine in development and test mode, and refuses everything in production. Operator actions and dead-letter calls work only with machine credential files. M4 (Console v1 and access control) needs people who sign in, have a role and act under their own name, before teams (change 2) and the new console screens (changes 3 to 6) can build on them.

This is M4 change 1. It advances these exit criteria of `openspec/roadmap.md`:
- SEC-4 and SEC-6 pass in CI.
- The access test calls every RPC and stream method with no session, as a viewer, an operator and an admin, and compares each answer with a fixture table. Change 2 adds the team cases.
- The widget tests cover sign-in and the first admin at desktop and phone width, in both themes.
- The evaluation bundle checks still pass, and no Correlia listener is reachable from another machine.

The user-verified exit criterion (the owner works a simulated outage) is judged at milestone close, after changes 2 to 6 build the screens it needs. This change provides the sign-in and the local mail catcher that the outage check uses.

The branch check was done by hand: the Orca workspace was already on `feat/accounts-and-sign-in`, clean, at `origin/main` `b73e80cd`, and the gate cannot switch to `main` from a second worktree (Specwright issue 258). The owner approved resuming there on 2026-12-18.

## What Changes

- People accounts with one of three roles: viewer, operator or admin. A person is invited, active or removed.
- Admins invite an email address with a role through a server command or the API, and change a role or remove a person through the API. Screens come in M4b.
- Sign-in by a six-digit code sent by mail, only for invited addresses (SEC-6). Sign-in mail has its own SMTP setting, because mail channels come in M6. Codes expire, allow a few tries, and never appear in a log.
- The first admin signs in with a one-time token that the server prints on each start while no admin exists, or that a server command prints. The evaluation bundle turns the start line off and uses the command. The token stops working when the mailed code is entered, and a new token replaces the old one.
- Sessions live on the server. They expire, end at sign-out, and end at once when an admin removes the person, lowers their role or ends all their sessions. People list their own sessions and end one or all others. The browser holds the session in a cookie that page scripts cannot read.
- Every RPC and stream method declares who may call it in one access table. A method missing from the table is refused (SEC-4). The role check is one function that takes the caller, the action and the resource, so change 2 can replace it with the team-aware check, and M4b can add API keys as callers. It returns a scope over incidents, but production has only two scopes here, everything and nothing; strategy R24's rule for a partial scope is recorded for change 2 to implement.
- **BREAKING:** the console's alert and incident reads, the wake-up stream and the Icinga 2 consumer status need a signed-in person. Development and test mode no longer allow loopback reads without a session.
- Incident operator actions accept a signed-in operator or admin, or the existing machine credential. Note reads need an operator or admin. The actor of a person's action is that person.
- The console gets a sign-in page and a first-admin page, sends a person without a session to sign-in, and shows the person's name and a sign-out button.
- The evaluation bundle adds a local mail catcher for sign-in codes, reachable from the same machine only, behind a password kept with the bundle's private files. A restore of a backup made with this bundle ends every session through a shipped reset script run before the rest of the stack starts; the restore docs name the three restore cases. People and roles come back as they were at the backup; bringing them in line with later changes is the follow-up restore change, next in M4.
- **BREAKING:** until M10, every Correlia listener (API, web, Insights) binds only loopback, on native runs too. Webhook senders on other machines can no longer reach a native run; they need the M10 TLS listener or a local relay.
- **BREAKING:** every api and all process needs a service secret of at least 32 characters, in test mode too. `mise run setup` writes it into new passwords files; an existing clone whose test section lacks it must add it by hand, as setup's message says. A process whose secret does not match the database's recorded key check is not ready and refuses every RPC and stream; each process checks every 10 seconds on its own connection, so it refuses calls within 12 seconds of a rotation, or 20 seconds after its last successful check when its checks fail. A process with the wrong secret makes no first-admin token; once its key matches, it runs its first-admin setup, with its own bounded wait for the setup lock, before it reports ready, and `/startupz` names what it waits for. The three server commands check the key too. Rotating the secret means changing it, restarting, and running `access end-all-sessions --accept-new-service-secret` once.
- The console names its signed-in session by a random public handle, never the database id, and sends it in a `Correlia-Session` header on its person-rule RPCs other than `whoAmI`, as the argument of the wake-up stream, which becomes `alertConsole.wakeUps(expectedSession)`, and in the body of a sign-out. Public, machine and local-tool calls carry no handle, and no rule uses it as identity. A tab whose cookie another tab replaced stops showing data, other tabs reset when one signs in or out, and a delayed sign-out can only end the session it names.
- Admin and sign-in events are recorded with their actor in a private access log, for the audit log that M4b shows. They stay out of the activity ledger and the change feed, which every viewer reads.

## Capabilities

### New Capabilities

- `people-accounts`: people, roles, invitations, removal and the first admin.
- `sign-in-sessions`: emailed sign-in codes, the sign-in mail setting, sessions, their expiry and how they end.
- `method-access`: the access table, the role check on every RPC and stream, and refusal by default.

### Modified Capabilities

- `operator-console`: the console reads need a session; the sign-in and first-admin pages; what the console does when a session ends.
- `change-feed`: incident console reads and the wake-up stream use the session check instead of the local console policy; operator activity names a person or a machine.
- `incident-operator-api`: people with a session act and read notes by role; machine credentials keep working.
- `icinga2-event-streams`: the consumer status read needs a viewer session.
- `evaluation-packaging`: the console needs a sign-in, the bundle adds the local mail catcher, keeps sign-in secrets out of its logs, upgrades old installs and ends sessions on restore.
- `process-roles`: on an api or all process, `/startupz` and `/readyz` also report not ready while the service key does not match the key check; webhooks keep working.
- `rule-simulator`: a request whose `Host` or `Origin` the transport filter refuses gets an empty HTTP 403 before the local rule; other local-rule failures keep the console access error.
- `workspace-tooling`: the private demo signs in as its own admin; the local passwords file holds a service secret for each run mode.

## Impact

- Server: new Serverpod-managed tables for people, codes, sessions, the first-admin token, rate budgets and access events; a sign-in mail sender; an access check applied at dispatch to every endpoint method; a loopback-only bind for every listener and a Host and Origin filter; a change to the incident operator header filter; new endpoints for sign-in, sessions and people; server commands for invitations, the first-admin token and ending every session (with `--accept-new-service-secret` for a rotated secret); config keys for sign-in mail, session cookies and allowed browser origins.
- Client and console: generated client methods, including the new argument of `alertConsole.wakeUps`; cookie-based calls with the session-handle header; sign-in and first-admin pages; redirects when a session ends; a cross-tab reset through browser storage.
- Tests: every `db` and `e2e` test that read the console without a session now signs in a test person. The access test covers all generated methods.
- Demo tooling: the private demo keeps its `/startupz` readiness check without the anonymous snapshot; its live check and interactive console sign in as a run-owned admin through a run-owned mail sink, and the separate headless browser test signs in through the sign-in page.
- Test harness: child servers report a failed bind on one fixed log line, which the harness reads instead of matching operating-system error text.
- Docs: the access docs carry a table of what a program on the same machine can and cannot do, before encryption arrives in M10.
- Local setup: `mise run setup` writes a service secret into the development and test sections of a new passwords file.
- Evaluation bundle: one more pinned container and one more host port on 127.0.0.1.
- Docs: the evaluation README, a sign-in setup page, the console feed and ingest pipeline pages that describe unauthenticated reads, the Icinga 2 setup page, and ADRs for the access model and sessions. The docs list what a local user can still do without signing in until change 5 (S5), and how to rotate the service secret.

## Review scope

Who can sign in and how. What an attacker on the same machine, or one with a stolen code, token or cookie, can do. What every RPC and stream answers without a session or with the wrong role. What reaches logs and the browser. The specs and docs that describe these. The visual direction of the pages is settled and not part of the review.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

The owner answered through Ormy on 2026-12-18. They took the recommended option of every question (1 to 26) and of both screen gaps, chose the Mailpit catcher for the evaluation bundle, and asked for the third design review with every listener bound to loopback (question 20, option A). Design approval and the build OK are separate owner gates that follow the design review.

The third design review raised questions 27 to 34 (D19, D21, D25's writer and restore sequence, D26, D28, D29, D30, D31). The owner accepted the recommendation on each on 2026-12-18.

The fourth design review asked for changes. On 2026-12-18 the owner chose to revise the plan and run a fifth review, fixing all five blockers, with the console passing its session ID as an argument when it opens each stream (question 28 changes for streams only). The other blockers are fixed within decisions already taken. One of them changes how the owner's answer to question 32 is carried out: a process with a mismatched key check waits as not ready instead of exiting, and the reset takes `--accept-new-service-secret` to record a new key check (design D29). That goes to the owner with design approval.

The fifth design review asked for changes. On 2026-12-18 the owner chose to revise the plan and run a sixth review, fixing every finding: the browser names its session by a random 128-bit public handle instead of the database id, so a restored database cannot make an old handle name a new session (D12, D21); and every api and all process, and each of the three commands, checks the service key, a process every 10 seconds, refusing every call while its key does not match (D29). The owner also chose that `access end-all-sessions --accept-new-service-secret` stays the only way to record a new service secret, and that codes and tokens travel only in a POST body, with the CORS preflight answered without a database read and 405 for any other method (D27, D29).

The sixth design review asked for changes. On 2026-12-18 the owner chose to revise the plan and run a seventh review, fixing every finding: a key verdict is valid for at most 20 seconds, replacing the 30-second grace for failed key reads, and the key check gets its own reserved connection ahead of stream checks (D28, D29); a process or command checks the key under the first-admin lock before any token change, so one with the wrong secret prints no token and changes nothing (D17); and an admin write that waited answers 401 whenever its caller's session ended, and 403 only for a live session with a lower role (D18).

The seventh design review asked for changes. On 2026-12-18 the owner chose to revise the plan and run an eighth review, fixing every finding. The `access` commands rest their database check on a socket directory that only the service user can write: that user can already read the database password, so the plan drops the promise about a socket replaced between the check and the connection, keeps the checks before connecting, and never falls back to TCP. The 12-second bound covers the key verdict only; a process that has not finished its first-admin setup does it after its key matches, with its own bounded wait retried on each check, and `/startupz` names the setup it waits for. Restores and role raises get operator instructions as security operations.

The eighth design review asked for changes. On 2026-12-18 the owner chose to revise the plan and run a ninth review, fixing every finding. Commands carry no operation ids: when a command cannot tell whether its change committed, it says to check the current state and decide again, instead of saying a rerun is safe. The setup bound is conditional on the first-admin guard being free, and a test covers two setups competing for it.

The ninth design review asked for changes, mostly about restoring a backup. On 2026-12-18 the owner moved account-safe backup restore into its own change, next in M4, which the owner adds to the roadmap separately. In this change a restore of a backup made with this bundle still ends every session and code before Correlia starts, and the instructions say that people and roles come back as they were at the backup and name the follow-up change. The commands `access list`, `access set-role` and `access remove`, added after the eighth review only for that reconciliation, leave with it. One rule now covers a commit whose outcome is unknown, in the commands, the first-admin setup and code entry.

The tenth design review asked for changes. On 2026-12-18 the owner chose to fix every finding within the decisions already made and run an eleventh review. The commands decide whether a database is older, current or unknown from the `correlia` migration row and the account tables, and refuse anything they cannot place. Operator actions check the incidents a request names, then any stored result, before the storage check and before any replay. Every recovery message names only what can be observed now and never says to run again.

The eleventh design review asked for changes. On 2026-12-18 the owner chose to follow strategy R24 in this change and fixed the token rule: every flagged reset voids the first-admin token, and setup runs again after a key change while no admin exists. The twelfth review asked for changes again, mostly about partial scope. On 2026-12-18 the owner replaced the R24 choice: this change ships the scope check with the production scopes all and none only, and records R24 as the rule change 2 (teams) must implement. Frozen membership history, the bulk reload signal with a fresh snapshot, feed entries without an id, redacted hidden incident links and the alert team-label field move to change 2 as carried constraints. The key check gains a rotation number that every reset raises, so setup also runs again after the key returns to an earlier value. The other findings are fixed as the review asked.

The thirteenth design review asked for changes to behaviour this change ships. On 2026-12-18 the owner chose to fix every finding as proposed and run a fourteenth review. The scope check states three cases: `all` answers as before, `none` empties lists and refuses named objects, and the test double's scope empties reads while allowed actions return their usual results. One table settles a reset that races a first-admin entry. A setup whose reply was lost replaces only a token it can prove it wrote. A sign-out that races a session touch rereads the session and ends it. The owner also approved two admin rules: changes name their target by person ID, and `people.endSessions` on the caller's own ID is refused with `own_account`.

The fourteenth design review asked for changes again. On 2026-12-18 the owner made two choices and asked for the other findings to be fixed as the review asked, then a fifteenth review. First, a write that waits on a lock is re-checked only when the holder commits within the write's lock cutoff; after the cutoff the caller gets 503, nothing changes, and the caller may retry. Second, once a code request has started work that depends on the address, any failure gives the same answer an unknown address gets and sends no mail; a failed code entry answers `code_refused` and never signs anyone in. Setup after a restart or a lost commit now always runs under the first-admin lock.

The fifteenth design review asked for changes again. On 2026-12-18 the owner chose three things and asked for the other findings to be fixed as the review asked, then a sixteenth review. A code request or entry whose commit outcome is unknown still gets the ordinary answer or `code_refused`; the design now says what that commit may have left behind, and a session it made cannot be used because only a reply to a commit the server saw carries the cookie. Every code request and entry checks the service key once before it looks at the address, and again under its locks, so a key change gives every address the same answer. A stream whose session reads as expired closes, and the console asks who is signed in before reopening it.

The sixteenth design review asked for changes again. On 2026-12-18 the owner chose a stated margin over a watchdog: the caller always gets its answer by the call's deadline, and the database lets go of the call's locks within 500 ms after it, which tests measure from a separate connection. The owner also asked for the other findings to be fixed as the review asked, then a seventeenth review. Sign-outs the server answers unavailable now stay pending until a retry settles them, and a console tab asks who is signed in after the server restarts.

The seventeenth design review asked for changes again. On 2026-12-18 the owner dropped the 500 ms figure: the caller still gets its answer by the call's deadline, and the database's release is bounded by the time limits each step sets, with the real figure measured during the build. A call that waits for a lock now re-checks only once it holds the lock with time left, and otherwise answers 503 and changes nothing. A pending sign-out has its own browser-storage key, so a sign-in in another tab cannot erase it. The owner asked for the other findings to be fixed as the review asked, then an eighteenth review.

The eighteenth design review asked for changes again. On 2026-12-18 the owner chose that the call's deadline is the only time the change promises: how fast the database lets go afterwards is measured, not promised. A call that waited for locks gives its normal answer only once it holds all of them with time left to check again. Only the tab that signed out, and the next page load, retry a sign-out the server did not confirm. The owner asked for the other findings to be fixed as the review asked, then a nineteenth review.

The nineteenth design review asked for changes again. On 2026-12-18 the owner chose that a newly opened live stream is first checked on the next regular round after it opens, with no extra round, so its first check comes at most about 21 seconds after it opens. The owner also chose that the console records a sign-out as pending before it sends it, so a page closed mid-send leaves the sign-out to be sent on the next page load; if the browser refuses to store it, the page still sends it and shows a warning. The owner asked for the other findings to be fixed as the review asked, then a twentieth review.

The twentieth design review asked for changes again. On 2026-12-18 the owner chose that a session reset and the server's first start take one shared database lock before they look for the first-admin row, so a reset that runs while the server first starts can no longer miss the first admin's session. The owner also chose that every open console tab checks, before each request and every 2 seconds while a live list is open, whether its own session has a sign-out pending, and if so stops using it and shows the sign-in page without sending the sign-out itself. The owner asked for the other findings to be fixed as the review asked, then a twenty-first review.

The twenty-first design review asked for changes again. On 2026-12-18 the owner chose one console address per installation: the server refuses to start with more than one, because a browser keeps a pending sign-out only for the address that wrote it while the sign-in cookie is shared by every port of the host. A tab that cannot read the browser's storage stops using the session and says storage is blocked. The owner asked for the other findings to be fixed as the review asked, then a twenty-second review.

The twenty-second design review asked for changes again. On 2026-12-18 the owner chose that the installation records its console address in the database, so every server process must use the same one; a process configured with another address stays unavailable, and changing the address takes a reset that ends every session. The owner asked for the other findings to be fixed as the review asked, then a twenty-third review.

The twenty-third design review asked for changes again. On 2026-12-18 the owner chose that every request that uses a session also checks the recorded console address in the same database query, so a server still on an old address refuses sessions as soon as the address changes, rather than at its next periodic check. The owner asked for the other findings to be fixed as the review listed them, then a twenty-fourth review.

The twenty-fourth design review asked for changes again. On 2026-12-18 the owner chose that every sign-out also checks the stored service key and console address in its own database transaction, so a server still on an old secret answers "unavailable" instead of wrongly confirming that nobody is signed in, and the browser keeps retrying the sign-out. The owner asked for the other findings to be fixed as the review listed them, then a twenty-fifth review.

The twenty-fifth design review asked for changes again. On 2026-12-18 the owner chose two things. Each installation gets a random installation ID that is not a secret and never changes; a remembered sign-out records it, and only the same installation can confirm it, so another Correlia later served at the same address cannot clear it. Only one server process per installation serves the console page; other server processes run without it, and the test harness keeps the console's port once the installation has recorded it. The owner asked for the other findings to be fixed as the review listed them, then a twenty-sixth review.

The twenty-sixth design review asked for changes again. On 2026-12-18 the owner chose that the browser retries remembered sign-outs in rounds, so every one gets a turn before any failed one is tried again, and that a remembered sign-out whose record is damaged is never sent until the server confirms which installation its session belongs to; until then that session counts as signed out. The owner asked for the other findings to be fixed as the review listed them, then a twenty-seventh review.

The twenty-seventh design review asked for changes again. On 2026-12-18 the owner chose that the demo's mail sink also listens on the IPv6 loopback address and the demo prints that address next to the IPv4 one, so a browser on Windows can read the code; the interactive check signs in through it, and there is no separate command that prints the code. The owner asked for the other findings to be fixed as the review listed them, then a twenty-eighth review.

The twenty-eighth design review approved the design with changes. The owner asked for its required changes and one suggestion to be applied as the review listed them, with no further design review, and for the tasks to be written next.

### S1: The scope of change 1

- **Choice:** Exactly the roadmap's change 1: accounts, roles, invitations, sign-in by mailed code with its own mail setting, the first admin, sessions, the role check on every method, sessions required for the shipped lists and operator actions, and the sign-in and first-admin pages, with every listener kept local.
- **Rejected:** Folding teams into this change. Change 2 needs a full pull request of its own (R17).
- **Reversal cost:** medium.
- **Important:** yes, it changes what people see and binds change 2.
- **Chosen by:** user (roadmap split R17, 2026-12-18, and the task brief).

### S2: What stays out

- **Choice:** No teams, team scope, API keys, people screens, sessions screen, audit screen or first-use page here. The server side of a person's own sessions, admins ending a person's sessions, and ending sessions on removal or a lower role are in this change.
- **Rejected:** Leaving session ending to M4b. A removed person would keep working until their session expired.
- **Reversal cost:** low.
- **Important:** yes, it decides when a removed person loses access.
- **Chosen by:** user (the task brief: admins end all of a person's sessions, and removal or a lowered role ends them at once).

### S3: Machine credential files stay

- **Choice:** The incident and dead-letter machine credential files keep working until API keys replace them in M4b change 1. Dead-letter calls stay machine-only.
- **Rejected:** Removing them now. Automation would lose access before API keys exist.
- **Reversal cost:** medium.
- **Important:** yes, it binds M4b change 1.
- **Chosen by:** user (the task brief). The strategy's R23 records the timing as an agent choice the coordinator accepted; the brief states it as the owner's.

### S4: No email-domain auto-join

- **Choice:** Sign-in stays invitation-only. ADR 0009's optional allowed email domain is not built in M4.
- **Rejected:** Building the domain option now. It lets people in whom no admin chose.
- **Reversal cost:** low.
- **Important:** yes, it changes who can sign in.
- **Chosen by:** user (owner, 2026-12-18, question 8).

### S5: The simulator and mapping preview until change 5

- **Choice:** They keep today's local rule (loopback, development and test mode only, api or all process). The access table records them as local tools, and change 5 opens them to signed-in people. Without signing in, a local user in development or test mode can therefore resolve a stored event and see its labels and diagnostics, run active or draft rules against it, query configured targets, and apply an active mapping to supplied input. The evaluation bundle runs in development mode, but only the host's loopback reaches it. Production mode refuses both.
- **Rejected:** Requiring an admin session now. The simulate command would need its own sign-in for one change.
- **Reversal cost:** low.
- **Important:** yes, it decides who can call two methods.
- **Chosen by:** user (owner, 2026-12-18, question 9).

### S6: Gaps in the approved screens

- **Choice:** Until change 3 adds the left navigation, the person's name and a "Sign out" button sit in the existing top bar. Until M4b adds the first-use page, creating the first admin ends on Incidents.
- **Rejected:** Pulling the navigation or the first-use page into this change. R21 places the new frame in change 3.
- **Reversal cost:** low.
- **Important:** yes, it changes what people see.
- **Chosen by:** user (owner, 2026-12-18).

### S7: Mail in the evaluation bundle

- **Choice:** The bundle adds a pinned Mailpit mail catcher in Correlia's private network namespace, with its inbox at `http://localhost:18025`, relayed through `127.0.0.1:18025`, behind a password kept with the bundle's private files (changed after the second review because Compose has no private way to show a per-start password). The docs say the evaluation host is for one person.
- **Rejected:** Letting the bundle send mail to one outside SMTP server, which opens the first outbound path. A bundle without mail, whose only way in is a code read from the database, which is a path that real installs would not have.
- **Reversal cost:** low.
- **Important:** yes, it changes what the bundle runs (D25).
- **Chosen by:** user (owner, 2026-12-18, questions 10 and 15; Mailpit chosen as the catcher).
