# Correlia console

The Flutter web console. It has two live lists, `/alerts` and `/incidents`, and two sign-in
pages, `/sign-in` and `/first-admin`. [People and sign-in](../docs/sign-in.md) explains the
sign-in pages.

To run it, start the server, then:

    mise exec -- flutter run -d web-server --web-hostname localhost --web-port 8083

The server accepts browser calls only from the origins in
`correlia_server/config/development.yaml`, which include that port.
