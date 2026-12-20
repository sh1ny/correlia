# Enrichment demo

Run from the Correlia checkout on Linux with the pinned mise toolchain installed:

```sh
mise exec -- dart pub get
mise run demo:enrichment
```

The command builds a private Flutter console, starts embedded PostgreSQL and JetStream, and sends synthetic Alertmanager, Thanos, Icinga 2 and generic webhooks. It checks delivered events, matcher and query enrichment, the simulator CLI and both dead-letter replays. It verifies `503` with `Retry-After` under inbox and storage pressure, checks the two reasons in protected queue status, then verifies recovery. It does not connect to your monitoring feeds, database or broker.

The interactive server uses ports 8080 for the API, 8081 for Insights and 8082 for the console. If one is occupied, the command fails without taking over the listener. Stop your own existing development server before starting this demo.

Use `localhost` for the console, as printed. If the demo runs in WSL, open `http://localhost:8082/` in your Windows browser. Do not substitute `127.0.0.1`: the console origin is `http://localhost:8082`, and the server refuses calls from any other origin. The API, Insights and console listeners bind only to loopback, and the server refuses a request whose Host is not a loopback name. Loopback does not separate the users of one host, so run the demo on a host where you are the only user, and do not forward those ports.

`CORRELIA_EXIT_ON_STDIN_CLOSE=1` is for a supervisor that keeps the server's stdin pipe open. Do not set it in a service unit that connects stdin to `/dev/null`. EOF requests shutdown as soon as the server starts. With the opt-in, Correlia also handles SIGINT and SIGTERM and exits 0 after a clean stop.

## Sign in

The demo invites one person, `you@demo.invalid`, and runs its own mail sink. After the firing table it prints the `Console:` line and a line naming the sink's page at two addresses, `http://127.0.0.1:<port>/` and `http://[::1]:<port>/`; the port changes with each run.

1. Open the `Console:` URL. The console asks you to sign in.
2. Enter `you@demo.invalid` and ask for a code.
3. Open one of the two printed sink addresses and read the code. Use whichever one your browser reaches; from Windows with the demo in WSL, try the `[::1]` one first. The sink is on a different host name from the console (`127.0.0.1` or `[::1]`, not `localhost`), so the browser never sends it the console's session cookie.
4. Enter the code in the console.

The sink has no password. Every program on this host can read every code in it, and so sign in as `you@demo.invalid` while a code is live. Run the demo only on a host where you are the only user.

## Check the live console

1. Wait for the firing table and the `Console:` line, and sign in as above. Check that the live console lists these four alerts:

   | Alert | Live severity |
   |---|---|
   | Demo checkout latency | Warning |
   | Demo Ruler capacity | Warning |
   | demo-icinga!disk CRITICAL | Critical |
   | Demo certificate expiry | Warning |

   The terminal table shows delivered severity. The matcher raises the checkout event to Critical before delivery. The live console shows the original source severity, Warning.

2. Press Enter in the terminal. The command sends four recovery webhooks and checks all eight retained observations. The same console page should clear all four alerts without a reload.
3. Press Ctrl-C. Wait for `Released demo run` before starting another run. If the command reports `Kept` instead, leave that run folder and its lock file in place. The command could not prove that the private processes stopped safely.

While the demo is running, copy the printed `Inspect JetStream:` command to a second terminal. Keep its `--tls-ca` argument so the read can only use that run's broker. To limit the read, append `--count N`; an incomplete read fails. Without a count, it reads the snapshot captured at the start of the command. The read has a 30-second limit. Set a shorter limit with `--deadline`, for example `--deadline 5s`.

## Run without a browser

```sh
mise run demo:enrichment --check
```

Check mode sends recoveries without waiting for input, verifies the same eight observations and the empty live snapshot, and stops its private processes. It reports success after cleanup. It selects local ports automatically and retries verified startup collisions. It does not require Chrome.

The demo does not exercise Icinga 2 Event Streams or force retention expiry or partition cutover. It does not replace the milestone check with a day of real feeds.
