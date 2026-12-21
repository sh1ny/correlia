# A7: launch in a private mount namespace

The [Plugin tests job](https://github.com/sh1ny/correlia/actions/runs/50424021688/job/155581026198)
passed on Ubuntu 24.04.5 at `b8f92467952479d20829959473c2df142099529f`.
The workflow ran by `workflow_dispatch` after `mise run check` passed. At 01:18:48 UTC on
2026-12-19 the job logged a pass for `test/plugin/install/namespace_control_test.dart`:
`private namespace verifies, launches and checks the real fixture`.
The same test passed on Ubuntu 24.04 under WSL2.

The control creates user, mount and PID namespaces and switches to a private tmpfs root.
It checks that the server user owns `/` at 0755 and `/plugins` at 0700. It verifies the
fixture's checksum, starts it through the `/bin/sh` gate, connects over the private socket,
completes the handshake and requires `fixture 1.0 serving=true` from the health check.
