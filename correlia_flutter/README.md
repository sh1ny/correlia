# Correlia console

The Flutter web console. It has two live lists, `/alerts` and `/incidents`, and two sign-in
pages, `/sign-in` and `/first-admin`. [People and sign-in](../docs/sign-in.md) explains the
sign-in pages. `/` also opens the incidents.

The address says which incidents the list shows, so you can bookmark it or send it to somebody:

| Key | Values | Without it |
|---|---|---|
| `st` | `all`, `open`, `ended` | open and ended |
| `severity` | `critical`, `error` (and above), `warning` (and above) | any severity |
| `sort` | `sev` (most severe first), `new` (newest first), `chg` (last change first) | most severe first |
| `q` | text of 1 to 128 characters | no search |
| `from` | the first opening time, for example `2026-12-30T14:10:00+01:00` | no earliest time |
| `until` | the opening time that ends the range and is not in it | no latest time |
| `group` | `none`, `team`, `rule`, `owner` | not grouped |
| `team` | `mine`, `none` (no team), or `key:` and the key of a team | any team |
| `owner` | `free` (not acknowledged), `me`, or the ID of a person | any owner |
| `rule` | the ID of the rule that opened the incident | any rule |
| `source` | the ID of a source that an alert of the incident came from | any source |

For example, `/incidents?st=open&severity=error&sort=new` shows open incidents of error and
above, newest first. `sort` orders open incidents only. Ended ones always have the last change
first. `/incidents?st=open&group=team` shows open incidents by team. `group` applies to open
incidents only.

`/incidents?team=key%3Astorage&owner=free` shows the incidents of the team with the key `storage`
that nobody acknowledged. An incident has to match every key. `team=mine` and `owner=me` mean the
person who opens the link, so two readers can see different incidents. A team with the key `mine`
or `none` is `key:mine` or `key:none`.

A chosen name that no longer exists stays in the link. The link of a removed rule, person or
source still finds the incidents that refer to it, if the reader may see them. A source that is
removed and added again has a new ID.

`from` and `until` need seconds and `Z` or an offset. Write a plus sign as `%2B`, because a
plain `+` in an address means a space. The console writes these times in UTC, so a link means the same moment
to a reader in another time zone. The fields on the page show it in local time.

The console keeps an address as it received it. When you choose something else, it writes the
keys in the order of the table and leaves out the defaults. If any part of the address is
unknown, empty or repeated, the console shows "This link does not work" and reads no incidents,
because leaving a part out would show more than the link says. If only an opening time is wrong,
the console keeps the rest, reads no incidents and shows "This link has a wrong opening time".

The search text is part of the address. It stays in the browser history, also after you sign out,
and everyone who gets the link can read it. Do not search for secrets. A link with `owner` or
`source` contains the internal ID of that person or source, not the name or address. The ID of a
person tells when they were added to Correlia, to the millisecond.

### Saved views

The button beside the title "Incidents" opens the views. Three come with the console, and each
person can save up to ten more. Only the person who saved a view can see or remove it. An
administrator sees only their own.

A view keeps the applied filters, order and grouping as an address, and the server stores it with
its search text. Opening times keep their dates, so "since yesterday" does not move along. Text
that is typed but not applied is not saved. To rename a view, save it again under the new name
and remove the old one.

A link never contains the name of a view or says who saved it. Copy the address to share the
choices. Removing a view deletes its name and address from the database, but not from older
backups or the browser history. Removing a person removes their views too.

If the answer to a change does not arrive, the console says that it does not know the result and
never tries again by itself. Look at the views first. A sign-in in the few milliseconds of a
change to the same person's views can be refused. The code stays valid, so enter it again.

To run it, start the server, then:

    mise exec -- flutter run -d web-server --web-hostname localhost --web-port 8083

The server accepts browser calls only from the origins in
`correlia_server/config/development.yaml`, which include that port.
