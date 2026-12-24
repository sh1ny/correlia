# Broken variants with the final test text

Run on 2026-12-24 in WSL from `correlia_server/`, with the test files of this commit. Command: `mise exec -- dart test <files> --run-skipped -r expanded`. Server start-up lines are left out. Each edit to `lib/` was undone before the next run.

## Unbroken code (tasks 1.1 and 1.2)

All six tests pass.

```text
00:00 +0: test/db/sign_in_registry_test.dart: only the listed calls survive a start and a rebuild
00:02 +1: test/db/feed_watermark_test.dart: feed watermark (setUpAll)
00:02 +1: test/db/sign_in_registry_test.dart: a call nobody listed does not run, even for an admin
00:04 +2: test/db/feed_watermark_test.dart: feed watermark ui_3b_blocker_without_activity
00:04 +3: test/db/feed_watermark_test.dart: feed watermark subscription_before_start_receives_readable_activity
00:04 +4: test/db/feed_watermark_test.dart: feed watermark signing out ends a live list without a timed check
00:04 +5: test/db/feed_watermark_test.dart: feed watermark removal ends a live list without a timed check
00:04 +6: test/db/feed_watermark_test.dart: feed watermark (tearDownAll)
00:04 +6: All tests passed!
```

`dart analyze --fatal-infos` reports no issues, the format check changes no file, and nothing under `lib/` differs from main.

## The kind of a call is ignored

Two edits to the check in `sign_in_module.dart`, one at a time. The first is the one in `experiment.md`, "A call of the wrong kind". The second also accepts either kind, but looks up the name that the connector carries (`call.name`) and not the name it is registered under.

`a call nobody listed does not run, even for an admin` fails both times at the comparison of the calls that are left. The actual set still has `alertConsole.snapshot (stream)` and `alertConsole.wakeUps`. The other test in the file passes.

First edit:

```text
00:00 +0: only the listed calls survive a start and a rebuild
00:02 +1: a call nobody listed does not run, even for an admin
00:02 +1 -1: a call nobody listed does not run, even for an admin [E]
              'alertConsole.snapshot (stream)',
              'alertConsole.wakeUps',
     Which: larger than expected
  test/db/sign_in_registry_test.dart 205:5  main.<fn>
00:02 +1 -1: Some tests failed.
```

Second edit:

```text
00:00 +0: only the listed calls survive a start and a rebuild
00:01 +1: a call nobody listed does not run, even for an admin
00:02 +1 -1: a call nobody listed does not run, even for an admin [E]
              'alertConsole.snapshot (stream)',
              'alertConsole.wakeUps',
     Which: larger than expected
  test/db/sign_in_registry_test.dart 205:5  main.<fn>
00:02 +1 -1: Some tests failed.
```

The first version of the new test passed with the second edit, because its connectors carried the names `watch` and `peek`. The pre-ship review found that. That version's result with the second edit:

```text
00:00 +0: only the listed calls survive a start and a rebuild
00:02 +1: a call nobody listed does not run, even for an admin
00:03 +2: All tests passed!
```

## The prompt end is off

Edit: `requireLogin` returns `false` in `alert_console_endpoint.dart`.

Both new tests fail at the last check, because the list reports the second entry. The two older tests pass.

```text
00:00 +0: feed watermark (setUpAll)
00:01 +0: feed watermark ui_3b_blocker_without_activity
00:02 +1: feed watermark subscription_before_start_receives_readable_activity
00:02 +2: feed watermark signing out ends a live list without a timed check
00:03 +2 -1: feed watermark signing out ends a live list without a timed check [E]
  Expected: throws <Instance of 'ConnectionClosedException'>
    Actual: <Instance of 'Future<bool>'>
     Which: emitted <true>
  test/db/feed_watermark_test.dart 152:11  main.<fn>.<fn>
00:03 +2 -1: feed watermark removal ends a live list without a timed check
00:04 +2 -2: feed watermark removal ends a live list without a timed check [E]
  Expected: throws <Instance of 'ConnectionClosedException'>
    Actual: <Instance of 'Future<bool>'>
     Which: emitted <true>
  test/db/feed_watermark_test.dart 152:11  main.<fn>.<fn>
00:04 +2 -2: feed watermark (tearDownAll)
00:04 +2 -2: Some tests failed.
```

## An open transaction elsewhere, on unbroken code

`experiment.md`, "An open transaction elsewhere", describes the temporary copy.

Without `DELETE FROM activity`:

```text
00:00 +0: feed watermark (setUpAll)
00:01 +0: feed watermark ui_3b_blocker_without_activity
00:02 +1: feed watermark subscription_before_start_receives_readable_activity
00:02 +2: feed watermark signing out ends a live list without a timed check
PROBE list database sp_test_647998_cb082940682fb752, open transaction in postgres
00:04 +2 -1: feed watermark signing out ends a live list without a timed check [E]
  Expected: throws <Instance of 'ConnectionClosedException'>
    Actual: <Instance of 'Future<bool>'>
     Which: emitted <true>
  test/db/zz_probe_test.dart 173:11  main.<fn>.<fn>
00:04 +2 -1: feed watermark removal ends a live list without a timed check
PROBE list database sp_test_647998_cb082940682fb752, open transaction in postgres
00:05 +2 -2: feed watermark removal ends a live list without a timed check [E]
  Expected: throws <Instance of 'ConnectionClosedException'>
    Actual: <Instance of 'Future<bool>'>
     Which: emitted <true>
  test/db/zz_probe_test.dart 173:11  main.<fn>.<fn>
00:05 +2 -2: feed watermark (tearDownAll)
00:05 +2 -2: Some tests failed.
```

With it:

```text
00:00 +0: feed watermark (setUpAll)
00:01 +0: feed watermark ui_3b_blocker_without_activity
00:02 +1: feed watermark subscription_before_start_receives_readable_activity
00:02 +2: feed watermark signing out ends a live list without a timed check
PROBE list database sp_test_648112_48cfe2e2c25e3ea6, open transaction in postgres
00:04 +3: feed watermark removal ends a live list without a timed check
PROBE list database sp_test_648112_48cfe2e2c25e3ea6, open transaction in postgres
00:06 +4: feed watermark (tearDownAll)
00:06 +4: All tests passed!
```
