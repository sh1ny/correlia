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

For example, `/incidents?st=open&severity=error&sort=new` shows open incidents of error and
above, newest first. `sort` orders open incidents only. Ended ones always have the last change
first.

The console keeps an address as it received it. When you choose something else, it writes the
keys in the order of the table and leaves out the defaults. If any part of the address is
unknown, empty or repeated, the console shows "This link does not work" and reads no incidents,
because leaving a part out would show more than the link says.

To run it, start the server, then:

    mise exec -- flutter run -d web-server --web-hostname localhost --web-port 8083

The server accepts browser calls only from the origins in
`correlia_server/config/development.yaml`, which include that port.
