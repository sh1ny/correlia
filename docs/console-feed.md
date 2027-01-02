# Console change feed

Everyone who reads the console feed is signed in. Viewers, operators and admins may
read it; a call without a valid session gets HTTP 401. [Sign in](sign-in.md)
describes the roles and how a session ends. Only the `api` and `all` roles answer
the console, in `development`, `test` and `production` mode.

In production the server listens on `127.0.0.1` only and does not check the peer or
the Host. A WebSocket stream, and every call that carries the cookie marker, is
refused with HTTP 403 when its Origin is not in `allowedOrigins`. See
[Production on one machine](sign-in.md#production-on-one-machine). For other computers an
[HTTPS site](sign-in.md#https-for-other-computers) in front checks the network and the name.

In development and test a session does not replace these local checks. Every
snapshot, feed and wake-up request must come from a loopback TCP peer,
including IPv4-mapped IPv6 loopback peers; forwarded-address headers are never trusted. The Host must name `localhost`,
`127.0.0.1` or `[::1]`. If present, Origin must be an HTTP origin with one of
those hosts. These checks also apply to WebSocket streams. Worker processes and
all other modes refuse console access; webhook ingress is unaffected.

## Alerts

`snapshot()` returns up to 500 firing alerts, ordered by severity and newest
firing time, with unknown firing times last, then id as a deterministic tie-breaker.
It includes an `omittedCount` and an opaque cursor. Both hold and count only alerts
that [the person's teams](#what-teams-change) allow. Snapshot rows and the
cursor come from the same repeatable-read database snapshot. `feed(cursor,
limit)` returns activity summaries in transaction-ID and sequence-ID order,
alongside current views of the affected alerts. The server clamps the page limit
to 1–1000; follow `nextCursor` while `more` is true. Apply alert views by version:
the current view can be newer than its activity entry, and an entry already
reflected in the snapshot can appear again.

A cursor encodes its transaction and sequence IDs as decimal text. Do not parse
or manufacture cursors: retain the returned string and send it back unchanged.
Invalid cursors are rejected; obtain a fresh snapshot. The feed has no
cursor-expiry response. The cursor can move on when a page is short or empty. It passes
everything below the watermark, including entries the person may not read.

The watermark is the oldest transaction active when the read's database snapshot
begins. Only activity strictly below it is returned, so a transaction committing
late cannot be skipped. `heldBack` indicates that committed activity this person may read
exists at or above the watermark. `more` also counts only activity this person may read. A long-held watermark is logged after 30 seconds.

`wakeUps()` is a notification stream, not a source of entries. While clients
are subscribed, each API instance polls the watermark at least every 500 ms and
coalesces wake-ups; a transaction that wrote no activity can release held-back
entries. Pull the feed on a wake-up and periodically even while the stream is
connected. After a dropped stream, reconnect and resume from the last cursor.

A stream belongs to the session that opened it. Sign-out on that device,
removal or expiry closes it with an error, within a minute at the latest. Correlia
checks the session every 30 seconds and closes the stream if 60 seconds pass
without a successful check, for example because the database does not answer.
Listening alone does not keep a session alive, but every snapshot and feed read
does. When a stream ends, ask `me.get` who is signed in before you open a new one.
After a new sign-in the last cursor still works.

While the API is still starting, it refuses a signed-in caller's snapshots,
feed reads and new streams with `ConsoleAccessDeniedException` and the message
`server_starting`. Wait a moment and try again. A list that is already open in
the console does this by itself.

## What teams change

A new incident belongs to the team that its correlation rule names, and an alert carries the
[team key of its last winning observation](ingest-pipeline.md#the-team-key-of-an-alert). An
installation admin [creates the teams](sign-in.md#manage-teams). Without teams everyone who is signed in reads every alert and incident.
Correlia's own notices and private notes have stricter rules, which the lists below give.

Correlia applies these rules to the snapshots and feeds of `alertConsole` and
`incidentConsole`, to `choices`, `members` and `refresh`, and to stored events in the
[rule simulator](ingest-pipeline.md#simulate-rules-against-an-event):

- An incident without a team is readable by everyone who is signed in. An incident
  of a team is readable by its members, with either role, and by installation admins.
- An alert follows the incidents it is in or was in that reached their threshold and
  have a team. The members of any of those teams may read it, and so may admins. An
  incident without a team does not make such an alert readable for others. If there is no
  such incident, the team key stored on the alert decides. An alert without a key, or with
  a key that no team has, is readable by everyone who is signed in.
- Whoever reads an incident reads all its members, also alerts that their Alerts list
  leaves out.
- Correlia leaves out hidden rows before it counts, sorts and limits. `members` and
  `refresh` answer `not_found` for a hidden incident, as for one that does not exist.

Correlia reads the person and their teams in the same database view as the rows. A
change of teams applies from the next read. The person does not sign in again.

If an incident is linked to incidents the person may not read, `linkedElsewhere` is
true and the console shows "linked elsewhere" once, last under Related. The reply
leaves out their numbers, direction, times and count. A merge, split or move that involves
a hidden incident loses its number too. An incident merged into a hidden one shows "Closed at"
and the time, without a name.

Both feeds decide with the current roles and rows, also for older activity:

- An entry for an alert or incident needs the right to read it now.
- A manual link gives an entry only if the person may read both incidents. A merge, split or
  move stays in the feed. `incidentConsole.feed()` leaves out the number of a hidden incident on the
  other side, and `alertConsole.feed()` never gives that number.
- `note_added` in `alertConsole.feed()` goes only to people who may read the note: operators of the
  incident's team, everyone with the `incidentOperator` role if it has no team, and admins.
  The entry has a time and a version, never the text or the author. `incidentConsole.feed()` never
  shows notes.
- Entries that belong to no alert or incident, such as a failed rule or a lost plugin, go only to
  installation admins and only through `alertConsole.feed()`.

These gaps remain:

- Cursors and wake-ups can hint that something happened in Correlia. They do not say what or to
  which team.
- An incident's version also counts notes and links that the person cannot see. A version that
  goes up without a new last change suggests one. A hidden link can also move the last change.
- `closedBy` still names the person who merged an incident into a hidden one, and
  `splitBy` the person who split an incident from a hidden one. The console does not
  show these names, but the reply holds them.
- What a person reads can hint at what they do not. A closed incident without "by hand"
  suggests a merge.

## When a person's roles change

`alertConsole.snapshot()`, `alertConsole.feed()`, `incidentConsole.snapshot()` and
`incidentConsole.choices()` return an `accessStamp`. In `incidentConsole.feed()` it is inside `window`. The stamp stands for the
person, their installation role and all their team roles. Every API process gives the same
stamp for the same roles, also when the list is empty. It is not a secret and gives no
access. Do not send it back.

A client that keeps rows must compare the stamp of every reply with the first one, before
it uses the reply. If they differ, it must drop everything it has read from both lists,
with the cursors, and take new snapshots. An old cursor does not lead to the earlier work of a
team the person has just joined.

The stamp does not show every change of access. It stays the same when a team gets a key that alerts
already carry, or when an incident reaches its threshold. Take a new Alerts snapshot
regularly, even if the stamp is the same.

The console compares the stamps itself. It checks each list every ten seconds, also the one that
is not on screen. When either list gets a different stamp, both start again at once. The console
clears the Alerts filter and any search text or opening times you did not apply. It resets the
selection, scroll position, held changes and expanded rows. It keeps the incident filters in the
address, including any search and opening times you applied.
The person stays signed in on the same page.

The new lists load while the console asks `me.get` for the current role. If that call gets no
answer, the lists keep working and the navigation shows the last confirmed role until the next successful check. If
the answer says that the session has ended, the sign-in page opens. A lost connection alone
clears nothing: the rows stay, marked with their age, until the server answers again. If the roles
changed in the meantime, the old rows disappear before the list shows "Live".

The console also replaces its whole Alerts list every 30 seconds, at every third ten-second check.
That shows changes that the feed does not report or that `heldBack` keeps out of it, so Alerts no longer
warns that recent changes may be missing. If a replacement fails, the console tries again at the
next check. A list with more than 500 alerts is replaced at every check, as before, which costs the
database more.

Upgrade all API processes together and reload open consoles. A console from an older version
ignores the stamp and keeps rows that the person may no longer read. A new console shows an error when an older server
leaves out the stamp, and tries again.

## Source names and IDs

A source with a [`name` in the active configuration](ingest-pipeline.md#name-a-source)
shows that name. A source without a name, or one that is
no longer in the configuration, shows its ID as described below.

- When a list is wider than 1,000 px, the Source column shows the name alone. Point at it to
  see the name and the whole ID. **Show full** adds the ID under the name.
- In a narrower list the whole ID always follows the name, and there is no **Show full**.
- A folded incident label shows only the name, also on a phone and after **Show full**. Open
  the incident to see the ID.
- With a keyboard, use **Show full** to reach the ID. The tooltip only opens with a pointer.
- You can select and copy the ID without the name.

A new, changed or removed name appears in the console without a reload. In Alerts it can take
up to 30 seconds, until the next full replacement of the list. It appears sooner if the alert itself changes.
The two lists can show different names until both have been read again. A disconnected
console keeps the last names it read, and so do rows that wait behind **Show changes** and
an incident that is no longer listed. A rename is not marked as a change.

The Alerts filter searches the name as well as the summary, severity and full ID. Upper and
lower case do not matter for a name. A search for an ID can therefore find a row that shows only a name.

`sourceName` on alerts and incident members and `namespaceSourceName` on incidents carry the
names. Both are missing when there is no name. They come from the configuration that is
active at the read, also for old rows. Everyone who may read the row gets them.
Links, feed entries and notices contain no names.

When a list is wider than 1,000 px, it shows the last eight characters of the IDs of unnamed
sources by default. The navigation takes 216 px of the window, so that is a window wider than 1,216 px. A short ending is not a unique identifier outside this page. If
two IDs this page has received have the same ending, an unnamed source with that ending
appears with its whole ID. A named source keeps its name alone.
Select **Show full** to see and copy complete IDs in either list; use them
in configuration and support requests. In a narrower list the alert rows
and expanded explanations always show complete IDs. Folded incident
labels of unnamed sources stay short unless the ending collides. The
console does not show the kind of a source.

## Incidents

For a local checkout, run `mise run build:web`, then start the server with
`mise run run`. If you built the console after starting the server, restart
the server. Open `http://localhost:8082/incidents` or use your configured web
port. The [Compose bundle](../tool/evaluation/bundle/README.md) already
includes the console and uses port 18082.

Sign-in opens **Incidents**, and so does the root path `/`. Use `/alerts` to open
Alerts directly. An unknown path also opens Alerts.

**Incidents** and **Alerts** are under Watch in the navigation on the left. The number beside each
one says how many incidents are open and how many alerts are firing. A list that has not loaded
has no number. The bottom of the navigation shows your email address, your role in the
installation and **Sign out**. In a window up to 900 px wide, select the menu button at the top left
to open the same navigation. Escape, **Close navigation** or a tap beside it closes it.

Select an incident row to expand it in the list. The expansion shows why its
alerts were grouped, which alerts are firing or have left, and any related
incidents. Select **Show 200 more** when more member alerts are available.
When **Show them** appears, select it to add newly joined alerts to the
displayed members. A related incident number links to that incident only if
it is in the current list.

Above the list you choose which incidents it shows and in which order. A list narrower than
680 px keeps these choices behind **Filters**. That width grows with the text size of the browser.

| Choice | Values |
|---|---|
| Status | **Open and ended**, **Open only**, **Ended only**. Ended incidents are resolved or closed. |
| Severity | **Any severity**, **Critical only**, **Error and above**, **Warning and above** |
| Team | **Any team**, **My teams**, **No team** or one team |
| Owner | **Any owner**, **Acknowledged by me**, **Not acknowledged** or one person |
| Rule | **Any rule** or the rule that opened the incident |
| Source | **Any source** or the source of any current or past alert in the incident |
| Order | **Most severe first**, **Newest first**, **Last change first** |
| Group | **Not grouped**, **By team**, **By rule**, **By owner** |

- The choices in the table apply at once. The server searches every incident you may read. **Clear filters** resets
  every other choice, the search and the opening time and keeps the order and the group.
- Team, Owner, Rule and Source show at most 50 names. Type the start of a name to find the others. For a team you
  can also type the key, and for a source the ID. Your text changes the list only when you select a name.
- If the name of a team does not match its key, the key stands beside it. A chosen name that you may not read or
  that does not exist shows as not available, for example **Team not available**.
- Severity compares the current severity of an open incident and the peak severity of an ended one, so
  a resolved incident can match **Critical only** although its row now shows no severity.
  Unknown counts as below warning.
- The order applies to open incidents. Ended ones follow them, last change first.
- A group puts open incidents with the same team, rule or owner together under a heading. The group with
  the first incident in the chosen order comes first. Inside a group the order stays as chosen. Ended incidents
  follow without headings.
- The number in a heading counts every open incident of the group that matches. "2 of 4 shown" means
  that the other two are behind the limit of 500. If a whole group is behind it, the last line says "At
  least one group is missing."
- If two teams have the same name, their headings also show the team key. Incidents without a team
  come under **No team** and those without an owner under **Not acknowledged**.
- The address holds the choices, for example `/incidents?st=open&severity=error&sort=new&group=team`. You can
  bookmark or send it. Everyone who opens it sees only the incidents they may read. If the console does not
  understand an address, it shows no incidents and offers **Show all incidents**.
- Incidents and Alerts have separate filters. The numbers in the navigation count everything you may
  read, with or without filters.
- An expanded incident that stops matching stays open with a notice until you collapse it.
  Its details no longer update.

The list shows up to 500 incidents that have reached their rule's threshold. If more match, the
status line and the last line say how many are missing. Without filters the list also counts the groups
below their threshold, which have no rows. Counts and visible values keep updating while the console
holds changes to the row order. Select **Show changes** when it appears to apply the new order.

![An expanded incident showing why its alerts belong together](screenshots/incident-open.png)

[Team access](#what-teams-change) applies to both lists and their live updates.
To acknowledge, close, merge, split or link incidents, or to read and add private notes,
use the [incident operator RPC](ingest-pipeline.md#incident-operator-rpc). The browser
has no controls for those actions.

### Search by text and opening time

Type up to 128 characters and press Enter or **Search**. Correlia looks for that text in the
incident number, opening rule, shared values such as a host, owner and current summaries of
current and past member alerts. If only a summary matches, the row says **Found in a current
alert** or **Found in a past alert**. To find a source by name, use **Source** instead.

Select **Any opening time**. Enter **From**, **Before** or both, then select **Apply**.
Use your computer's local time. `14:05` means today, and `2026-12-30 14:05` names a day.
If the clock went back and the time occurred twice, choose which one you mean.
The range includes **From** but excludes **Before**. Only the original opening counts,
not a later reopening or the time the incident reached its threshold.

Until you submit the text or apply the times, the list still uses the previous values.
Never search for secrets. The [address and browser history](sign-in.md#sign-out) keep the
search text even after sign-out.

### Choose or save a view

Select the button beside **Incidents**. The menu lists views without counts.

- **All incidents** restores the default filters, order and grouping.
- **Waiting for my teams** shows unacknowledged open incidents in teams you belong to.
  Even an admin must be a member for a team to count here.
- **Acknowledged by me** shows open incidents you own. The owner filter with the same
  name can also find ended incidents.

To make a view, choose **Open only**, **Error and above** and **By rule**. If no view
matches, the button says **No view**. Select **Save as view** (**Save** in a narrow space),
enter a name and select **Save view**. Only applied choices count. Opening times stay fixed
to their dates. The view follows your account across browsers.

![A saved view of open incidents grouped by rule](screenshots/incidents-grouped.png)

You can keep ten [personal views](sign-in.md#saved-incident-views). To share the choices,
send the address. It contains neither the view name nor its ID. **My teams** and
**Acknowledged by me** refer to the person who opens it.

![The view menu with Urgent by rule selected and no counts beside the names](screenshots/incident-views.png)

To rename a personal view, open it, reopen the menu and choose **Save as view**.
Save a copy under the new name. Then choose **Remove a view**, select the old name
and confirm with **Remove view**. Removal leaves the filters in place.

If you already have ten views, the menu hides **Save as view**. Copy the address
before you remove the old view. Check the filters and save them under the new name.
You cannot undo removal.

### Incident read API

Both lists use `alertConsole.wakeUps()`.

- `incidentConsole.snapshot(query: …)` returns at most 500 incidents that match the
  [query](#incident-list-query), have reached their threshold and that [the person's teams](#what-teams-change) allow. Open incidents come first: critical, error, warning, unknown,
  info, then none; newest opening time first within each severity. The most
  recently changed ended incidents fill the remaining places. Incident numbers
  break ties. This sort does not change the stored current or peak severity.
- `incidentConsole.feed(cursor, limit, query: …)` clamps the limit to 1–1,000. The browser
  asks for 200. Each page contains the current window and all four totals, even
  if the change affected only a hidden count. Activity is ordered by transaction
  ID and then activity ID, strictly below the transaction watermark. Entries for alerts,
  notes, groups below their threshold and hidden incidents take no place on a page. An incident
  projection can be newer than the accompanying activity. Counts, projections
  and cursor come from one database view.
- The query changes only the window. Entries, updates, `more`, `heldBack` and the
  cursor are the same for every query, so one cursor works with all of them. A page can
  hold updates for incidents outside the window. Do not add those to the list.
- `owner`, `closedBy` and `splitBy` are text to display, not IDs. If the record
  names a person, the reply gives their current email address. Every signed-in
  role gets it, viewers included. `ownerRemoved`, `closedByRemoved` and
  `splitByRemoved` are true if that person no longer has access to Correlia. A
  removed person keeps their address here, and inviting the same address again
  clears the flag. Old machine names and IDs that match nobody stay as stored.
  Once a split-off incident ends, `splitBy` holds the stored ID again.
- An invitation or removal writes no incident activity and sends no wake-up. It shows in the
  next successful read. The console reads at least every ten seconds while
  it is connected.
- An older console ignores the three flags and shows only the address. An older server sends
  IDs and no flags, which counts as false.
- The four totals are crossed open, crossed ended, uncrossed open and uncrossed
  resolved, each without incidents the person may not read. A group that was
  closed or merged before crossing counts in none.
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
  If the namespace is the ID of a named source, the label and the
  explanation show that name, also for such an early namespace. The Source
  column shows the member's own source. When the rule and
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
  `not_found` for a missing incident, an uncrossed one and one the person may not
  read. A crossed
  incident outside the 500 can still be read; the cap is not access control.
- Each API process admits at most two incident reads at once. Retry
  `console_read_busy` rather than clearing the current display. An admitted
  read has a two-second budget including connection acquisition. A failed
  read returns no partial rows or counts. A feed read from an old cursor can fail each time with
  `console_read_failed`, because it must search all activity since then. Take a new snapshot
  instead of repeating it. The console does this at its next check. The first load is tested with up
  to 100,000 retained incidents. Above that, reads can exceed the budget
  and fail. A member page or refresh also fails if it would return more
  than 16,384 combined Related and “Also in” references.
- On reconnect or cursor rejection the Incidents list takes one current
  snapshot and refreshes expanded rows; Alerts still resumes from its
  existing cursor, unless its full replacement is due. If an incident feed page reports `more`, the browser
  replaces its position with a fresh snapshot. A successful current incident
  read is live even when `heldBack` is true, and so is a successful Alerts read. "Delayed"
  means that a list has had no answer for 30 seconds. The console gives up on a single call after 20
  seconds and then shows "Offline", so a server that stops answering usually leads there first. The console asks `me.get` before it opens a
  broken stream again. An ended session clears both lists and opens the sign-in
  page. A refusal by the local checks clears both lists until the reader chooses
  **Try again**. The console treats the reply `server_starting` as a lost
  connection, keeps its rows and tries again.

Last change is the recorded time of the latest visible incident version,
not the row's write time. A manual link moves it; a note does not. Reopen times
are observed times, not the time an activity entry was recorded. Older data is not backfilled.
The browser receives only the fields needed for display: no credential, note,
raw alert payload, internal lock key or rule body. Grouping values that appear
on-screen do not go into console access errors, logs or output messages.

### Incident names

`incidentConsole.choices(kind, prefix)` finds the teams, people, rules and sources that the person
can filter incidents by:

```json
{"kind": "team", "prefix": "stor"}
```

| `kind` | What the answer can contain |
|---|---|
| `team` | Every team whose incidents the person may read, also one without incidents. |
| `owner` | People who own a readable incident, by email address, also people who no longer have access. |
| `rule` | Opening rules of readable incidents. |
| `source` | Sources of the current and past alerts in readable incidents. |

- Only incidents that have reached their threshold count, whatever the list shows at the moment.
- `items` holds at most 50 names with their `kind`, `id` and `label`. `more` is true if others match.
  Type more of the name to reach them. `accessStamp` is the [stamp of the lists](#when-a-persons-roles-change).
- `prefix` is plain text that starts the name, the key of a team or the ID of a source. An empty one matches
  all names. Upper and lower case do not matter for A to Z. For other letters the locale of the database decides.
- An exact key, ID or address comes first. The others follow by name and then by ID.
- A prefix can have up to 254 characters and no control characters. A wrong one gives HTTP 400 and the code
  `invalid_choices`, without the text. The call uses one of the two read places of the process, so it can also
  answer `console_read_busy` or `console_read_failed`.
- The console does not repeat a busy call by itself. The menu offers **Try again**. This happens often when many
  people read at once. In a test with 30 open lists and a change every second, 10 of 45 calls returned names,
  and 6 of 45 while five of the lists also searched for a text.
- Sources cost the most, because the server looks at every alert of the readable incidents. With 25,000 incidents
  and a million alert links, one call took about 0.2 to 0.3 seconds, and a list filtered by a source with most
  of the alerts took about 0.1 seconds longer for an admin. That is not a promise.

### Saved incident views

Every `snapshot` and the `window` of every `feed` has `savedViews`, the views that the signed-in
person saved. Each has an `id`, a `name` and a `description`, and they come in the order of their
names. The list is empty when the person saved none. An older server leaves the field out.

- `incidentConsole.saveView(name, description)` saves one view. The name has 1 to 64 characters after
  spaces at both ends are removed, and no control characters. The description is the address of the
  list, such as `/incidents?st=open&q=disk`, with up to 4,096 bytes. Correlia keeps it as sent and
  does not check what it names.
- `incidentConsole.removeView(id)` removes one view. It also succeeds when the ID is wrong, already
  removed or someone else's, and then it removes nothing.
- A refused save gives one code, the first of `invalid_view_name`, `invalid_view_description`,
  `duplicate_view_name` and `view_limit`. Two names that differ only in upper and lower case are the
  same. "All incidents", "Waiting for my teams" and "Acknowledged by me" are always taken. Each
  person can have ten views.
- If the answer to a save does not arrive, read the list again before you repeat it. The view may
  have been saved.

Nobody can read or change another person's views with these calls, and an admin cannot either. A view
gives no access: whoever opens its address sees only what their own roles allow. Saving and removing
add no activity and send no wake-up, so other open consoles of the same person show the change at
their next read. [Saved incident views](sign-in.md#saved-incident-views) describes what removing a
person and restoring a backup do to them.

### Incident list query

Both list calls take an optional `query`. It has three required fields:

| Field | Values | Meaning |
|---|---|---|
| `status` | `all`, `open`, `ended` | Ended means resolved or closed, also by a merge. |
| `severity` | `any`, `critical`, `error`, `warning` | The lowest severity that matches. `error` also gives critical, `warning` gives all three. |
| `sort` | `severity`, `newest`, `changed` | The order of the open incidents. |

Without a query you get `all`, `any` and `severity`. For example, this body asks for open
incidents of error and above, newest first:

```json
{"query": {"status": "open", "severity": "error", "sort": "newest"}}
```

- Severity compares the current severity of an open incident and the peak severity of
  an ended one. An open warning that was critical earlier does not match `critical`. After it
  closes it does. Incidents with severity unknown, info or none match only `any`.
- `severity` orders open incidents as described above. `newest` puts the latest opening
  time first. `changed` puts the latest visible change first. Private notes do not count as a
  change, and incidents without a visible change come last.
- Ended incidents always follow the open ones and always have the latest change first.
- `matchedOpen` and `matchedEnded` count all matches before the limit of 500. A category that
  the query leaves out has zero. `openTotal`, `endedTotal`, `hiddenOpen` and `hiddenResolved`
  keep counting everything the person may read. To find how many matches are missing from
  the window, subtract its open and ended rows from the two counts.
- A value that is not in the table, or a query without one of its fields, fails. The server
  does not use a default instead.
- Three more fields are optional. If one is absent, it restricts nothing:

  | Field | Meaning |
  |---|---|
  | `q` | Text to find, 1 to 128 characters after the spaces around it are removed. Control characters are refused. |
  | `from` | Only incidents that opened at this time or later. |
  | `until` | Only incidents that opened before this time. |

  ```json
  {"query": {"status": "all", "severity": "any", "sort": "severity", "q": "disk", "from": "2026-12-30T14:10:00+01:00", "until": "2026-12-30T18:00:00Z"}}
  ```

- `q` is plain text: `%`, `_` and `*` stand for themselves. It must appear inside one of these
  values: the incident number, the opening rule, a shared value, the owner as displayed, or the
  current summary of an alert that is or was in the incident. Upper and lower case do not
  matter for A to Z. For other letters the locale of the database decides, so `KÖLN` finds `köln` in
  the Compose bundle (`en_US.utf8`) but not in a database with the locale `C`.
- A time needs seconds and `Z` or an offset such as `+01:00`. It can have up to nine decimal places
  and Correlia compares all of them. Only the opening time counts. A later threshold, reopening or end
  does not.
- Searches and all other incident reads share the two reads that each API process admits at once.
  With a very long alert history, other lists refresh less often while several people search.
- `summaryMatches` tells why an incident is in the answer if only the summary of an alert has the text.
  It maps the incident number to `true` if such an alert is in the incident now, and to `false` if all of them have
  left. Incidents that match by another value are not in it. The server always sends the map, also when it is empty. Updates
  outside the window have no reason.
- A wrong value gives HTTP 400 and an `IncidentConsoleException` before the server reads any list. The code is
  the first that applies of `invalid_q`, `invalid_from`, `invalid_until` and `until_not_after_from`.
  The answer never repeats the value.
- If you sent `q`, `from` or `until` and the answer has no `summaryMatches`, the server is older and
  ignored them. Do not use that answer.
- Upgrade the server first, then reload open consoles or restart your program. A new console on
  an older server shows an error for a search and never the unfiltered rows. If you go back to an
  older version, take the three fields out of saved calls and links. An older console refuses a
  link that has them. The search stores nothing and changes no table.
- `group` is optional too: `team`, `rule` or `owner`. It adds counts and team names and changes
  nothing else. The incidents, their order, the limit and the totals stay the same.

  ```json
  {"query": {"status": "open", "severity": "error", "sort": "newest", "group": "team"}}
  ```

- `groupCounts` maps the number of each open incident in the window to the size of its group.
  The size counts every open match in that group, also those behind the limit of 500. Incidents
  without a team form one group, and so do those without an owner. Two people with the same displayed address count as one owner.
  Ended incidents and updates outside the window are not in the map. The server always sends the
  map for a grouped query, also when it is empty.
  Counting reads every match, so a grouped read costs a little more. On one test machine with 25,000
  incidents and a million alert links, it added at most about 50 ms to one call. That is not a promise.
- With `group: team`, each incident of a team carries `teamKey` and `teamName`, also in updates and also
  when it has ended. The key tells two teams with one name apart. Other queries leave both fields out.
- If you sent `group` and the answer has no `groupCounts`, the server is older and ignored it. Do not use
  that answer.
- To upgrade, replace all servers first, then reload open consoles. While old and new servers answer
  side by side, a grouped list can change between results and an error, but it never shows without its groups.
  **Not grouped** works at once. To go back, restore and reload the earlier console before the servers.
  Grouped links show "This link does not work" until you upgrade again. Grouping stores
  nothing and changes no table.
- `team`, `owner`, `rule` and `source` are optional too. Each keeps only the incidents that match one exact
  value, and together with the other fields all of them must match:

  | Field | Values |
  |---|---|
  | `team` | `mine` for the teams in which the caller has a role, `none` for incidents without a team, or `key:` and the exact team key, such as `key:storage`. |
  | `owner` | `me`, `free` for incidents that nobody has acknowledged, or a person's ID. |
  | `rule` | The ID of the opening rule. |
  | `source` | The ID of the source of any current or past alert in the incident. |

  ```json
  {"query": {"status": "open", "severity": "any", "sort": "newest", "team": "key:storage", "owner": "free"}}
  ```

- Get the IDs from [`choices`](#incident-names). `mine` and `me` mean whoever makes the call. An installation admin
  reads every team, but `mine` gives only the teams they belong to. An owner who is not a known person matches no ID.
- `selectedNames` gives the current name of each chosen ID that the caller may read, also when no incident matches.
  The server always sends it for these fields, also when it is empty. `mine`, `none`, `me` and `free` have no entry.
- An ID that does not exist and one that the caller may not read get the same answer: no matches and no name.
- A wrong value gives `invalid_team`, `invalid_owner`, `invalid_rule` or `invalid_source`, in this order and
  after the errors above.
- If you sent one of the four and the answer has no `selectedNames`, the server is older and ignored it. Do not use
  that answer. Upgrade all servers before the consoles, and go back in the opposite order. Until then a list with
  these filters shows an error. The filters store nothing and change no table.
- Rights apply before the search and before groups are counted, so a match, a count or an error never tells about an incident or
  alert the person cannot read. The text itself has less protection. In the console it is part of
  the address, so it stays in the browser history and in every shared link. A server or proxy that
  logs addresses also logs the text. Do not search for secrets.
- An older server has no `matchedOpen` and `matchedEnded`. If you sent anything but the
  defaults and either count is missing, do not use the reply.
