# Console change feed

Every console read and stream needs a signed-in person (see
[Sign-in and sessions](#sign-in-and-sessions)). Only the `api` and `all` roles
serve them; a worker answers 404 to a call and `endpointNotFound` to a stream.
A call without a session gets HTTP 401 with an empty body. The API, web and
Insights listeners stay on the local machine. A request whose Host does not
name `localhost`, `127.0.0.1` or `[::1]`, or whose Origin is present and is not
the one configured console origin, gets HTTP 403 with an empty body before any
method runs. These checks also apply to WebSocket
streams, and forwarded-address headers are never trusted. Webhook ingress is
unaffected.

## Sign-in and sessions

A person signs in with an emailed code: `signIn.requestCode(address)`, then
`signIn.enterCode(address, code)`, whose reply sets the session cookie. Only
invited addresses get a code. The first admin claims the installation with a
one-time token from `access first-admin-token` (or from the server log when
`firstAdmin.printTokenAtStart` is on) and a code sent to their address. An
admin invites others with `access invite <address> <role>` or `people.invite`,
reads them with `people.list` and ends a person's sessions with
`people.endSessions`; the console's people page comes in M4b.
The server sends codes through the `signInMail` block of the run-mode config;
without it, a code request answers `mail_not_configured`.

A session ends at sign-out, 12 hours after its last use, or when it is ended.
If an earlier session may still be live (after a `session_changed` answer, a
lost sign-in reply or a lost sign-out), a person who can call the API lists
their sessions with `sessions.listMine` and ends one with `sessions.end`. A
person who cannot asks an admin to run `people.endSessions` for them, which
ends every session they have, or waits 12 hours. The console gains a sessions
screen in M4b.

### Setting up sign-in on a native install

1. Set `serviceSecret` (at least 32 characters) in the run mode's section of
   `config/passwords.yaml`, or through `SERVERPOD_SERVICE_SECRET`. Every `api`
   and `all` process and every `access` command needs the same value. A missing
   or short secret stops startup with a message naming the key.
2. Set one console origin in `allowedOrigins` of the run-mode config, the same
   in every `api` and `all` process.
3. Add a `signInMail` block to the run-mode config:

   ```yaml
   signInMail:
     host: mail.example.org
     port: 587
     sender: correlia@example.org
     security: starttls   # starttls, tls, or none (none only for a loopback host)
     user: correlia       # optional; only with starttls or tls
     maxPerHour: 2000     # optional; the default is 2000
   ```

   When `user` is set, put its password under `signInMailPassword` in the same
   section of `config/passwords.yaml`. An unknown key, a bad value, or a
   password without a `user` stops startup with a message naming the key,
   never the password.
4. Start the server. While no admin exists it prints one line on standard
   error with the first-admin page and a one-time token. With
   `firstAdmin.printTokenAtStart: false` it logs only that no admin exists;
   run `access first-admin-token` as the service user to get a new token. The
   token is a secret: whoever reads it first can start the claim with any
   mailbox. Keep it out of shared logs, and run `access first-admin-token`
   again to replace a token that may have leaked.
5. Open the first-admin page, enter the token and your address, and enter the
   code that arrives. You are then the admin, and the token stops working.

**Changing the service secret.** Change it everywhere and restart every
process. Each then waits as not ready (`/startupz` names the check) and refuses
calls. Run `access end-all-sessions --accept-new-service-secret` once with the
new secret. It ends every session, voids every pending code and first-admin
claim, and voids the first-admin token. Every process becomes ready within
about 12 seconds; while no admin exists, it then writes a new token. Without the
flag the command refuses a different secret and changes nothing. Do this when
the secret may have leaked: a stolen secret together with a copy of the
database lets someone test codes offline.

**Changing the console origin.** Change `allowedOrigins` everywhere and restart
every process, which then waits as not ready. Run
`access end-all-sessions --accept-new-console-origin` once. It ends every
session, voids every code and the claim, and records the new origin; it keeps
the first-admin token. The two flags combine. A plain
`access end-all-sessions` ends every session and voids every code without
changing the secret or the origin.

### The single-user host

Until M10 a native run is for one person. Loopback does not separate the users
of one host. This is what a local program can do with each thing it may hold:

| A local program holding | Can |
|---|---|
| no session | ask for a code for any address and spend the shared wrong-entry budget; in development or test mode, until M4 change 5 gives them roles, also run the rule simulator, which shows a stored event's labels and diagnostics, and the mapping preview (both answer only on an `api` or `all` process, to a loopback caller with no `Origin` or the console origin) |
| an unused code | sign in its own address while the code is live |
| the first-admin token, while no admin exists | start the first-admin claim with any mailbox |
| a session cookie or session secret | act as that session until it ends |
| a session's public handle alone | nothing: it signs nobody in |
| the inbox password of a mail catcher | read the codes in that inbox |
| the service secret | verify codes and open Insights |
| a machine credential | act within that credential's scope |
| the service user's account | act as the server itself, including standing in for the database the `access` commands connect to, which gives it nothing beyond the database password it can already read |

These conditions also apply:

- A service on another port of the same host name receives the console's
  cookie. A different cookie name does not stop that.
- Script running on the console's origin can make calls through the browser
  without reading the cookie.
- Any local caller can spend the shared wrong-entry budget of 100 wrong codes
  per 10 minutes. Every code entry is then refused until the window ends, for
  up to 10 minutes. Wait for the window to end. If it keeps happening, find and
  stop the local program that sends wrong codes.
- A code request gives the same answer for every address, but not in the same
  time.
- Correlia writes a code or token into only four outputs: the code mail, the
  sign-in `Set-Cookie` header, the output of `access first-admin-token` and
  the native start's token line. Mail readers, the browser's cookie transport
  and test harness files are outside these four and keep what they receive
  under their own rules.
- A mail sink without a password, such as the demo's, shows every code to
  every local caller.
- Raising a person's role also raises their live sessions and any pending
  code. If you suspect a copied session or code, end that person's sessions
  first with `people.endSessions`, which also voids the pending code, and then
  raise the role. This does not help when someone else controls the person's
  mailbox.

## Alerts

`snapshot()` returns up to 500 firing alerts, ordered by severity and newest
firing time, with unknown firing times last, then id as a deterministic tie-breaker.
It includes an `omittedCount` and an opaque cursor. Snapshot rows and the
cursor come from the same repeatable-read database snapshot. `feed(cursor,
limit)` returns activity summaries in transaction-ID and sequence-ID order,
alongside current views of the affected alerts. The server clamps the page limit
to 1–1000; follow `nextCursor` while `more` is true. Apply alert views by version:
the current view can be newer than its activity entry, and an entry already
reflected in the snapshot can appear again.

A cursor encodes its transaction and sequence IDs as decimal text. Do not parse
or manufacture cursors: retain the returned string and send it back unchanged.
Invalid cursors are rejected; obtain a fresh snapshot. Activity is retained
indefinitely in M1, so there is no cursor-expiry response.

The watermark is the oldest transaction active when the read's database snapshot
begins. Only activity strictly below it is returned, so a transaction committing
late cannot be skipped. `heldBack` indicates that committed activity exists at
or above the watermark. A long-held watermark is logged after 30 seconds.

`wakeUps()` is a notification stream, not a source of entries. While clients
are subscribed, each API instance polls the watermark at least every 500 ms and
coalesces wake-ups; a transaction that wrote no activity can release held-back
entries. Pull the feed on a wake-up and periodically even while the stream is
connected. After a dropped stream, reconnect and resume from the last cursor.

Streams opened while the API is still starting are retained: starting the
watermark subsystem schedules polling for those existing subscribers too.

## Source IDs

Above 1,000 px both lists show the last eight characters of source IDs by
default. A short ending is not a unique identifier outside this page. If
two IDs this page has received have the same ending, both appear in full.
Select **Show full** to see and copy complete IDs in either list; use them
in configuration and support requests. On narrow screens the alert rows
and expanded explanations always show complete IDs. Folded incident
labels stay short unless the ending collides. The Alerts filter still
searches the full ID. The console does not show a source name or kind.

## Incidents

For a local checkout, run `mise run build:web`, then start the server with
`mise run run`. If you built the console after starting the server, restart
the server. Open `http://localhost:8082/incidents` or use your configured web
port. The [evaluation bundle](../tool/evaluation/bundle/README.md) already
includes the console and uses port 18082.

Select **Incidents** to switch from Alerts. The root path `/` opens Alerts.
Select an incident row to expand it in the list. The expansion shows why its
alerts were grouped, which alerts are firing or have left, and any related
incidents. Select **Show 200 more** when more member alerts are available.
When **Show them** appears, select it to add newly joined alerts to the
displayed members. A related incident number links to that incident only if
it is in the current list.

The list shows up to 500 incidents that have reached their rule's threshold.
Groups below threshold are counted but do not get rows. Counts and visible
values keep updating while the console holds changes to the row order.
Select **Show changes** when it appears to apply the new order.

The browser cannot change incidents or read notes. Use the separate
[incident operator RPC](ingest-pipeline.md#incident-operator-rpc) for those
operations. Incident reads use the same local-only guard as Alerts before
validating the request and do not accept machine credentials.

### Incident read API

Both lists use `alertConsole.wakeUps()`.

- `incidentConsole.snapshot()` returns at most 500 incidents that have reached
  their threshold. Open incidents come first: critical, error, warning, unknown,
  info, then none; newest opening time first within each severity. The most
  recently changed ended incidents fill the remaining places. Incident numbers
  break ties. This sort does not change the stored current or peak severity.
- `incidentConsole.feed(cursor, limit)` clamps the limit to 1–1,000. The browser
  asks for 200. Each page contains the current window and all four totals, even
  if the change affected only a hidden count. Activity is ordered by transaction
  ID and then activity ID, strictly below the transaction watermark. The cursor advances
  over hidden and note-only entries without returning their details. An incident
  projection can be newer than the accompanying activity. Counts, projections
  and cursor come from one database view.
- The four totals are crossed open, crossed ended, uncrossed open and uncrossed
  resolved. A group that was closed or merged before crossing counts in none.
  The two uncrossed counts cover all retained groups, not just the 500. The
  screen may hold changes to the reading order while its counts and displayed
  values update. A frozen expansion outside the window is not a current row.
- `incidentConsole.members(incidentId)` takes a 50-row first page; send its
  `nextCursor` for pages of up to 200. Firing memberships precede departed ones,
  then sort by display severity, first join time and alert ID. The first call
  captures a placement ceiling. To accept later joins, send that ceiling as
  `afterPlacement` without a cursor and use the new ceiling on its reply.
  `refresh(incidentId, alertIds, includeRelated: …)` returns current facts for
  up to 200 distinct loaded alert IDs, without repositioning them.
- No transaction or copy survives a member request. A new join outside the
  accepted interval does not invalidate its cursor. A reorder inside that
  interval returns `stale_member_page`. Start again with the same placement
  bounds and at most 10,000 excluded alert IDs already on display. Continue
  with the new cursor and skip any remaining duplicates by alert ID. Keep the
  old display until a usable page arrives. An alert record that no longer
  exists does not erase its membership. An old membership without a recorded
  departure reason says only that it left.
- An incident retains its opening `namespace`. Null means the rule groups
  across namespaces. A source-shaped ID identifies the default per-source
  scope; a configured name can cover several sources. Early format-1
  configurations could use a source-shaped string as a namespace name.
  The Source column shows the member's actual source ID. When the rule and
  shared-value text match on displayed rows with different scopes, the
  console labels each one except incidents split off by hand. A split can
  neither show nor cause a label. Its expansion names the incident whose
  grouping it keeps. Labels change with the rows, by **Show changes** or
  when the reader is idle. Folded rows show the values recorded at opening.
  Alerts merged in by hand may not share them. If an incident with several
  members was not split off, the expansion qualifies the grouping
  explanation once Related shows an incoming merge. Until then it uses the
  ordinary explanation. If a source is later
  configured with a different namespace, its new alerts group separately;
  the console does not detect this change. The source display control
  changes an ID in the expansion, not in the folded row. A source ID seen
  in an incident's namespace also counts toward ending collisions.
- Incident and alert IDs are decimal strings, not browser numbers. Cursors
  are opaque and limited to 256 ASCII bytes. Member and refresh reads return
  `not_found` for both a missing incident and an uncrossed one. A crossed
  incident outside the 500 can still be read; the cap is not access control.
- Each API process admits at most two incident reads at once. Retry
  `console_read_busy` rather than clearing the current display. An admitted
  read has a two-second budget including connection acquisition. A failed
  read returns no partial rows or counts. The first load is tested with up
  to 100,000 retained incidents. Above that, reads can exceed the budget
  and fail. A member page or refresh also fails if it would return more
  than 16,384 combined Related and “Also in” references.
- On reconnect or cursor rejection the Incidents tab takes one current
  snapshot and refreshes expanded rows; Alerts still resumes from its
  existing cursor. If an incident feed page reports `more`, the browser
  replaces its position with a fresh snapshot. A successful current incident
  read is live even when `heldBack` is true. Only Alerts shows the held-back
  notice, after 30 seconds of successful, held-back reads with no alert
  change or snapshot reload. Access refusal clears both tabs until the
  reader explicitly retries.

Last change is the recorded time of the latest visible incident version,
not the row's write time. A manual link moves it; a note does not. Reopen times
are observed times, not the time an activity entry was recorded. Older data is not backfilled.
The browser receives only the fields needed for display: no credential, note,
raw alert payload, internal lock key or rule body. Grouping values that appear
on-screen do not go into console access errors, logs or output messages.
