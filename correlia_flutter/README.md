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

For example, `/incidents?st=open&severity=error&sort=new` shows open incidents of error and
above, newest first. `sort` orders open incidents only. Ended ones always have the last change
first. `/incidents?st=open&group=team` shows open incidents by team. `group` applies to open
incidents only.

`from` and `until` need seconds and `Z` or an offset. Write a plus sign as `%2B`, because a
plain `+` in an address means a space. The console writes these times in UTC, so a link means the same moment
to a reader in another time zone. The fields on the page show it in local time.

The console keeps an address as it received it. When you choose something else, it writes the
keys in the order of the table and leaves out the defaults. If any part of the address is
unknown, empty or repeated, the console shows "This link does not work" and reads no incidents,
because leaving a part out would show more than the link says. If only an opening time is wrong,
the console keeps the rest, reads no incidents and shows "This link has a wrong opening time".

The search text is part of the address. It stays in the browser history, also after you sign out,
and everyone who gets the link can read it. Do not search for secrets.

To run it, start the server, then:

    mise exec -- flutter run -d web-server --web-hostname localhost --web-port 8083

The server accepts browser calls only from the origins in
`correlia_server/config/development.yaml`, which include that port.
