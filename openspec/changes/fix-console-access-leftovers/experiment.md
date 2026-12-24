# Experiment: how the two tests behave when the check they name is broken

Run on 2026-12-24 on main at ea2e6d72, in WSL, with Dart from mise and the embedded test database. Every edit was undone afterwards. `changes.patch` in this folder is the complete change that was tested. Apply it with `git apply`.

Run the tests from `correlia_server/`:

```sh
mise exec -- dart test test/db/sign_in_registry_test.dart test/db/feed_watermark_test.dart --run-skipped -r expanded
```

On unbroken code, all four tests in these files passed before the change, and all six pass with it.

## A call of the wrong kind

Break it in `correlia_server/lib/src/people/sign_in_module.dart`. In the condition that keeps the listed calls, replace the lookup by kind with one that accepts either kind:

```dart
if ({
  ...?_calls[(module, name)],
  ...?_streams[(module, name)],
}.contains(method))
```

| Version of `a call nobody listed does not run, even for an admin` | Result with the check broken |
|---|---|
| Today's | passes |
| New | fails where it compares the calls that are left, because the two wrong ones are still there |

## The prompt end of a list

Break it in `correlia_server/lib/src/endpoints/alert_console_endpoint.dart` by returning `false` from `requireLogin`. Serverpod then no longer ends a stream when its session is revoked. The timed check still runs.

| Test | Result with the prompt end broken |
|---|---|
| Today's e2e test `AC6 Removal, sign-out or expiry` | passes, in 1 min 25 s instead of 55 s |
| New `signing out ends a live list without a timed check` | fails within about 2 seconds, because the list reports the second entry |
| New `removal ends a live list without a timed check` | fails in the same way |

The prompt end was broken only in this one way.

The new tests start the server through `withServerpod`, which does not wrap `signOutDevice` the way `restrictCalls` does in a real server. The e2e test covers that wrapper, but only within the one-minute limit.

## Stability

Both files passed 8 of 8 runs on an idle computer, and 5 of 5 runs with 12 busy processes on 6 cores. These runs were made before one comment in the test was reworded.

## What a client can see

In Serverpod 4.1.0, a stream that the server ends because of a revoked session and one that ends with an error from the endpoint both reach the client as `ConnectionClosedException`. That is why a test cannot tell the two apart from the outside, and why the new tests stop the timed check.

Serverpod sends a revocation notice for the session on sign-out and for the person on removal. It closes a stream on that notice only if the endpoint requires a login or a scope.

## Compose

In a throwaway project with one service in each of two files, `stop` and `down` without the second file left the second container running. `ps -a` without it still listed that container. With both files, all three acted on both containers. The README's own commands were not run against a real evaluation stack.

## Lab script

Against a stub server that refused with 400 and 401, the changed `drive.py` printed "Sign in as a viewer, operator or admin." for `snapshot` and "Sign in as an operator or admin." for `status`. The e2e test `the lab reads status and alerts as a signed-in person` passed with the change.
