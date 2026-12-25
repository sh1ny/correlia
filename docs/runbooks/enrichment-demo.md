# Enrichment demo

Run from the Correlia checkout on Linux with the pinned mise toolchain installed:

```sh
mise exec -- dart pub get
mise run demo:enrichment
```

The command builds a private Flutter console, starts embedded PostgreSQL and JetStream, and sends synthetic Alertmanager, Thanos, Icinga 2 and generic webhooks. It checks delivered events, matcher and query enrichment, the simulator CLI and both dead-letter replays. It verifies `503` with `Retry-After` under inbox and storage pressure, checks the two reasons in protected queue status, then verifies recovery. It does not connect to your monitoring feeds, database or broker.

The alert list, the rule simulator, the queue status, both dead-letter lists and both replays need a signed-in person. The command starts its own mailbox on this computer, claims the first admin, invites a second one and signs them in with the emailed code. Only an admin may see or replay failed work. No mail leaves the computer. The admin's codes and session stay in memory. If the sign-in fails, the command stops with `Could not sign in the demo admin`.

For you, the command also invites `demo-viewer@example.test`, who may read the alert and incident lists. It keeps the mailbox open while the console runs and writes the newest code for that address to a file only your user can read. The command prints the file's path, never the code, and deletes the file when it stops.

The interactive server uses ports 8080 for the API, 8081 for Insights and 8082 for the console. If one is occupied, the command fails without taking over the listener. Stop your own existing development server before starting this demo.

Use `localhost` as printed. If the demo runs in WSL, open `http://localhost:8082/` in your Windows browser. Do not substitute `127.0.0.1`; Windows may forward the WSL ports only over IPv6 loopback. Serverpod's development listeners are not limited to loopback. Run the demo on a trusted development host and do not forward those ports.

`CORRELIA_EXIT_ON_STDIN_CLOSE=1` is for a supervisor that keeps the server's stdin pipe open. Do not set it in a service unit that connects stdin to `/dev/null`. EOF requests shutdown as soon as the server starts. With the opt-in, Correlia also handles SIGINT and SIGTERM and exits 0 after a clean stop.

## Check the live console

1. Wait for the firing table and the `Console:` line. Open that URL. The console shows the sign-in page.
2. Enter `demo-viewer@example.test` and choose "Send me a code". Read the code in the file named in the line `Sign in as demo-viewer@example.test.` and enter it. Each new code replaces the last one in that file. The console opens Incidents. Choose Alerts. Check that the live console lists these four alerts:

   | Alert | Live severity |
   |---|---|
   | Demo checkout latency | Warning |
   | Demo Ruler capacity | Warning |
   | demo-icinga!disk CRITICAL | Critical |
   | Demo certificate expiry | Warning |

   The terminal table shows delivered severity. The matcher raises the checkout event to Critical before delivery. The live console shows the original source severity, Warning.

3. Press Enter in the terminal. The command sends four recovery webhooks and checks all eight retained observations. The same console page should clear all four alerts without a reload.
4. Press Ctrl-C. Wait for `Released demo run` before starting another run. If the command reports `Kept` instead, leave that run folder and its lock file in place. The command could not prove that the private processes stopped safely.

While the demo is running, copy the printed `Inspect JetStream:` command to a second terminal. Keep its `--tls-ca` argument so the read can only use that run's broker. To limit the read, append `--count N`; an incomplete read fails. Without a count, it reads the snapshot captured at the start of the command. The read has a 30-second limit. Set a shorter limit with `--deadline`, for example `--deadline 5s`.

## Run without a browser

```sh
mise run demo:enrichment --check
```

Check mode sends recoveries without waiting for input, verifies the same eight observations and the empty live snapshot, and closes the mailbox after the admin's sign-in. It invites no viewer. It stops its private processes. It reports success after cleanup. It selects local ports automatically and retries verified startup collisions. It does not require Chrome.

The demo does not exercise Icinga 2 Event Streams or force retention expiry or partition cutover. It does not replace the milestone check with a day of real feeds.
